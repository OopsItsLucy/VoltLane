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

import android.app.TimePickerDialog
import java.time.*
import java.time.format.TextStyle as DayStyle
import java.util.Locale
import androidx.compose.ui.graphics.drawscope.*

fun Plan.daysText():String=when{
    once->t("Einmalig","Once")
    mask==127->t("Täglich","Every day")
    else->(1..7).filter{mask and (1 shl(it%7))!=0}.joinToString(" "){DayOfWeek.of(it).getDisplayName(DayStyle.SHORT,Locale.forLanguageTag(Lex.choice)).trimEnd('.')}
}
fun Plan.humanTime():String=if(charge){
    if(start>=0&&end>=0)hours(start)+" – "+hours(end) else if(start>=0)t("Ab","From")+" "+hours(start) else t("Bis","Until")+" "+hours(end)
}else t("Bereit um","Ready by")+" "+hours(end)

@Composable fun Dawn(g:Garage,p:Plan?){
    val a=accent(g)
    val time=p?.let{if(it.charge && it.start>=0)it.start else it.end}?:450
    val isPm=time>990
    val warm=if(isPm)Color(0xFFD8E1FF)else Color(0xFFFFCD91)
    Box(M.fillMaxWidth().height(157.dp).clip(RR).background(Brush.linearGradient(listOf(Color(0xFF182532),Color(0xFF202C47),Color(0xFF937278))))
        .tap{if(p!=null)g.openPlan(p) else g.openPlan(Plan(local=false))}){
        Canvas(M.fillMaxSize()){
            val w=size.width;val h=size.height
            val sun=Offset(.76f*w,.42f*h)
            drawCircle(Brush.radialGradient(listOf(warm.copy(.73f),warm.copy(.24f),Color.Transparent),sun,h*.64f),h*.64f,sun)
            for(j in 1..6)drawCircle(warm.copy(.07f),(.16f+.065f*j)*h,sun,style=Stroke(.8f))
            drawCircle(warm,h*.135f,sun)
            val colors=listOf(Color(0x99475575),Color(0xFF23314B),Color(0xFF16233A),Color(0xFF0D1929))
            colors.forEachIndexed{i,c->
                val path=Path()
                path.moveTo(0f,h)
                for(v in 0..110){
                    val f=v/110.0
                    val y=.59+i*.078+.081*sin(f*9.5+3*i)+.042*cos(f*21+i*.4)+.011*sin(f*53+i)
                    path.lineTo((w*f).toFloat(),(h*y).toFloat())
                }
                path.lineTo(w,h);path.close();drawPath(path,c)
            }
            drawRect(Brush.horizontalGradient(listOf(Color(0xEF081320),Color.Transparent),0f,w*.77f))
        }
        Column(M.padding(19.dp)){
            Row(verticalAlignment=Alignment.CenterVertically){Sym(if(p?.charge==true)I.Bolt else I.Air,size=18,color=a);W(7)
                Ink((if(g.demo)"Demo · " else "")+if(p==null)t("Abfahrt planen","Plan departure")else if(p.charge)t("Laden","Charging")else t("Nächste Abfahrt","Next departure"),13,a,FontWeight.SemiBold)}
            H(8);Ink(if(p!=null)hours(time) else "– – : – –",41,weight=FontWeight.SemiBold)
            H(5)
            val next=p?.next()
            Ink(if(p==null)t("Zeit auswählen","Choose a time") else listOfNotNull(next?.dayOfWeek?.getDisplayName(DayStyle.FULL,Locale.forLanguageTag(g.language)),p.daysText(),p.temperature?.let(g::temp)).joinToString("  ·  "),13,Dim)
        }
    }
}
@Composable fun Planner(g:Garage){
    val active=g.car.plans
    val all=active+g.templates
    val first=all.filter{it.enabled && it.valid}.minByOrNull{it.next()?:LocalDateTime.MAX}
    ScreenPad{
        Dawn(g,first)
        H(15)
        Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
            Chip(g,t("Abfahrt","Departure"),I.Add,true,M.weight(1f)){g.openPlan(Plan(local=!g.demo&&g.route!=Route.FLEET))}
            Chip(g,t("Ladezeit","Charge time"),I.Add,true,M.weight(1f)){g.openPlan(Plan(charge=true,mask=if(g.demo)127 else 62,start=1320,end=360,local=!g.demo&&g.route!=Route.FLEET))}
        }
        H(14)
        Hint(if(g.demo)t("In der Demo testest du die Zeiten am Modell. Vorlagen und Erinnerungen bleiben auf diesem Gerät.","You’re testing schedules on the model. Templates and reminders stay on this device.")
            else t("Nur vom Auto bestätigte Pläne laufen im Fahrzeug. Vorlagen und Erinnerungen bleiben auf diesem Gerät.","Only schedules confirmed by the car run in it. Templates and reminders stay on this phone."))
        Section(if(g.demo)t("Im Demoauto","In the demo car")else t("Im Fahrzeug","On the vehicle"),t("Ortszeit","Local time"))
        if(active.isEmpty()){
            Hint(if(g.demo)t("Kein Zeitplan","No schedules")else if(g.car.planKinds.size==2)t("Keine gespeicherten Zeiten","No schedules found")else t("Noch keine bestätigten Pläne geladen.","No confirmed schedules loaded yet."))
        }
        active.forEach{PlanRow(g,it)}
        if(!g.demo && g.car.planKinds.size==1)Hint(if(true in g.car.planKinds)t("Abfahrten nicht bestätigt","Departures unverified")else t("Ladepläne nicht bestätigt","Charging schedules unverified"))
        if(!g.demo){H(8);Chip(g,t("Zeitpläne abrufen","Fetch schedules"),I.Sync,enabled=!g.busy){g.hub.refresh(true,true)}}
        Section(t("Meine Vorlagen","My templates"),t("Lokal","Local"))
        if(g.templates.isEmpty())Hint(t("Speichere unter Abfahrt oder Ladezeit eine Vorlage.","Save a template under Departure or Charge time."))
        g.templates.forEach{PlanRow(g,it)}
    }
}
@Composable private fun PlanRow(g:Garage,p:Plan){
    Item(if(p.charge)I.Bolt else I.Air,p.humanTime(),if(p.enabled)p.temperature?.let{g.temp(it)}?:"" else t("Aus","Off"),
        detail=listOfNotNull(p.daysText(),p.location.ifBlank{null},if(p.reminder)t("Erinnerung","Reminder")else null).joinToString(" · "),color=if(p.enabled)Chalk else Muted){g.openPlan(p)}
    Line()
}
@Composable fun PlanForm(g:Garage){
    var p by remember(g.draft){mutableStateOf(g.draft)}
    val ctx=LocalContext.current
    val exists=g.draft.id!=0L
    val live=!g.demo&&!p.local
    fun chooseTime(time:Int,apply:(Int)->Unit){
        val m=time.coerceAtLeast(0)
        TimePickerDialog(ctx,android.R.style.Theme_Material_Dialog_Alert,{_,h,n->apply(h*60+n)},m/60,m%60,true).show()
    }
    Ink(if(p.charge)t("Ladezeit","Charge time")else t("Abfahrt","Departure"),26,weight=FontWeight.Bold)
    H()
    if(!exists || g.draft.local){
        Picker(g,listOf("car" to if(g.demo)t("Im Demoauto","Demo car")else t("Im Fahrzeug","In vehicle"),"local" to t("Vorlage","Template")),
            if(p.local)"local" else "car"){p=p.copy(local=it=="local",reminder=false)}
        H(9)
    }
    BoxGroup{
        if(p.charge){
            Item(I.Schedule,t("Start","Start"),if(p.start<0)"–"else hours(p.start)){chooseTime(if(p.start<0)1320 else p.start){p=p.copy(start=it)}}
            if(p.end>=0 && p.start>=0)TextButton(onClick={p=p.copy(start=-1)}){Text(t("Start offen lassen","No start time"))}
        }
        Item(I.Alarm,if(p.charge)t("Ende","End") else t("Abfahrtszeit","Departure time"),if(p.end<0)"–" else hours(p.end),tint=accent(g)){
            chooseTime(if(p.end<0)450 else p.end){p=p.copy(end=it)}
        }
        if(p.charge && p.start>=0 && p.end>=0)TextButton(onClick={p=p.copy(end=-1)}){Text(t("Ende offen lassen","No end time"))}
        if(!p.charge){
            Toggle(g,t("Temperatur setzen","Set temperature"),p.temperature!=null,I.Thermostat){
                p=p.copy(temperature=if(it)20.0 else null)
            }
            if(p.temperature!=null){
                Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.SpaceBetween){
                    val v=p.temperature?:20.0
                    Orb(g,I.Remove,"−",enabled=v>15){p=p.copy(temperature=v-.5)}
                    Ink(g.temp(v),24,accent(g),FontWeight.Bold)
                    Orb(g,I.Add,"+",enabled=v<28){p=p.copy(temperature=v+.5)}
                }
                Hint(t("Tesla merkt sich die Abfahrtszeit. Die Temperatur wird jetzt als allgemeiner Klimawert gesetzt und gilt auch außerhalb des Plans.",
                    "Tesla saves the departure time. The cabin temperature is set immediately for the whole car and also applies outside this schedule."),M.padding(vertical=11.dp))
            }
        }
        Toggle(g,t("Aktiv","Enabled"),p.enabled,I.CheckCircleOutline){p=p.copy(enabled=it)}
        Toggle(g,t("Einmalig","Once"),p.once,I.RepeatOne){p=p.copy(once=it,mask=if(it)1 shl(LocalDate.now().dayOfWeek.value%7)else if(g.demo && p.charge)127 else 62)}
    }
    H(12)
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(4.dp)){
        for(i in 1..7){
            val bit=1 shl (i%7);val on=p.mask and bit!=0
            Box(M.weight(1f).height(42.dp).clip(Pill).background(if(on)accent(g)else Chalk.copy(.08f))
                .tap{p=p.copy(mask=if(p.once)bit else (p.mask xor bit).takeIf{it!=0}?:p.mask)},contentAlignment=Alignment.Center){
                Ink(DayOfWeek.of(i).getDisplayName(DayStyle.SHORT,Locale.forLanguageTag(g.language)).trimEnd('.'),12,if(on)Night else Chalk,FontWeight.Bold)
            }
        }
    }
    H(14)
    Field(p.location,t("Bezeichnung","Name"),limit=30){p=p.copy(location=it)}
    if(live){
        val c=g.car
        val valid=c.latitude!=null && c.longitude!=null && g.now-c.locationAt in 0..60000L && c.active
        H(9)
        Chip(g,if(p.hasPoint)t("Standort gewählt","Location selected")else t("Aktuellen Fahrzeugstandort verwenden","Use current vehicle location"),
            I.LocationOn,on=p.hasPoint,enabled=valid){p=p.copy(lat=c.latitude,lon=c.longitude)}
        if(!valid&&!p.hasPoint)Item(I.Refresh,t("Standort aktualisieren","Refresh location"),detail=t("Tesla benötigt die Standortfreigabe.","Allow vehicle location in Tesla.")){g.hub.refresh(true,true)}
    }
    if(p.local){
        Toggle(g,t("Lokal erinnern","Remind me"),p.reminder,I.Notifications,t("Android bestimmt den genauen Zeitpunkt.","Android controls exact delivery.")){
            p=p.copy(reminder=it)
        }
        AllowNotices(p.reminder)
    }
    H(14)
    val save=if(p.local)t("Vorlage speichern","Save template")else if(g.demo)t("In Demo übernehmen","Apply to demo")else t("Im Tesla speichern","Save to Tesla")
    MainButton(g,save,I.Done,enabled=p.valid&&(!live||p.hasPoint)&&!g.busy){
        val next=if(p.local!=g.draft.local)p.copy(id=0)else p
        g.savePlan(next)
    }
    if(exists){
        H(10)
        Item(I.DeleteOutline,t("Löschen","Delete"),color=Danger,arrow=false){
            if(g.draft.local || g.demo)g.ask(t("Zeitplan löschen?","Delete schedule?"),g.draft.humanTime(),t("Löschen","Delete"),true){g.savePlan(g.draft,true)}
            else g.savePlan(g.draft,true)
        }
    }
}
