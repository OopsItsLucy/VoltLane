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

import android.graphics.Bitmap
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.result.PickVisualMediaRequest
import androidx.compose.ui.graphics.drawscope.Stroke
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
import org.json.JSONObject

@Composable private fun PhotoButton(g:Garage,title:String,done:(Bitmap)->Unit){
    val ctx=LocalContext.current
    var loading by remember{mutableStateOf(false)}
    val launcher=rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()){uri->
        if(uri!=null){
            loading=true
            g.scope.launch{
                val image=withContext(Dispatchers.IO){runCatching{loadPhoto(ctx,uri)}.getOrNull()}
                loading=false
                if(image!=null)done(image)
                else {Trace.event(EventCode.PHOTO_INVALID);g.toast(t("Bild konnte nicht geöffnet werden.","Could not open this photo."))}
            }
        }
    }
    Chip(g,if(loading)t("Laden …","Loading…")else title,I.PhotoLibrary,on=true,enabled=!loading){
        launcher.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
    }
}
@Composable private fun Slide(g:Garage,name:String,value:Float,range:ClosedFloatingPointRange<Float>,step:Float,done:(Float)->Unit){
    var d by remember{mutableStateOf<Float?>(null)}
    Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Ink(name,13,Dim,mod=M.width(96.dp),lines=2)
        Slider((d?:value).coerceIn(range),{d=round(it/step)*step},M.weight(1f),valueRange=range,onValueChangeFinished={d?.let(done);d=null},
            colors=SliderDefaults.colors(activeTrackColor=accent(g),thumbColor=Chalk,inactiveTrackColor=Chalk.copy(.1f)))
        Ink(arc(d?:value),12,Chalk,mod=M.width(42.dp),center=true)
    }
}
@Composable fun PlatePanel(g:Garage){
    val l=g.look
    var pic by remember{mutableStateOf<Bitmap?>(null)}
    var x by remember{mutableFloatStateOf(.5f)}
    var y by remember{mutableFloatStateOf(.5f)}
    var zoom by remember{mutableFloatStateOf(1f)}
    Ink(t("Heckansicht","Rear view"),18,weight=FontWeight.Bold)
    H(8)
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Field(l.plate,t("Kennzeichen","Plate"),M.weight(2.4f),limit=10){v->
            g.style(l.copy(plate=v.uppercase().filter{it.isLetterOrDigit() || it in " -"}.take(10),hiddenPlate=false))
        }
        Field(l.plateTag,t("Land","Country"),M.weight(1f),limit=3){g.style(l.copy(plateTag=it.uppercase().filter{c->c.isLetterOrDigit()}.take(3)))}
    }
    H(9)
    val opts=listOf("graphite" to t("Graphit","Graphite"),"europe" to t("Europa","Europe"),"midnight" to t("Gold","Gold"),"coast" to t("Küste","Coast"),"aurora" to "Aurora")
    Picker(g,opts,l.plateMode){
        val pair=platePalette.getValue(it)
        g.style(l.copy(plateMode=it,compact=it=="coast",ink=pair.first,fill=pair.second,pixels=""))
    }
    Toggle(g,t("Kompaktes Format","Compact plate"),l.compact){
        val drop=pic==null && l.plateMode=="picture"
        g.style(l.copy(compact=it,pixels=if(drop)""else l.pixels,plateMode=if(drop)"graphite"else l.plateMode))
    }
    Row(verticalAlignment=Alignment.CenterVertically){Ink(t("Textschatten","Text shadow"),15,mod=M.weight(1f));Ink("${l.shade} %",14,Dim)}
    Meter(g,l.shade.toFloat(),0f..85f,1f){g.style(l.copy(shadow=it>0,shade=it.roundToInt()))}
    Toggle(g,t("Kennzeichen verbergen","Hide plate"),l.hiddenPlate){g.style(l.copy(hiddenPlate=it))}
    H(12)
    PhotoButton(g,t("Eigenes Foto","Choose photo")){pic=it;x=.5f;y=.5f;zoom=1f}
    val img=pic
    if(img!=null){
        H(10)
        val src=plateCrop(img,l.compact,zoom,x,y)
        Canvas(M.height(185.dp).fillMaxWidth().clip(RR).background(Color.Black).pointerInput(img,zoom,l.compact){
            detectDragGestures{change,pan->
                change.consume()
                x=(x+pan.x/size.width).coerceIn(0f,1f)
                y=(y+pan.y/size.height).coerceIn(0f,1f)
            }
        }){
            val f=min(size.width/img.width,size.height/img.height)
            val left=(size.width-img.width*f)/2;val top=(size.height-img.height*f)/2
            drawImage(img.asImageBitmap(),dstOffset=IntOffset(left.roundToInt(),top.roundToInt()),dstSize=IntSize((img.width*f).toInt(),(img.height*f).toInt()))
            drawRect(Mint,Offset(left+src.left*f,top+src.top*f),Size(src.width()*f,src.height()*f),style=Stroke(2.dp.toPx()))
        }
        Slide(g,"Zoom",zoom,1f..5f,.1f){zoom=it}
        Slide(g,t("Horizontal","Horizontal"),x*100,0f..100f,1f){x=it/100f}
        Slide(g,t("Vertikal","Vertical"),y*100,0f..100f,1f){y=it/100f}
        MainButton(g,t("Ausschnitt übernehmen","Use crop"),I.Done){
            g.scope.launch{
                val data=withContext(Dispatchers.Default){runCatching{makePlate(img,l.compact,zoom,x,y)}.getOrNull()}
                if(data!=null && validPlate(data,l.compact)){
                    g.style(g.look.copy(plateMode="picture",compact=l.compact,pixels=data,hiddenPlate=false));Trace.event(EventCode.PHOTO_DONE)
                }else{Trace.event(EventCode.JPEG_FAIL);g.toast(t("Bitte ändere den Ausschnitt.","Try another crop."))}
            }
        }
    }
    if(l.plateMode=="picture")Item(I.Delete,t("Foto entfernen","Remove photo")){pic=null;g.style(l.copy(plateMode="graphite",pixels=""))}
    H(10);Hint(t("Nur der neu berechnete Ausschnitt wird gespeichert. Das Widget zeigt kein Kennzeichen.","Only the new crop is saved. The widget hides your plate."))
    GarageColor(g,t("Schrift","Lettering"),l.ink){g.style(l.copy(ink=it))}
    if(l.plateMode!="picture")GarageColor(g,t("Hintergrund","Background"),l.fill){g.style(l.copy(fill=it))}
}
@Composable fun WheelsPanel(g:Garage){
    var pic by remember{mutableStateOf<Bitmap?>(null)}
    var fit by remember{mutableStateOf(Fit())}
    var measured by remember{mutableStateOf<WheelLab.Analysis?>(null)}
    var profile by remember{mutableStateOf("all")}
    var n by remember{mutableIntStateOf(5)}
    var breadth by remember{mutableFloatStateOf(.38f)}
    var phase by remember{mutableFloatStateOf(0f)}
    var bend by remember{mutableFloatStateOf(.14f)}
    var inches by remember{mutableIntStateOf(19)}
    var depth by remember{mutableIntStateOf(40)}
    var flat by remember{mutableStateOf(true)}
    val l=g.look
    val current=g.wheels.firstOrNull{it.id==l.displayedWheel}
    val img=pic
    fun apply(manualTint:String?=null){
        val form=WheelLab.shape(n,phase.toDouble(),breadth.toDouble(),bend.toDouble(),inches,depth,flat,false)
        if(WheelLab.valid(form))g.style(g.look.copy(wheel="photo",photoWheel=form,rims=manualTint?:g.look.rims,follow=false))
    }
    fun scan(b:Bitmap,auto:Boolean){
        g.scope.launch{
            val loc=if(auto)withContext(Dispatchers.Default){WheelLab.edge(b)} else fit
            val v=withContext(Dispatchers.Default){WheelLab.analyze(b,loc)}
            fit=loc;measured=v;n=v.n;phase=v.phi.toFloat();breadth=v.width.toFloat();bend=v.curve.toFloat()
            flat=abs(bend)<.063;apply(v.tint);Trace.event(EventCode.PHOTO_DONE)
        }
    }
    Row(verticalAlignment=Alignment.CenterVertically){
        Ink(current?.label?:t("Eigene Felge","Custom wheel"),19,weight=FontWeight.Bold,mod=M.weight(1f),lines=2)
        PhotoButton(g,t("Aus Foto","From photo")){pic=it;scan(it,true)}
    }
    BrakeSwatches(g)
    H(9)
    if(img==null){
        Chip(g,t("Serienfelgen","Factory wheels")+" · "+l.model.family,I.Refresh,on=l.wheel=="standard"){
            g.style(l.copy(wheel="standard",rims="A3ABB3",follow=false))
        }
        Picker(g,listOf("all" to t("Alle","All"))+(18..22).map{it.toString() to "$it″"},profile){profile=it}
        val groups=g.wheels.filter{it.id!="standard" && (profile=="all" || it.diameter.toString()==profile)}
            .groupBy{wheelFamilies[it.id]?:"VoltLane"}
        groups.keys.sortedBy{if(it==l.model.family)0 else 1}.forEach{family->
            H(12)
            Ink(family,16,weight=FontWeight.SemiBold)
            groups.getValue(family).chunked(2).forEach{row->
                Row(M.fillMaxWidth().padding(vertical=4.dp),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    row.forEach{rim->Chip(g,rim.label,on=rim.id==l.displayedWheel,mod=M.weight(1f)){
                        g.style(l.copy(wheel=rim.id,rims=rim.tint,follow=false))
                    }}
                    if(row.size==1)Spacer(M.weight(1f))
                }
            }
        }
        if(l.photoWheel.isNotEmpty())Item(I.Star,t("Eigene Felge","Custom wheel")){g.style(l.copy(wheel="photo"))}
    }else{
        Hint(t("Markiere den Metallrand. Ziehe den Mittelpunkt auf die Nabe.","Trace the metal rim. Drag the center to the hub."))
        val tint=accent(g)
        H(8)
        Canvas(M.fillMaxWidth().height(223.dp).clip(RR).background(Color.Black)
            .pointerInput(img){detectDragGestures{change,_->change.consume()
                val f=min(size.width.toFloat()/img.width,size.height.toFloat()/img.height)
                val loc=change.position
                fit=fit.copy(x=((loc.x-(size.width-img.width*f)*.5f)/(img.width*f)).coerceIn(.1f,.9f),y=((loc.y-(size.height-img.height*f)*.5f)/(img.height*f)).coerceIn(.1f,.9f))
            }}){
            val f=min(size.width/img.width,size.height/img.height)
            val w=img.width*f;val h=img.height*f
            val offset=Offset((size.width-w)/2,(size.height-h)/2)
            drawImage(img.asImageBitmap(),dstOffset=IntOffset(offset.x.roundToInt(),offset.y.roundToInt()),dstSize=IntSize(w.toInt(),h.toInt()))
            val cp=offset+Offset(w*fit.x,h*fit.y)
            val rad=fit.radius*min(w,h)
            drawOval(tint,cp-Offset(rad*fit.aspect,rad),Size(2*rad*fit.aspect,2*rad),style=Stroke(1.7.dp.toPx()))
            drawCircle(tint,4.dp.toPx(),cp)
        }
        Slide(g,t("Radius","Radius"),fit.radius*100,12f..50f,.5f){fit=fit.copy(radius=it/100)}
        Slide(g,t("Breite","Width"),fit.aspect*100,40f..145f,1f){fit=fit.copy(aspect=it/100)}
        Chip(g,t("Neu erkennen","Scan again"),I.CenterFocusStrong,true){scan(img,false)}
        if((measured?.confidence?:1.0)<.62){H(8);Hint(t("Erkennung unsicher. Bitte prüfe die Speichen.","Low confidence. Please check the spokes."),color=Fire)}
        Section(t("Form","Shape"))
        Slide(g,t("Speichen","Spokes"),n.toFloat(),3f..24f,1f){n=it.toInt();apply()}
        Slide(g,t("Breite","Width"),breadth*100,12f..88f,1f){breadth=it/100;apply()}
        Slide(g,t("Drehung","Rotation"),phase*57.29578f,-180f..180f,1f){phase=it/57.29578f;apply()}
        Toggle(g,t("Gerade Speichen","Straight spokes"),flat){flat=it;apply()}
        if(!flat)Slide(g,t("Schwung","Curve"),bend*100,-80f..80f,1f){bend=it/100;apply()}
        Slide(g,t("Tiefe","Depth"),depth.toFloat(),0f..100f,1f){depth=it.toInt();apply()}
        Picker(g,listOf("18" to "18″","19" to "19″","20" to "20″"),inches.toString()){inches=it.toInt();apply()}
        Item(I.Check,t("Auswahl behalten","Keep selection")){pic=null}
    }
    GarageColor(g,t("Felgenfarbe","Wheel color"),l.displayedRims){g.style(l.copy(wheel=l.displayedWheel,rims=it))}
    H()
    Hint(t("Die 3D-Form ist eine Annäherung. Das Originalbild bleibt auf dem Gerät.","The 3D shape is an approximation. The original photo stays on this device."))
    H();DesignExchange(g,true)
}
