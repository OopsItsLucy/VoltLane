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

import org.json.JSONObject
import org.json.JSONArray
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable fun BrakeSwatches(g:Garage){
    val l=g.look
    val brakeColors=listOf("DCE0E5","D72129","FCCA16","236BD1","9821E4","262930")
    GarageColor(g,t("Bremssättel","Brake calipers"),l.calipers.ifEmpty{l.factoryBrake},brakeColors,l.calipers.isEmpty()){
        g.style(l.copy(calipers=it))
    }
}

@Composable fun GarageColor(g:Garage,title:String,selected:String,colors:List<String> = palette,factory:Boolean?=null,onSet:(String)->Unit){
    var custom by remember{mutableStateOf(false)}
    var customHex by remember{mutableStateOf(selected)}
    Row(M.fillMaxWidth().padding(top=15.dp),verticalAlignment=Alignment.CenterVertically){
        Ink(title,18,weight=FontWeight.SemiBold,mod=M.weight(1f))
        if(factory!=null)Chip(g,t("Serie","Standard"),I.Refresh,compact=true,on=factory){custom=false;onSet("")}
        Chip(g,"#$selected",I.Colorize,compact=true,on=custom){customHex=selected;custom=!custom}
    }
    Swatches(g,selected,colors){onSet(it);customHex=it}
    if(custom){
        Field(customHex,t("Eigene Farbe","Custom color")+" · HEX",limit=7){s->
            customHex=s.removePrefix("#").uppercase().filter{it in "0123456789ABCDEF"}.take(6)
            if(paintRE.matches(customHex))onSet(customHex)
        }
        val value=hex(selected)
        listOf(value.red,value.green,value.blue).forEachIndexed{i,f->
            Row(verticalAlignment=Alignment.CenterVertically){
                Ink(listOf("R","G","B")[i],12,Dim)
                W(11)
                Meter(g,f*255,0f..255f,1f){
                    val v=it.roundToInt().toString(16).padStart(2,'0').uppercase()
                    customHex=selected.replaceRange(i*2,i*2+2,v);onSet(customHex)
                }
            }
        }
    }
}
@Composable fun StudioPanel(g:Garage){
    val l=g.look;val car=l.model
    val change: (Model,String)->Unit={m,e->
        val look=l.choose(m,e)
        g.style(look.copy(rims=g.wheels.firstOrNull{it.id==look.wheel}?.tint?:look.rims))
        g.view()
    }
    Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Column(M.weight(1f)){
            Ink(car.family,23,weight=FontWeight.Bold)
            if(car.title.isNotBlank())Ink(car.title,13,Dim)
        }
        Chip(g,t("Modell","Model"),I.DirectionsCar,on=true){g.sheet=Panel.CHOOSE_BODY}
    }
    H(6)
    if(car.variants.size>1)Picker(g,car.variants.map{it to if(it=="base")t("Serie","Standard")else it.replaceFirstChar{v->v.uppercase()}},l.edition){change(car,it)}
    H(5)
    if(l.series=="classic3" || l.series=="originalY"){
        H(7)
        Ink(t("Mittelkonsole","Center console"),13,Dim)
        val classic=l.series=="classic3"
        Picker(g,listOf("auto" to t("Auto","Auto"),"early" to if(classic)"2017–2020" else "2020",
            "late" to if(classic)"2021–2023" else "2021–2025"),
            when(l.earlyConsole){true->"early";false->"late";null->"auto"}){selected->
            g.style(l.copy(earlyConsole=when(selected){"early"->true;"late"->false;else->null}))
        }
        H(5)
    }
    Field(l.nick,t("Fahrzeugname","Vehicle name"),limit=28){g.style(l.copy(nick=it))}
    GarageColor(g,t("Lack","Paint"),l.paint){g.style(l.copy(paint=it,follow=false))}
    Toggle(g,t("Satiniert","Satin"),l.satin){g.style(l.copy(satin=it))}
    Line()
    Item(I.DonutLarge,Page.WHEEL.label(),g.wheels.firstOrNull{it.id==l.displayedWheel}?.label?:t("Eigene Felge","Custom wheel")){g.go(Page.WHEEL)}
    Line()
    BrakeSwatches(g)
    Line()
    Item(I.Badge,Page.PLATE.label(),if(l.hiddenPlate)"•••" else l.plate){g.go(Page.PLATE)}
    Line()
    GarageColor(g,t("Innenraum","Interior"),l.seats,listOf("E1E0DB","F8F5F1","18191C","54473B","9B6444","A68D72","862D3F","344254")){
        g.style(l.copy(seats=it))
    }
    Toggle(g,t("Dunkle Zierleisten","Dark trim"),l.trim){g.style(l.copy(trim=it))}
    Toggle(g,t("Getönte Scheiben","Tinted glass"),l.tinted){g.style(l.copy(tinted=it))}
    if(car.lip)Toggle(g,t("Spoilerlippe","Rear spoiler"),l.lip,enabled=l.edition=="base"){g.style(l.copy(spoiler=it))}
    Toggle(g,t("Tagfahrlicht","Running lights"),l.lights){g.style(l.copy(lights=it))}
    Section(t("Licht","Lighting"))
    Picker(g,mapNames.map{it.key to it.value},l.studio){g.style(l.copy(studio=it))}
    Section(t("Santa-Modus","Santa mode"))
    Picker(g,listOf("auto" to t("Automatisch","Auto"),"on" to t("An","On"),"off" to t("Aus","Off")),l.winter){
        g.style(l.copy(winter=it));g.view()
    }
    Hint(t("Tippe auf den Schlitten. Automatisch funktioniert, wenn das Auto einen aktuellen Santa-Status liefert.","Tap the sleigh. Auto requires a recent Santa status from the vehicle."))
    H(10)
    Toggle(g,t("Effekte","Effects"),l.fx){g.style(l.copy(fx=it))}
    Toggle(g,t("Bewegung reduzieren","Reduce motion"),l.reduce){g.style(l.copy(reduce=it))}
    Toggle(g,t("Markierungen","Markers"),l.markers){g.style(l.copy(markers=it))}
    if(!g.demo) {
        Section(t("Vom Fahrzeug","From vehicle"))
        val suggested=g.car.appearance
        if(suggested!=null) {
            Item(I.AutoAwesome,t("Fahrzeugdesign übernehmen","Apply vehicle design"),detail=listOf(suggested.series,suggested.paint,suggested.wheel).filter{it.isNotBlank()}.joinToString(" · ")){
                g.hub.useAppearance(suggested)
            }
        }else Item(I.Refresh,t("Design abrufen","Fetch vehicle design")){g.hub.refresh(true,false)}
        Hint(t("Die Auswahl ändert nur die Darstellung in VoltLane.","These selections only change the rendering in VoltLane."))
    }
    Presets(g)
    Section(t("Design teilen","Share design"))
    DesignExchange(g)
    Item(I.Restore,t("Design zurücksetzen","Reset design"),color=Fire){
        g.ask(t("Design zurücksetzen?","Reset design?"),t("Nur die Darstellung wird zurückgesetzt.","Only visual settings will be reset.")){
            g.style(Look(nick=l.nick,quick=l.quick,order=l.order,language=l.language,accent=l.accent,glass=l.glass,
                miles=l.miles,fahrenheit=l.fahrenheit,right=l.right));g.view()
        }
    }
}
@Composable fun ModelSheet(g:Garage){
    Ink(t("Modell wählen","Choose model"),24,weight=FontWeight.Bold);H()
    Hint(t("Nur die 3D-Ansicht ändert sich. Einige Varianten nutzen dieselbe Karosserie.","Only the 3D model changes. Some trims share a body."))
    models.groupBy{it.family}.forEach{(family,list)->
        Section(family)
        BoxGroup{
            list.forEach{m->
                Item(if(g.look.series==m.id)I.CheckCircle else I.DirectionsCar,m.title.ifBlank{family},color=if(g.look.series==m.id)accent(g)else Chalk){
                    g.style(g.look.choose(m,"base"))
                    g.view()
                    g.sheet=Panel.NONE
                }
            }
        }
    }
}
