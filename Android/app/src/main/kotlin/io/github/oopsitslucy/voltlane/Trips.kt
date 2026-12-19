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
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import java.time.temporal.ChronoUnit

@Composable fun Trips(g:Garage)=ScreenPad{
    val report=g.report
    val entries=report.days
    val lang=Locale.forLanguageTag(g.language)
    if(entries.isEmpty()){
        H()
        Ink(t("Deine Fahrten","Your drives"),26,weight=FontWeight.Bold)
        H()
        Hint(t("Verbinde Not a Tesla App für Tageswerte, Wochenvergleiche und deine Jahresprognose.",
               "Connect Not a Tesla App for day-by-day distances, weekly comparisons and an annual forecast."))
        H()
        ReportSettings(g)
        return@ScreenPad
    }
    val today=LocalDate.now()
    var length by remember{mutableIntStateOf(0)}
    var index by remember{mutableIntStateOf(0)}
    val window=remember(entries,length,index,today){TripPeriod.select(entries,length,index,today)}
    var focus by remember(window){mutableStateOf<LocalDate?>(null)}
    val previous=TripPeriod.select(entries,length,window.offset+1,today)
    val canBack=previous.offset>window.offset
    val canForward=window.offset>0
    fun step(old:Boolean){if(old && canBack)index=window.offset+1 else if(!old && canForward)index=window.offset-1}
    val pattern=DateTimeFormatter.ofPattern("dd MMM",lang)
    val label=if(g.language=="de")"T" else if(g.language=="fr")"j" else "d"
    Picker(g,listOf("0" to t("Woche","Week"),"7" to "7 $label","14" to "14 $label","30" to "30 $label"),length.toString(),center=true){
        index=0;length=it.toInt()
    }
    H()
    val color=accent(g)
    val selected=focus
    val dates=List(window.length){window.start.plusDays(it.toLong())}
    val dayValue=selected?.let(window::lookup)
    Column(M.fillMaxWidth().glass(g,color,RR).padding(horizontal=14.dp,vertical=12.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){
            IconButton(onClick={step(true)},enabled=canBack,modifier=M.size(42.dp)){
                Sym(I.ChevronLeft,t("Früher","Earlier"),color=if(canBack)Chalk else Muted.copy(.3f))
            }
            Column(M.weight(1f).clip(Pill).tap{index=0;focus=null},horizontalAlignment=Alignment.CenterHorizontally){
                Ink(if(selected!=null)selected.format(DateTimeFormatter.ofPattern("EEE, dd MMM",lang))
                    else window.start.format(pattern)+" – "+window.end.format(pattern),15,Dim,center=true)
            }
            IconButton(onClick={step(false)},enabled=canForward,modifier=M.size(42.dp)){
                Sym(I.ChevronRight,t("Später","Later"),color=if(canForward)Chalk else Muted.copy(.3f))
            }
        }
        H(7)
        Ink(g.distance(if(selected!=null)dayValue else window.total,1),33,weight=FontWeight.SemiBold,mod=M.fillMaxWidth(),center=true)
        H(4)
        val delta=window.total-previous.total
        val status=when{
            selected!=null->if(dayValue==null)t("Kein Messwert","No reading")else t("Tagesstrecke","Daily distance")
            window.samples.isEmpty()->t("Keine Messwerte","No readings")
            !canBack||previous.samples.isEmpty()->t("Gesamtstrecke","Total distance")
            else->(if(delta>0)"+"else "")+g.distance(delta,1)+"  ·  "+t("zur Vorperiode","vs previous")
        }
        Ink(status,13,if(selected!=null)Chalk else color,mod=M.fillMaxWidth(),center=true)
        H(24)
        val spoken=dates.joinToString(". "){it.format(pattern)+" "+g.distance(window.lookup(it),1)}
        Canvas(M.height(128.dp).fillMaxWidth().semantics{contentDescription=spoken}
            .pointerInput(window){var dx=0f
                detectHorizontalDragGestures(onDragStart={dx=0f},onDragEnd={if(abs(dx)>40.dp.toPx())step(dx>0)}){ev,x->ev.consume();dx+=x}
            }.pointerInput(window){detectTapGestures{pt->
                val pick=dates[(pt.x/size.width*dates.size).toInt().coerceIn(0,dates.lastIndex)]
                focus=if(pick==focus)null else pick
            }}){
            val w=size.width/dates.size
            val h=size.height
            val stride=min(25.dp.toPx(),w*.62f)
            val peak=max(1.0,window.peak)
            for(i in 0..3)drawLine(Color.White.copy(.06f),Offset(0f,h*i/3),Offset(size.width,h*i/3))
            dates.forEachIndexed{i,d->
                val km=window.lookup(d)
                val sizeH=max(2.dp.toPx(),((km?:0.0)/peak*h).toFloat())
                val tone=when{km==null->Color.White.copy(.12f);selected!=null&&selected!=d->color.copy(.35f);d==selected->Chalk;else->color}
                drawRoundRect(Brush.verticalGradient(listOf(tone,tone.copy(tone.alpha*.38f)),h-sizeH,h),
                    Offset((i+.5f)*w-stride/2,h-sizeH),Size(stride,sizeH),CornerRadius(stride*.42f))
            }
        }
        H(10)
        Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.SpaceBetween){
            if(length<14)dates.forEach{d->
                Ink(if(window.calendar)d.dayOfWeek.getDisplayName(TextStyle.SHORT,lang).take(2)else d.dayOfMonth.toString(),
                    12,if(d==today)color else Dim,mod=M.weight(1f),center=true)
            }else listOf(0,dates.lastIndex/2,dates.lastIndex).forEach{i->Ink(dates[i].format(pattern),12,Dim)}
        }
        H(12)
    }
    H()
    Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Hint(t("Wischen oder Balken antippen","Swipe or tap a bar"),M.weight(1f))
        if(canForward)Chip(g,t("Heute","Today"),I.Today,compact=true){index=0}
    }
    Section(t("Jahresübersicht","Annual overview"),entries.maxOf{it.day}.year.toString())
    BoxGroup{
        Item(I.Route,t("Gefahren","Distance"),g.distance(report.year),arrow=false)
        Line();Item(I.TrendingUp,t("Prognose","Forecast"),g.distance(report.forecast),tint=color,arrow=false)
        Line();Item(I.Speed,t("Kilometerstand","Odometer"),g.distance(report.odometer),arrow=false)
    }
    Section(t("Jahresziel","Annual target"),g.distance(g.look.goal.toDouble()))
    LinearProgressIndicator({((report.year?:0.0)/g.look.goal).toFloat().coerceIn(0f,1f)},M.fillMaxWidth(),color=color)
    Meter(g,g.look.goal.toFloat(),1000f..120000f,1000f){g.style(g.look.copy(goal=it.roundToInt()))}
    Section(t("Einzelne Tage","Daily details"))
    BoxGroup{
        dates.reversed().filter{it<=today}.forEachIndexed{i,d->
            if(i>0)Line()
            val n=window.lookup(d)
            Item(null,d.format(DateTimeFormatter.ofPattern("EEE, dd MMM",lang)),g.distance(n,1),tint=if(d==selected)color else Dim,arrow=false){focus=if(focus==d)null else d}
        }
    }
    H()
    Hint((if(g.demo)"Demo"else "Not a Tesla App")+"  ·  "+dateText(report.observed))
    if(!g.demo){H();ReportSettings(g)}
}
