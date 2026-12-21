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

val Night=Color(0xFF090D12)
val Chalk=Color(0xFFF2F6FB)
val Dim=Color(0xFFABB7C6)
val Muted=Color(0xFF8995A3)
val Fire=Color(0xFFFFAD67)
val Danger=Color(0xFFFF7B82)
val Sky=Color(0xFF75BFFB)
val Mint=Color(0xFF72E5CF)
val M=Modifier
val RR=RoundedCornerShape(24.dp)
val Pill=RoundedCornerShape(100.dp)
val I=Icons.Rounded
fun hex(v:String)=Color(android.graphics.Color.parseColor("#"+safeHex(v,"72E5CF")))
fun accent(g:Garage):Color{
    val c=hex(g.look.accent)
    return if(c.luminance()<.28f)lerp(c,Color.White,.42f) else c
}
fun Modifier.tap(enabled:Boolean=true,action:()->Unit)=clickable(enabled=enabled,role=Role.Button,onClick=action)
fun Modifier.glass(g:Garage,tint:Color=Color.White,shape:Shape=Pill,solid:Boolean=false):Modifier{
    val u=g.look.glass/100f
    return this.clip(shape)
        .then(if(solid) M.background(Night.copy(alpha=.99f-.13f*u))else M)
        .background(Brush.linearGradient(listOf(tint.copy(.065f+.12f*u),tint.copy(.05f+.035f*u),tint.copy(.068f+.07f*u))))
        .border((.55f+u*.48f).dp,Brush.linearGradient(listOf(tint.copy(.09f+u*.32f),tint.copy(.03f+u*.08f),tint.copy(.06f+u*.15f))),shape)
}
@Composable fun Ink(s:String,size:Int=15,color:Color=Chalk,weight:FontWeight=FontWeight.Medium,mod:Modifier=M,lines:Int=1,center:Boolean=false){
    Text(s,mod,color=color,fontSize=size.sp,fontWeight=weight,lineHeight=(size*1.24f).sp,maxLines=lines,
        overflow=TextOverflow.Ellipsis,letterSpacing=(if(size>=22)-.6 else -.12).sp,
        textAlign=if(center)TextAlign.Center else TextAlign.Start)
}
@Composable fun Hint(s:String,mod:Modifier=M,color:Color=Dim)=Ink(s,13,color,FontWeight.Normal,mod,20)
@Composable fun Sym(img:ImageVector,desc:String?=null,size:Int=22,color:Color=Chalk,mod:Modifier=M){
    Icon(img,desc,mod.size(size.dp),tint=color)
}
@Composable fun H(n:Int=12)=Spacer(M.height(n.dp))
@Composable fun W(n:Int=10)=Spacer(M.width(n.dp))
@Composable fun Section(title:String,sub:String=""){
    H(22)
    Row(M.fillMaxWidth().padding(bottom=9.dp),verticalAlignment=Alignment.CenterVertically){
        Ink(title,19,weight=FontWeight.SemiBold,mod=M.weight(1f),lines=2)
        if(sub.isNotEmpty()){W(8);Ink(sub,12,Dim)}
    }
}
@Composable fun Line()=HorizontalDivider(color=Color.White.copy(.082f),thickness=.65.dp)
@Composable fun BoxGroup(mod:Modifier=M,inner:Int=14,content:@Composable ColumnScope.()->Unit){
    Column(mod.fillMaxWidth().clip(RR).background(Color.White.copy(.053f)).padding(horizontal=inner.dp,vertical=5.dp),content=content)
}
@Composable fun Orb(g:Garage,img:ImageVector,label:String,size:Int=44,on:Boolean=false,enabled:Boolean=true,shade:Color=accent(g),solid:Boolean=false,doIt:()->Unit){
    Box(M.size(size.dp).alpha(if(enabled)1f else .39f).glass(g,if(on)shade else Color.White,Pill,solid).tap(enabled,doIt),contentAlignment=Alignment.Center){
        Sym(img,label,if(size<42)18 else if(size>52)26 else 22,if(on)shade else Chalk)
    }
}
@Composable fun Chip(g:Garage,label:String,icon:ImageVector?=null,on:Boolean=false,mod:Modifier=M,enabled:Boolean=true,
                     compact:Boolean=false,shade:Color=accent(g),act:()->Unit){
    val color=if(on)shade else Chalk
    Row(mod.alpha(if(enabled)1f else .4f).clip(Pill).background(if(on)shade.copy(.14f) else Color.White.copy(.075f))
        .border(.65.dp,if(on)shade.copy(.25f)else Color.White.copy(.055f),Pill).tap(enabled,act)
        .heightIn(min=if(compact)34.dp else 44.dp).padding(horizontal=if(compact)10.dp else 14.dp,vertical=6.dp),
        horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
        if(icon!=null){Sym(icon,size=if(compact)15 else 19,color=color);W(6)}
        Ink(label,if(compact)12 else 14,color,FontWeight.SemiBold,lines=2,center=true)
    }
}
@Composable fun MainButton(g:Garage,s:String,icon:ImageVector?=null,mod:Modifier=M,enabled:Boolean=true,danger:Boolean=false,act:()->Unit){
    val tint=if(danger)Danger else accent(g)
    Row(mod.fillMaxWidth().clip(Pill).background(if(enabled)tint else Color.White.copy(.09f)).tap(enabled,act)
        .heightIn(min=52.dp).padding(horizontal=17.dp,vertical=10.dp),horizontalArrangement=Arrangement.Center,verticalAlignment=Alignment.CenterVertically){
        if(icon!=null){Sym(icon,size=20,color=if(enabled)Night else Muted);W(8)}
        Ink(s,16,if(enabled)Night else Muted,FontWeight.Bold,lines=3,center=true)
    }
}
@Composable fun Item(icon:ImageVector?,title:String,value:String="",detail:String="",color:Color=Chalk,tint:Color=Dim,
                     enabled:Boolean=true,arrow:Boolean=true,tail:(@Composable ()->Unit)?=null,act:(()->Unit)?=null){
    Row(M.fillMaxWidth().heightIn(min=54.dp).alpha(if(enabled)1f else .46f).clip(RoundedCornerShape(13.dp))
        .then(if(act!=null)M.tap(enabled,act) else M).padding(vertical=11.dp),verticalAlignment=Alignment.CenterVertically){
        if(icon!=null){Sym(icon,color=color,size=22);W(12)}
        Column(M.weight(1f)){
            Ink(title,16,color,FontWeight.Medium,lines=2)
            if(detail.isNotBlank()){H(3);Hint(detail)}
        }
        if(value.isNotEmpty()){W(7);Ink(value,14,tint,FontWeight.Medium,M.widthIn(max=143.dp),lines=3)}
        if(tail!=null){W(7);tail()}
        else if(arrow && act!=null){W(3);Sym(I.ChevronRight,size=19,color=Muted)}
    }
}
@Composable fun Toggle(g:Garage,title:String,active:Boolean,icon:ImageVector?=null,sub:String="",enabled:Boolean=true,change:(Boolean)->Unit){
    Item(icon,title,detail=sub,enabled=enabled,arrow=false,tail={
        Box(M.width(48.dp).height(29.dp).clip(Pill).background(if(active)accent(g)else Color.White.copy(.15f))
            .semantics{toggleableState=androidx.compose.ui.state.ToggleableState(active)}.padding(3.dp),
            contentAlignment=if(active)Alignment.CenterEnd else Alignment.CenterStart){
            Box(M.size(23.dp).clip(CircleShape).background(if(active)Night else Color.White))
        }
    }){change(!active)}
}
@Composable fun Field(value:String,label:String,mod:Modifier=M,hidden:Boolean=false,enabled:Boolean=true,limit:Int=128,change:(String)->Unit){
    OutlinedTextField(value,{if(it.length<=limit)change(it)},mod.fillMaxWidth().padding(vertical=4.dp),singleLine=true,enabled=enabled,
        label={Text(label,fontSize=13.sp,maxLines=1,overflow=TextOverflow.Ellipsis)},shape=RoundedCornerShape(18.dp),
        keyboardOptions=androidx.compose.foundation.text.KeyboardOptions(keyboardType=if(hidden)androidx.compose.ui.text.input.KeyboardType.Password else androidx.compose.ui.text.input.KeyboardType.Text,autoCorrectEnabled=false),
        visualTransformation=if(hidden)androidx.compose.ui.text.input.PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None)
}
@Composable fun Meter(g:Garage,v:Float,span:ClosedFloatingPointRange<Float>,step:Float,done:(Float)->Unit){
    var editing by remember{mutableStateOf<Float?>(null)}
    Slider(value=(editing?:v).coerceIn(span),onValueChange={editing=it},onValueChangeFinished={
        val pending=editing;editing=null
        if(pending!=null)done((round(pending/step)*step).coerceIn(span))
    },valueRange=span,colors=SliderDefaults.colors(thumbColor=Chalk,activeTrackColor=accent(g),inactiveTrackColor=Chalk.copy(.12f)))
}
@Composable fun Picker(g:Garage,items:List<Pair<String,String>>,selected:String,mod:Modifier=M,center:Boolean=false,choose:(String)->Unit){
    Row(mod.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(vertical=4.dp),
        horizontalArrangement=if(center)Arrangement.spacedBy(7.dp,Alignment.CenterHorizontally) else Arrangement.spacedBy(7.dp)){
        items.forEach{(key,title)->Chip(g,title,on=selected==key,compact=true){choose(key)}}
    }
}
@Composable fun ScreenPad(content:@Composable ColumnScope.()->Unit){
    Column(M.fillMaxSize().verticalScroll(rememberScrollState()).padding(start=21.dp,end=21.dp,top=10.dp,bottom=121.dp),content=content)
}
@Composable fun Swatches(g:Garage,key:String,values:List<String>,set:(String)->Unit){
    Row(M.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(vertical=6.dp),horizontalArrangement=Arrangement.spacedBy(7.dp)){
        values.forEach{p->Box(M.size(42.dp).clip(CircleShape).tap{set(p)}
            .border(if(key==p)2.dp else 0.dp,if(key==p)accent(g)else Color.Transparent,Pill).padding(4.dp)
            .background(Brush.linearGradient(listOf(lerp(hex(p),Color.White,.23f),hex(p),lerp(hex(p),Color.Black,.22f))),CircleShape)
            .border(.65.dp,Color.White.copy(.23f),CircleShape).semantics{contentDescription="#$p"})}
    }
}
fun Page.label()=when(this){
    Page.CAR->t("Übersicht","Overview");Page.DOORS->t("Türen & Zugang","Doors & access");Page.CLIMATE->t("Klima","Climate")
    Page.ENERGY->t("Laden","Charging");Page.PLANS->t("Zeitpläne","Schedules");Page.MORE->t("Mehr","More")
    Page.STUDIO->t("Studio","Studio");Page.TRAVEL->t("Fahrten","Trips");Page.MEDIA->t("Medien","Media");Page.SECURITY->t("Sicherheit","Security")
    Page.SOFTWARE->t("Software","Software");Page.CONNECTIONS->t("Verbindungen","Connections");Page.DISPLAY->t("Darstellung","Appearance")
    Page.DIAGNOSTICS->t("Diagnose","Diagnostics");Page.SETUP->t("Tesla einrichten","Set up Tesla");Page.RADIO->"Bluetooth"
    Page.SYNC->t("Geräte koppeln","Pair devices");Page.CREDITS->t("Lizenzen","Licenses");Page.LOCATION->t("Standort","Location")
    Page.WHEEL->t("Felgenstudio","Wheel studio");Page.PLATE->t("Kennzeichen","License plate");Page.ABOUT->"VoltLane"
}
fun Page.icon():ImageVector=when(this){
    Page.CAR->I.DirectionsCar;Page.DOORS->I.CarRental;Page.CLIMATE->I.Air;Page.ENERGY->I.Bolt;Page.PLANS->I.EditCalendar;Page.MORE->I.MoreHoriz
    Page.STUDIO->I.Palette;Page.TRAVEL->I.Insights;Page.MEDIA->I.MusicNote;Page.SECURITY->I.Shield;Page.SOFTWARE->I.SystemUpdateAlt
    Page.CONNECTIONS->I.Link;Page.DISPLAY->I.Tune;Page.DIAGNOSTICS->I.BugReport;Page.SETUP->I.ElectricCar;Page.RADIO->I.Bluetooth
    Page.SYNC->I.Devices;Page.CREDITS->I.Description;Page.LOCATION->I.LocationOn;Page.WHEEL->I.DonutLarge;Page.PLATE->I.Badge;Page.ABOUT->I.Info
}
fun Page.navTitle()=when(this){Page.CAR->t("Auto","Car");Page.DOORS->t("Türen","Doors");Page.PLANS->t("Planen","Plan");else->label()}
fun shortcutName(k:String)=if(k=="lock")t("Schloss","Lock") else actionName(k)
fun actionName(k:String)=when(k){
    "lock"->t("Verriegeln","Lock");"unlock"->t("Entriegeln","Unlock");"climate"->t("Klima","Climate");"charge"->t("Laden","Charging")
    "heat"->t("Klima einschalten","Turn climate on");"off"->t("Klima ausschalten","Turn climate off");"trunk"->t("Heck","Rear");"frunk"->t("Frunk","Frunk")
    "sentry"->t("Wächter","Sentry");"flash"->t("Lichthupe","Flash");"horn"->t("Hupe","Honk");"defrost"->t("Enteisen","Defrost")
    "windows","vent"->t("Fenster","Windows");"media"->t("Musik","Music");"planner"->t("Planen","Schedules")
    "tires"->t("Reifen","Tires");"journeys"->t("Fahrten","Trips");"start"->t("Laden starten","Start charging")
    "stop"->t("Laden stoppen","Stop charging");"wake"->t("Aufwecken","Wake up");"garage"->"HomeLink";"drive"->t("Fahrfreigabe","Keyless driving")
    "chargeOpen","chargeClose"->t("Ladeklappe","Charge port");"closeTrunk"->t("Kofferraum schließen","Close trunk")
    "removePrecondition","removeChargePlan"->t("Zeitplan löschen","Delete schedule")
    "scheduleFirmware"->t("Update installieren","Install update");"cable"->t("Ladekabel entriegeln","Unlock cable")
    else->t("Ausführen","Apply")
}
fun actionIcon(k:String)=when(k){
    "lock"->I.Lock;"unlock"->I.LockOpen;"climate"->I.Air;"charge"->I.Bolt;"trunk"->I.DirectionsCar;"frunk"->I.CarRepair;"sentry"->I.Shield
    "flash"->I.Highlight;"defrost"->I.AcUnit;"windows"->I.Window;"media"->I.MusicNote;"planner"->I.EditCalendar;"tires"->I.DonutLarge;"journeys"->I.BarChart
    else->I.TouchApp
}
