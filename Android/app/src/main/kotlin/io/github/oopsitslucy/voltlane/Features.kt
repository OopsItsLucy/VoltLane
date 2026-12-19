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

import android.net.Uri
import android.content.Intent
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import androidx.compose.foundation.text.selection.SelectionContainer
fun updateText(x:Update):String=when(x.state){
    "available"->t("Bereit zur Installation","Ready to install")
    "downloading_wifi_wait"->t("Wartet auf WLAN","Waiting for Wi-Fi")
    "downloading","downloading_slow","downloading_unknown"->t("Wird geladen","Downloading")
    "scheduled"->t("Installation geplant","Installation scheduled")
    "installing"->t("Wird installiert","Installing")
    else->t("Kein Angebot gemeldet","No update reported")
}
fun dateText(ts:Long):String=if(ts<=0L)"–" else Instant.ofEpochMilli(ts).atZone(ZoneId.systemDefault())
    .format(DateTimeFormatter.ofPattern("dd MMM · HH:mm",Locale.forLanguageTag(Lex.choice)))
@Composable fun UpdateStrip(g:Garage) {
    val u=g.car.update
    if(!u.active)return
    Column(M.fillMaxWidth().padding(vertical=9.dp).glass(g,accent(g),RR).tap{g.go(Page.SOFTWARE)}.padding(16.dp)){
        Row(verticalAlignment=Alignment.CenterVertically){
            Sym(I.SystemUpdateAlt,color=accent(g));W()
            Column(M.weight(1f)){Ink(updateText(u),16,weight=FontWeight.Bold,lines=2);H(3);Ink(u.version.ifBlank{"Tesla"},13,Dim)}
            Sym(I.ChevronRight,color=Dim)
        }
        val percent=if(u.state=="installing")u.install else u.download
        if(percent!=null && !u.ready){
            H(12)
            Row(verticalAlignment=Alignment.CenterVertically){
                LinearProgressIndicator({percent/100f},M.weight(1f),color=accent(g),trackColor=Color.White.copy(.12f))
                W();Ink("$percent %",13)
            }
        }
        if(u.stamp>0){H(8);Hint(t("Stand","As of")+"  "+dateText(u.stamp))}
    }
}
@Composable fun SoftwarePage(g:Garage)=ScreenPad{
    val c=g.car
    val rep=g.report
    val x=c.update
    val build=c.version.substringBefore(" ").ifBlank{rep.firmware}
    H()
    Ink(t("Installierte Version","Installed version"),14,Dim)
    H(5)
    SelectionContainer{Ink(build.ifBlank{"–"},32,weight=FontWeight.SemiBold)}
    H(8)
    Hint(if(c.version.isBlank() && rep.firmware.isNotBlank())"Not a Tesla App · "+dateText(rep.observed) else
        (if(g.demo)"Demo" else "Tesla")+"  ·  "+dateText(if(x.stamp>0)x.stamp else c.timestamp))
    if(x.active)UpdateStrip(g) else {
        H(22)
        BoxGroup{Item(I.Info,updateText(x),detail=t("Ein fehlendes Angebot ist keine Bestätigung, dass du die neueste Version hast.","A missing offer does not confirm that your software is up to date."),arrow=false)}
    }
    if(x.ready){
        val possible=ControlGate.newer(x.version,build) && g.hub.commands
        H()
        MainButton(g,t("Installationsangebot prüfen","Review installation"),I.VerifiedUser,enabled=!g.busy && possible){
            g.act(Job("scheduleFirmware",version=x.version))
        }
        H(10)
        Hint(if(possible)t("Neue Live-Prüfung und Gerätebestätigung erforderlich. Während der Installation kann das Auto nicht gefahren werden.",
            "A new live check and device confirmation are required. You cannot drive during installation.")
            else t("Für die Installation brauchst du eine bestätigte neuere Version und Fleet-Steuerung.","Installation requires a confirmed newer version and Fleet controls."))
    }
    if(!g.demo) {
        H()
        Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
            if(g.hub.fleet)Chip(g,t("Speicher","Cache"),I.CloudDownload,mod=M.weight(1f),enabled=!g.busy){g.hub.refresh(false,false)}
            Chip(g,t("Live prüfen","Check live"),I.Refresh,mod=M.weight(1f),enabled=!g.busy){
                if(g.hub.radio.usable)g.hub.radio.refresh(9)else g.hub.refresh(true,false)
            }
        }
        if(g.info.isNotBlank()){H(10);Hint(g.info,color=Fire)}
    }
    Section(t("Mitteilungen","Notifications"))
    BoxGroup{
        Toggle(g,t("Fahrzeugupdates","Vehicle updates"),g.bool("updates"),I.Notifications,
            t("Einmal beim Erkennen und einmal beim Installationsangebot. Die Prüfung nutzt vorhandene Abrufe.",
                "Once when detected and once when ready to install. Uses existing data requests.")){
            g.set("updates",it);g.hub.publish()
        }
        AllowNotices(g.bool("updates"))
    }
    Section(t("Verlauf","History"))
    if(rep.fsd.isNotBlank())Item(I.Route,"FSD",rep.fsd,arrow=false)
    if(rep.releases.isEmpty())Item(I.Link,"Not a Tesla App",detail=t("Versionsverlauf verbinden","Connect update history")){g.go(Page.CONNECTIONS)}
    else BoxGroup{rep.releases.forEachIndexed{i,v->
        if(i>0)Line()
        Item(I.History,v.version,v.date,if(v.fsd.isNotBlank())"FSD · "+v.fsd else "",arrow=false)
    }}
}
@Composable fun MediaPage(g:Garage)=ScreenPad{
    val c=g.car
    val on=c.playing!=null && (g.demo||g.hub.commands||g.hub.radio.canSend)
    val color=accent(g)
    val phase=if(c.playing==true&&!g.look.reduce)g.now/1000L else 0
    Column(M.fillMaxWidth().glass(g,color,RR).padding(horizontal=16.dp,vertical=25.dp),horizontalAlignment=Alignment.CenterHorizontally){
        Canvas(M.fillMaxWidth().height(116.dp)){
            val n=51;val stride=size.width/n
            for(i in 0 until n){
                val v=.08f+abs(sin(i*.311f+phase*.34f)*cos(i*.071f+1.6f))*sin(i*PI.toFloat()/n)*.88f
                val delta=v*size.height*.47f
                drawLine(color.copy(.35f+v*.63f),Offset((i+.5f)*stride,center.y-delta),Offset((i+.5f)*stride,center.y+delta),stride*.52f,StrokeCap.Round)
            }
        }
        H(20)
        Ink(c.song.ifBlank{t("Keine Wiedergabe","No playback")},24,weight=FontWeight.SemiBold,lines=2,center=true)
        H(4);Ink(c.artist.ifEmpty{"–"},15,Dim,lines=2,center=true)
        H(26)
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(17.dp)){
            Orb(g,I.SkipPrevious,t("Zurück","Previous"),52,enabled=on&&!g.busy){g.act("previous")}
            Orb(g,if(c.playing==true)I.Pause else I.PlayArrow,if(c.playing==true)"Pause" else "Play",70,true,enabled=on&&!g.busy){g.act("play")}
            Orb(g,I.SkipNext,t("Weiter","Next"),52,enabled=on&&!g.busy){g.act("next")}
        }
    }
    H()
    if(c.volume!=null&&on){
        Section(t("Lautstärke","Volume"),arc(c.volume,0)+" %")
        Row(verticalAlignment=Alignment.CenterVertically){
            Sym(I.VolumeDown,color=Dim);W();Box(M.weight(1f)){Meter(g,c.volume.toFloat(),0f..100f,1f){g.act("volume",it)}};W();Sym(I.VolumeUp,color=Dim)
        }
    }
    if(!g.demo){
        Hint(t("Medienzugriff muss im Fahrzeug erlaubt sein.","Media access must be enabled in the car."))
        H();ConnectionStrip(g)
    }
}
@Composable fun SafetyPage(g:Garage)=ScreenPad{
    val c=g.car
    val available=g.demo||g.hub.commands
    BoxGroup{
        Item(I.Lock,lockText(c.locked),detail=if(c.bodyAt==0L)"" else dateText(c.bodyAt)){g.go(Page.DOORS)}
        Line()
        if(c.sentry!=null)Toggle(g,t("Wächtermodus","Sentry Mode"),c.sentry,I.Shield,enabled=!g.busy){g.act("sentry",if(it)1 else 0)}
        else Item(I.Shield,t("Wächtermodus","Sentry Mode"),"–"){g.sheet=Panel.OFFLINE}
    }
    Section(t("Fernzugriff","Remote access"))
    BoxGroup{
        Item(I.Key,actionName("drive"),detail=t("Vorübergehend schlüssellos fahren. Gerätebestätigung erforderlich.","Temporarily allow keyless driving. Requires device authentication."),enabled=available&&!g.busy){g.act("drive")}
        Line()
        Item(I.Garage,"HomeLink",detail=t("Nur bei freier Sicht und bestätigtem Standort.","Only with a clear view and confirmed location."),enabled=available&&!g.busy&&(g.demo||g.hub.account?.location==true)){g.act("garage")}
    }
    if(!available){H();Hint(t("Für diese beiden Aktionen brauchst du die Fleet-Steuerung.","These two controls require Fleet access."))}
    if(!g.demo){H();ConnectionStrip(g)}
    Section(t("Reifendruck","Tire pressure"),"bar")
    BoxGroup{
        val labels=listOf(t("Vorne links","Front left"),t("Vorne rechts","Front right"),t("Hinten links","Rear left"),t("Hinten rechts","Rear right"))
        c.pressures.forEachIndexed{i,v->
            if(i>0)Line()
            Item(if(c.warn[i])I.WarningAmber else I.TireRepair,labels[i],arc(v),tint=if(c.warn[i])Danger else Chalk,arrow=false)
        }
    }
    H()
    Chip(g,t("Am Auto anzeigen","Show on vehicle"),I.ViewInAr,mod=M.fillMaxWidth()){g.go(Page.CAR);g.view("tires");g.cinema=true}
}
@Composable fun LocationPage(g:Garage)=ScreenPad{
    val c=g.car
    val lat=c.latitude
    val lon=c.longitude
    val valid=lat!=null && lon!=null && c.locationAt>0 && !g.demo
    val a=accent(g)
    Column(M.fillMaxWidth().glass(g,a,RR).padding(20.dp),horizontalAlignment=Alignment.CenterHorizontally){
        Box(M.height(151.dp).fillMaxWidth(),contentAlignment=Alignment.Center){
            Canvas(M.fillMaxSize()){
                val radius=size.minDimension*.48f
                for(i in 1..4)drawCircle(a.copy((5-i)*.066f),radius*i/4,style=androidx.compose.ui.graphics.drawscope.Stroke(2f))
                drawCircle(Brush.radialGradient(listOf(a.copy(.28f),Color.Transparent)),radius)
                drawLine(a.copy(.15f),Offset(0f,center.y),Offset(size.width,center.y))
            }
            Sym(if(valid)I.LocationOn else I.LocationOff,size=44,color=a)
        }
        Ink(if(valid)t("Letzter Standort","Last location") else t("Standort privat","Private location"),22,weight=FontWeight.SemiBold)
        H(7)
        if(valid){
            val pos=String.format(Locale.ROOT,"%.6f,%.6f",lat,lon)
            SelectionContainer{Ink(pos,16,Dim)}
            H(5);Hint(dateText(c.locationAt))
            H(18)
            MainButton(g,t("In Karten öffnen","Open in Maps"),I.Map){
                val uri=Uri.parse("geo:$pos?q=$pos")
                runCatching{g.app.startActivity(Intent(Intent.ACTION_VIEW,uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))}
                    .onFailure{g.toast(t("Keine Karten-App gefunden","No map app found"))}
            }
        }else Hint(if(g.demo)t("In der Demo wird kein Standort abgerufen.","Demo mode does not request a location.")
            else t("Nur bei Freigabe über Tesla Fleet. Bluetooth übermittelt keinen Standort.","Available with Tesla Fleet permission. Bluetooth does not provide location."))
    }
    if(c.destination.isNotBlank()){
        Section(t("Ziel","Destination"))
        Item(I.Route,c.destination,g.distance(c.distance),if(c.arrival!=null)clock(c.arrival) else "",arrow=false)
    }
    if(!g.demo){
        H()
        if(g.hub.fleet&&g.hub.account?.location==true)Chip(g,t("Standort aktualisieren","Refresh location"),I.MyLocation,mod=M.fillMaxWidth(),enabled=!g.busy){g.hub.refreshLocation()}
        else Item(I.Link,Page.CONNECTIONS.label()){g.go(Page.CONNECTIONS)}
    }
}
