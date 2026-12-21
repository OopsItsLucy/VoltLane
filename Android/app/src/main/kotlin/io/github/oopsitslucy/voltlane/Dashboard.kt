package io.github.oopsitslucy.voltlane

import androidx.compose.runtime.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.gestures.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import kotlin.math.*

import java.time.*
import androidx.compose.ui.graphics.drawscope.Stroke

internal data class ShortcutState(val value:Boolean?, val caption:String?, val hint:String, val savedAt:Long?=null)

/** Session-only hints. No full response, identity or writable command
 * state is retained. Reset by DriveHub on each account or car change. */
internal class ShortcutMemory {
    private val saved=mutableMapOf<String,Reading>()
    fun clear()=saved.clear()
    fun record(c:Reading,now:Long=timeMs()){
        if(c.source !in setOf(Source.CACHE,Source.CLOUD))return
        fun save(k:String,at:Long,reading:Reading) {
            if(at <= 0 || at > now+5000 || (saved[k]?.timestamp ?: 0L) > at)return
            saved[k]=reading.copy(source=Source.CACHE,timestamp=at)
        }
        if(c.locked!=null)save("lock",c.bodyAt,Reading(bodyAt=c.bodyAt,locked=c.locked))
        if(c.trunk!=null)save("trunk",c.bodyAt,Reading(bodyAt=c.bodyAt,trunk=c.trunk))
        if(c.frunk!=null)save("frunk",c.bodyAt,Reading(bodyAt=c.bodyAt,frunk=c.frunk))
        if(c.anyWindow!=null)save("windows",c.bodyAt,Reading(bodyAt=c.bodyAt,windows=c.windows))
        if(c.sentry!=null)save("sentry",c.bodyAt,Reading(bodyAt=c.bodyAt,sentry=c.sentry))
        if(c.defrost!=null)save("defrost",c.climateAt,Reading(climateAt=c.climateAt,defrost=c.defrost))
        if(c.climate!=null || c.keeper in 1..3)
            save("climate",c.climateAt,Reading(climateAt=c.climateAt,climate=c.climate,keeper=c.keeper))
        if(c.charging!=null || c.plugged==false)
            save("charge",c.chargeAt,Reading(chargeAt=c.chargeAt,charging=c.charging,plugged=c.plugged,
                limit=c.limit,battery=c.battery))
    }
    fun status(c:Reading,k:String,now:Long):ShortcutState{
        val state=c.shortcutState(k,now)
        val old=saved[k] ?: return state
        if(c.source !in setOf(Source.CACHE,Source.CLOUD,Source.BLUETOOTH) ||
            k=="charge" && c.charging==true && c.plugged==false)return state
        if(state.value==null || state.savedAt!=null && state.savedAt < old.timestamp){
            val prior=old.shortcutState(k,now)
            if(prior.value!=null)return prior
        }
        return state
    }
}

internal fun Reading.shortcutState(k:String,now:Long):ShortcutState {
    val section=when(k) {
        "climate","defrost" -> RadioField.CABIN
        "charge" -> RadioField.ENERGY
        "lock","trunk","frunk","windows","sentry" -> RadioField.DOORS
        else -> return ShortcutState(null,null,shortcutName(k))
    }
    val observed=when(section){
        RadioField.ENERGY -> chargeAt
        RadioField.CABIN -> climateAt
        else -> bodyAt
    }
    val unknown=ShortcutState(null,t("Unbekannt","Unknown"),t("Status prüfen","Check status"))
    if(!demo && (source==Source.EMPTY || source==Source.REPORT || observed>now+5000))return unknown
    val current=demo || (active && status=="online" && observed>0 && now-observed in -5000L..89999L &&
        (source!=Source.BLUETOOTH || section in localFields))
    val savedAt=if(current)null else observed

    if(k=="charge" && plugged==false){
        if(charging==true)return unknown
        return ShortcutState(false,t("Getrennt","Unplugged"),t("Ladeansicht öffnen","Open charging controls"),savedAt)
    }
    if(k=="climate"){
        val mode=when(keeper){1->t("Halten","Keep");2->t("Hund","Dog");3->t("Camp","Camp");else->null}
        if(mode!=null)return ShortcutState(true,mode,t("Klima im Stand","Parked climate"),savedAt)
    }
    val on=when(k){
        "lock"->locked; "charge"->charging; "climate"->climate; "defrost"->defrost
        "sentry"->sentry; "windows"->anyWindow; "trunk"->trunk; "frunk"->frunk
        else->null
    } ?: return unknown
    val text=when {
        k=="lock"->lockText(on)
        k in listOf("windows","trunk","frunk")->opening(on)
        k=="charge" && !on && plugged==true && battery!=null && limit!=null && battery>=limit -> t("Ziel erreicht","At limit")
        on -> t("Aktiv","Active")
        else -> t("Inaktiv","Inactive")
    }
    val action=when(k){
        "lock"->actionName(if(on)"unlock" else "lock")
        "charge"->actionName(if(on)"stop" else "start")
        "climate"->actionName(if(on)"off" else "heat")
        "sentry","defrost"->(if(on)t("{0} ausschalten","Turn off {0}") else t("{0} einschalten","Turn on {0}")).replace("{0}",shortcutName(k))
        "windows"->if(on)t("{0} schließen","Close {0}").replace("{0}",shortcutName(k)) else t("Fenster lüften","Vent windows")
        "trunk"->if(on)actionName("closeTrunk") else t("{0} öffnen","Open {0}").replace("{0}",t("Kofferraum","Trunk"))
        "frunk"->if(on)t("Türen & Zugang","Doors & access") else t("{0} öffnen","Open {0}").replace("{0}",shortcutName(k))
        else->shortcutName(k)
    }
    return ShortcutState(on,text,action,savedAt)
}

@Composable fun Dashboard(g:Garage) {
    val c=g.car
    val color=accent(g)
    Row(M.fillMaxWidth().padding(top=7.dp,bottom=15.dp),horizontalArrangement=Arrangement.SpaceBetween){
        g.look.quick.forEach{k->
            val status=g.shortcutMemory.status(c,k,g.now)
            val on=status.savedAt==null && status.value==true && k!="lock"
            val alert=k=="lock" && status.value==false
            val icon=when{
                k=="lock" && status.value==null->I.Help
                alert->actionIcon("unlock")
                else->actionIcon(k)
            }
            val name=shortcutName(k)
            val tint=when{alert->Fire;on->color;else->Dim}
            Column(M.weight(1f).clip(RoundedCornerShape(18.dp))
                .combinedClickable(enabled=!g.busy,role=Role.Button,onClickLabel=status.hint,
                    onClick={g.quick(k)},onLongClick={g.go(Page.DISPLAY)})
                .padding(vertical=4.dp,horizontal=2.dp),horizontalAlignment=Alignment.CenterHorizontally){
                Box(M.size(50.dp).glass(g,if(on)color else Color.White),contentAlignment=Alignment.Center){
                    Sym(icon,null,26,if(on || alert)tint else Chalk)
                }
                H(4)
                Ink(name,12,Chalk,FontWeight.SemiBold,center=true)
                status.caption?.let {
                    Row(verticalAlignment=Alignment.CenterVertically){
                        if(status.savedAt!=null){
                            Sym(I.Schedule,t("Letzter Stand","Last known")+
                                (if(status.savedAt>0)" · "+dateText(status.savedAt) else ""),10,tint)
                            W(3)
                        }
                        Text(it,color=tint,fontSize=11.sp,fontWeight=FontWeight.Medium,lineHeight=14.sp,maxLines=1,
                            autoSize=androidx.compose.foundation.text.TextAutoSize.StepBased(8.sp,11.sp,.5.sp))
                    }
                }
            }
        }
    }
    if(!g.demo)ConnectionStrip(g)
    if(c.update.active)UpdateStrip(g)
    if(c.source==Source.EMPTY && !g.demo) {
        H(10)
        BoxGroup{
            Item(I.Link,t("Fahrzeug verbinden","Connect a vehicle"),detail=t("Tesla, Bluetooth oder Fahrbericht","Tesla, Bluetooth or driving report")){g.go(Page.CONNECTIONS)}
            Line()
            Item(I.PlayCircleOutline,t("Demo starten","Start demo")){g.select(Route.DEMO)}
        }
        H(14)
    }
    g.look.order.forEach{k->
        when(k){
            "charge"->{BatteryPanel(g);H(15);Line()}
            "planner"->{
                val p=(c.plans+g.templates).filter{!it.charge&&it.enabled}.minByOrNull{it.next()?:LocalDateTime.MAX}
                val stamp=p?.next()
                HomeRow(g,if(stamp!=null)I.Air else I.CalendarMonth,
                    if(stamp==null)t("Zeitpläne","Schedules")else t("Nächste Abfahrt","Next departure"),
                    if(stamp==null)t("Vorklimatisierung planen","Plan preconditioning")
                    else (if(g.demo)"Demo · " else if(p.local)t("Vorlage","Template")+" · " else "")+stamp.dayOfWeek.getDisplayName(java.time.format.TextStyle.FULL,java.util.Locale.forLanguageTag(g.language))+" · "+hours(p.end),stamp!=null){g.go(Page.PLANS)}
            }
            "climate"->HomeRow(g,I.Air,t("Klima","Climate"),t("Innen","Inside")+" "+g.temp(c.inside)+"   ·   "+t("Außen","Outside")+" "+g.temp(c.outside),c.climate==true){g.go(Page.CLIMATE)}
            "journeys"->HomeRow(g,I.Insights,t("Fahrten","Trips"),if(g.report.days.isEmpty())t("Fahrbericht verbinden","Connect report")else g.distance(TripPeriod.select(g.report.days,7,0).total)+" · "+t("7 Tage","7 days"),false){g.go(Page.TRAVEL)}
            "software"->HomeRow(g,I.SystemUpdateAlt,t("Software","Software"),c.version.ifBlank{g.report.firmware.ifBlank{"–"}},c.update.active){g.go(Page.SOFTWARE)}
            "links"->HomeRow(g,I.Devices,t("Verbindungen","Connections"),if(g.demo)t("Demo · Einrichten","Demo · Set up")else "Bluetooth · "+g.radioLabel(),false){g.go(Page.CONNECTIONS)}
        }
    }
    H(8);Item(I.Tune,t("Übersicht anpassen","Customize overview")){g.go(Page.DISPLAY)}
}
@Composable fun HomeRow(g:Garage,icon:ImageVector,title:String,detail:String,active:Boolean,act:()->Unit){
    Row(M.fillMaxWidth().clip(RoundedCornerShape(16.dp)).tap(action=act).padding(vertical=16.dp),verticalAlignment=Alignment.CenterVertically){
        Box(M.size(44.dp).clip(CircleShape).background((if(active)accent(g)else Chalk).copy(.083f)),contentAlignment=Alignment.Center){
            Sym(icon,color=if(active)accent(g)else Chalk)
        }
        W(13)
        Column(M.weight(1f)){Ink(title,17,weight=FontWeight.SemiBold);H(3);Ink(detail,13,Dim)}
        W();Sym(I.ChevronRight,size=19,color=Muted)
    };Line()
}
@Composable fun BatteryPanel(g:Garage,details:Boolean=false){
    val c=g.car
    val a=accent(g)
    val plug=c.plugged==true
    val live=c.demo || (c.active && g.now-c.chargeAt in -5000..95000 && c.status=="online")
    val on=c.charging==true && live
    val goal=c.limit
    val v=c.battery?.toFloat()?.coerceIn(0f,100f)
    val scheduled=c.demoClock?.nextStart?.takeIf{plug && c.demo && !on}
    val label=when{
        !live->t("Letzter Stand","Last reading")
        on && (c.power?:0.0)>0 ->t("Lädt mit","Charging at")+" "+arc(c.power)+" kW"
        on->t("Lädt","Charging")
        c.chargeState=="Complete"->t("Geladen","Charged")
        scheduled!=null->t("Ladebeginn","Charging starts")+" · "+demoStartLabel(scheduled,g.language)
        plug->t("Kabel verbunden","Cable connected")
        c.plugged==false->t("Kabel getrennt","Cable disconnected")
        else->t("Batterie","Battery")
    }
    Column(M.fillMaxWidth().clip(RoundedCornerShape(12.dp)).then(if(!details)M.tap{g.go(Page.ENERGY)} else M)){
        H(9)
        Row(verticalAlignment=Alignment.CenterVertically){
            Sym(if(on)I.Bolt else I.BatteryChargingFull,size=21,color=if(on)a else Chalk)
            W(6);Ink(label,17,Chalk,FontWeight.SemiBold,M.weight(1f),lines=2)
            if(on && c.eta!=null){Ink(t("Bis","Until")+" "+clock(c.eta),13,Dim)}
            else if(!live && c.chargeAt>0)Ink(clock(c.chargeAt),13,Dim)
            if(!details){W(5);Sym(I.ChevronRight,size=18,color=Muted)}
        }
        if(!on || details)Row(M.fillMaxWidth().padding(top=10.dp),verticalAlignment=Alignment.CenterVertically){
            Ink(arc(c.battery,0)+" %",34,weight=FontWeight.SemiBold)
            W(13);Ink(g.distance(c.range),17,Dim)
        }
        H(15)
        Canvas(M.fillMaxWidth().height(22.dp)){
            val n=64;val dx=size.width/n
            val strength=if(on)a else Chalk
            val bar=(v?:0f)/100f
            repeat(n){i->
                val level=(i+.5f)/n
                val phase=(.5+.25*sin(i*.88)+.25*sin(i*2.35)).toFloat()
                val height=if(on)size.height*(.26f+phase*.49f)else size.height*.54f
                val color=if(level<bar)strength.copy(.61f+.39f*level)else Chalk.copy(.13f)
                drawRoundRect(color,Offset(dx*i,(size.height-height)*.5f),Size(dx*.62f,height),CornerRadius(3f))
            }
            if(goal!=null){
                val x=(size.width*goal/100f).coerceIn(3f,size.width-3f)
                drawLine(Chalk,Offset(x,1f),Offset(x,size.height-1),2.1.dp.toPx(),StrokeCap.Round)
            }
        }
        H(4)
        Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
            if(on)Ink("+"+arc(c.added)+" kWh    ·    "+g.speed(c.rate),13,Dim,mod=M.weight(1f))
            else Ink(if(c.plugged==true)"${arc(c.volts,0)} V   ·   ${arc(c.current)} A" else if(c.source==Source.EMPTY)"–" else t("Batterie","Battery"),13,Dim,mod=M.weight(1f))
            Ink(t("Ladelimit","Limit")+" "+(goal?.toString()?:"–")+" %",13,Chalk)
            W(5);Sym(I.Tune,size=15,color=Dim)
        }
        H(9)
    }
}
@Composable fun DoorPanel(g:Garage){
    val c=g.car
    val tint=if(c.locked==false || c.anyDoor)Fire else accent(g)
    Row(M.fillMaxWidth().padding(vertical=9.dp),verticalAlignment=Alignment.CenterVertically){
        Box(M.size(49.dp).clip(CircleShape).background(tint.copy(.08f)),contentAlignment=Alignment.Center){
            Sym(if(c.locked==true)I.Lock else I.LockOpen,size=23,color=tint)
        };W(13)
        Column(M.weight(1f)){
            Ink(lockText(c.locked),21,weight=FontWeight.SemiBold)
            H(2);Ink(if(c.doors.any{it==null})"–"else if(c.anyDoor)"${c.doors.count{it==true}} "+t("offen","open") else t("Alles zu","All closed"),13,Dim)
        }
        Chip(g,actionName(if(c.locked==true)"unlock" else "lock"),on=true,enabled=!g.busy && c.locked!=null){g.quick("lock")}
    }
    H(10)
    val keys=listOf(t("Vorne links","Front left"),t("Vorne rechts","Front right"),t("Hinten links","Rear left"),t("Hinten rechts","Rear right"))
    BoxGroup(inner=10){
        repeat(2){r->
            Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                repeat(2){n->
                    val i=r*2+n;val open=c.doors[i]
                    if(n==1){Box(M.width(1.dp).height(43.dp).background(Color.White.copy(.075f)));W(5)}
                    Row(M.weight(1f).clip(RoundedCornerShape(12.dp)).then(if(g.demo)M.tap{g.act(doorKeys[i])}else M)
                        .padding(vertical=12.dp,horizontal=6.dp),verticalAlignment=Alignment.CenterVertically){
                        DoorSymbol(i,open==true)
                        W(8)
                        Column(M.weight(1f)){
                            Ink(keys[i],14,lines=2)
                            H(2);Ink(opening(open),12,if(open==true)Fire else Dim)
                        }
                    }
                }
            }
            if(r==0)Line()
        }
    }
    if(g.demo){H(9);Hint(t("Tippe auf eine Tür, um sie am Modell zu öffnen oder zu schließen.","Tap a door to open or close it on the model."))}
    Section(t("Öffnungen","Openings"))
    Item(I.CarRepair,t("Frunk","Frunk"),opening(c.frunk),enabled=g.demo || c.frunk!=true){g.act("frunk")};Line()
    Item(I.DirectionsCar,t("Kofferraum","Trunk"),opening(c.trunk),enabled=g.demo || c.trunk!=true || g.look.series!="classic3"){g.quick("trunk")};Line()
    Item(I.Window,t("Fenster","Windows"),opening(c.anyWindow)){g.quick("windows")};Line()
    Item(I.EvStation,t("Ladeklappe","Charge port"),opening(c.port),enabled=c.plugged!=true || g.demo){g.act(if(c.port==true)"chargeClose" else "chargeOpen")}
    Section(t("Signale","Signals"))
    Item(I.Highlight,t("Lichthupe","Flash lights")){g.act("flash")};Line()
    Item(I.Campaign,t("Hupe","Honk")){g.act("horn")};Line()
    Item(I.Shield,Page.SECURITY.label()){g.go(Page.SECURITY)}
    H(12);if(!g.demo)ConnectionStrip(g)
}
@Composable fun DoorSymbol(i:Int,open:Boolean){
    val color=if(open)Fire else Mint
    Canvas(M.size(27.dp,35.dp)){
        val s=1.6.dp.toPx()
        val w=size.width;val h=size.height
        drawRoundRect(color,Offset(w*.2f,h*.05f),Size(w*.60f,h*.90f),CornerRadius(w*.22f),style=Stroke(s))
        drawRoundRect(color.copy(.75f),Offset(w*.31f,h*.23f),Size(w*.38f,h*.17f),CornerRadius(3f))
        drawRoundRect(color.copy(.75f),Offset(w*.31f,h*.69f),Size(w*.38f,h*.12f),CornerRadius(3f))
        val x=if(i%2==0)w*.2f else w*.8f;val y=if(i<2)h*.27f else h*.54f
        drawLine(color,Offset(x,y),Offset(if(i%2==0)0f else w,y+h*.14f),s,StrokeCap.Round)
    }
}
@Composable fun EnergyPanel(g:Garage){
    val c=g.car
    BatteryPanel(g,true)
    H(10)
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
        Chip(g,if(c.charging==true)t("Stoppen","Stop")else t("Starten","Start"),if(c.charging==true)I.Stop else I.Bolt,
            on=c.charging==true,mod=M.weight(1f),enabled=c.plugged!=false&&!g.busy){g.quick("charge")}
        Chip(g,t("Ladeklappe","Port"),I.EvStation,on=c.port==true,mod=M.weight(1f),enabled=c.plugged!=true){g.act(if(c.port==true)"chargeClose" else "chargeOpen")}
    }
    if(g.demo)Toggle(g,t("Kabel verbunden","Cable connected"),c.plugged==true,I.Cable,"Demo"){g.act("plug",if(it)1 else 0)}
    if(g.canReplayDemoCable)Item(I.Replay,t("Anschlussanimation wiederholen","Replay plug-in animation")){g.replayDemoCable()}
    Section(t("Ladelimit","Charge limit"),"${c.limit?:"–"} %")
    c.limit?.let{limit->
        Meter(g,limit.toFloat(),50f..100f,1f){g.act("limit",it)}
        Picker(g,listOf(60,70,80,90,100).map{"$it" to "$it %"},limit.toString()){g.act("limit",it.toInt())}
    }?:Hint(t("Keine Daten","No readings"))
    if(c.amp!=null){
        val max=(c.ampMax?:c.amp).coerceIn(5,48)
        Section(t("Ladestrom","Charge current"),"${c.amp} A")
        if(max>5)Meter(g,c.amp.toFloat(),5f..max.toFloat(),1f){g.act("amps",it)}
    }
    BoxGroup {
        Item(I.ElectricMeter,t("Leistung","Power"),arc(c.power)+" kW")
        Item(I.Cable,t("Spannung","Voltage"),arc(c.volts)+" V")
        Item(I.Speed,t("Laderate","Charge rate"),g.speed(c.rate))
    }
    Section(t("Ladekosten","Charge cost"),c.added?.let{"≈ "+String.format(java.util.Locale.forLanguageTag(g.language),"%.2f €",it*g.look.rate)}?:"–")
    Item(I.Euro,t("Preis pro kWh","Price per kWh"),String.format(java.util.Locale.forLanguageTag(g.language),"%.2f €",g.look.rate),arrow=false)
    Meter(g,g.look.rate.toFloat(),0f..2f,.01f){g.style(g.look.copy(rate=(it*100).roundToInt()/100.0))}
    H(10);Item(I.CalendarMonth,t("Laden planen","Schedule charging")){g.go(Page.PLANS)}
    if(!g.demo)ConnectionStrip(g)
}
