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
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import java.time.*
import androidx.compose.foundation.text.selection.SelectionContainer

@Composable fun PageContent(g:Garage) {
    when(g.page){
        Page.PLANS->Planner(g)
        Page.MORE->More(g)
        Page.DISPLAY->Appearance(g)
        Page.DIAGNOSTICS->DiagnosticScreen(g)
        Page.CONNECTIONS->ConnectionPage(g)
        Page.SETUP->FleetSetup(g)
        Page.RADIO->RadioSetup(g)
        Page.MEDIA->MediaPage(g)
        Page.SECURITY->SafetyPage(g)
        Page.SOFTWARE->SoftwarePage(g)
        Page.LOCATION->LocationPage(g)
        Page.TRAVEL->Trips(g)
        Page.SYNC->PairSettings(g)
        Page.ABOUT,Page.CREDITS->AboutPage(g)
        else->Dashboard(g)
    }
}
@Composable fun More(g:Garage)=ScreenPad{
    val c=g.car
    val h=g.hub
    Row(M.fillMaxWidth().glass(g,accent(g),RR).tap{g.go(Page.CONNECTIONS)}.padding(18.dp),verticalAlignment=Alignment.CenterVertically){
        Box(M.size(50.dp).background(accent(g).copy(.17f),Pill),contentAlignment=Alignment.Center){
            Sym(if(g.demo)I.PlayArrow else if(h.radio.usable)I.BluetoothConnected else I.ElectricCar,size=26,color=accent(g))
        }
        W(13)
        Column(M.weight(1f)){
            Ink(g.title,19,weight=FontWeight.Bold)
            H(3)
            Hint(when{g.demo->t("Demo · Beispieldaten","Demo · Sample data")
                h.radio.usable->"Bluetooth  ·  "+g.radioLabel()
                h.fleet->"Tesla Fleet   ·   "+clock(c.timestamp)
                g.route==Route.REPORT->"Not a Tesla App"
                else->t("Fahrzeug verbinden","Connect a vehicle")})
        }
        Sym(I.ChevronRight,color=Dim)
    }
    H(18)
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
        listOf(Page.STUDIO,Page.TRAVEL,Page.DISPLAY).forEach{page->
            Column(M.weight(1f).clip(RR).background(Color.White.copy(.066f)).tap{g.go(page)}.padding(vertical=16.dp,horizontal=3.dp),
                horizontalAlignment=Alignment.CenterHorizontally){
                Sym(page.icon(),size=24,color=accent(g));H(8);Ink(page.label(),13,center=true,lines=2)
            }
        }
    }
    Section(t("Fahrzeug","Vehicle"))
    BoxGroup{
        listOf(Page.SECURITY,Page.MEDIA,Page.LOCATION,Page.SOFTWARE).forEachIndexed{i,p->
            if(i>0)Line()
            val summary=when(p){
                Page.SECURITY->lockText(c.locked)
                Page.MEDIA->c.song.take(30)
                Page.LOCATION->if(c.locationAt>0)clock(c.locationAt)else ""
                else->if(c.update.active)updateText(c.update)else c.version.substringBefore(' ')
            }
            Item(p.icon(),p.label(),summary,tint=if(p==Page.SOFTWARE&&c.update.active)accent(g)else Dim){g.go(p)}
        }
    }
    Section("VoltLane")
    BoxGroup{
        Item(I.Link,Page.CONNECTIONS.label()){g.go(Page.CONNECTIONS)};Line()
        Item(I.Bluetooth,Page.RADIO.label(),g.radioLabel()){g.go(Page.RADIO)};Line()
        Item(I.Notifications,t("Mitteilungen & Widgets","Notifications & widgets")){g.sheet=Panel.SETTINGS};Line()
        Item(I.Devices,Page.SYNC.label()){g.go(Page.SYNC)};Line()
        Item(I.BugReport,Page.DIAGNOSTICS.label(),t("Log exportieren","Export log"),tint=accent(g)){g.go(Page.DIAGNOSTICS)};Line()
        Item(I.Info,t("Über VoltLane","About VoltLane"),BuildConfig.VERSION_NAME){g.go(Page.ABOUT)}
    }
    H()
    Item(I.Language,t("Sprache","Language"),LANGUAGES[g.language].orEmpty()){g.sheet=Panel.LANGUAGE}
}
@Composable fun ExtraPanel(g:Garage) {
    when(g.sheet){
        Panel.CHOOSE_BODY->ModelSheet(g)
        Panel.SETTINGS->NotifySettings(g)
        Panel.VEHICLES->{
            Ink(t("Fahrzeug wählen","Choose vehicle"),23,weight=FontWeight.Bold)
            H()
            g.hub.vehicles.forEach{v->
                Item(if(g.hub.vin==v.vin)I.Check else I.DirectionsCar,v.name,detail=modelOf(VehicleCodec.vinBody(v.vin)).family+" · "+v.vin.takeLast(4)){
                    g.hub.choose(v.vin)
                }
                Line()
            }
            H()
            Chip(g,t("Neu laden","Refresh"),I.Refresh,mod=M.fillMaxWidth(),enabled=!g.busy){g.hub.reloadList()}
        }
        Panel.ACTIONS->{
            Ink(t("Schnellaktion","Quick control"),22,weight=FontWeight.Bold)
            H()
            val index=g.menu.toIntOrNull()?.coerceIn(0,3)?:0
            quicks.forEach{k->
                Item(if(g.look.quick[index]==k)I.Check else actionIcon(k),shortcutName(k),arrow=false){
                    val old=g.look.quick
                    val prev=old.indexOf(k)
                    val next=old.replacing(index,k)
                    g.style(g.look.copy(quick=if(prev>=0)next.replacing(prev,old[index])else next))
                    g.sheet=Panel.NONE
                }
            }
        }
        else->ConnectionActions(g)
    }
}
@Composable fun NotifySettings(g:Garage){
    val ctx=LocalContext.current
    var granted by remember{mutableStateOf(Signals.allowed(ctx))}
    val request=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){ok->
        granted=ok
        if(!ok)Trace.event(EventCode.NOTICE_BLOCKED)
        g.hub.publish()
    }
    LaunchedEffect(g.foreground){if(g.foreground)granted=Signals.allowed(ctx)}
    Ink(t("Mitteilungen & Widgets","Notifications & widgets"),22,weight=FontWeight.Bold,lines=2)
    H()
    Hint(t("Auf dem Sperrbildschirm können Ladestand, Temperatur und Wächterstatus sichtbar sein. Name, Standort, Kennzeichen und Türen bleiben privat.",
        "Battery, temperature and Sentry status may be visible on your lock screen. Name, location, plate and doors stay private."))
    fun enable(){
        if(!granted && android.os.Build.VERSION.SDK_INT>=33)request.launch(android.Manifest.permission.POST_NOTIFICATIONS)
    }
    if(!granted){
        H()
        Chip(g,t("Android-Mitteilungen","Android notifications"),I.OpenInNew,mod=M.fillMaxWidth()){
            runCatching{ctx.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,ctx.packageName))}
        }
    }
    Section(t("Aktiver Status","Ongoing status"))
    listOf(Triple("noticeCharge",Page.ENERGY.label(),I.Bolt),Triple("noticeClimate",Page.CLIMATE.label(),I.Air),
        Triple("noticeSentry",t("Wächtermodus","Sentry Mode"),I.Shield),Triple("updates",t("Fahrzeugupdates","Vehicle updates"),I.SystemUpdateAlt)).forEach{(key,title,icon)->
        Toggle(g,title,g.bool(key),icon){g.set(key,it);if(it)enable();g.hub.publish()}
    }
    Toggle(g,t("Auch im Hintergrund","Also in background"),g.bool("noticeCache"),I.Update,
        t("Bei aktivem Status frühestens alle 15 Minuten den Tesla-Speicher prüfen. Android bestimmt den Zeitpunkt. Abrufe können kostenpflichtig sein.",
          "During an activity check Tesla’s cache at most every 15 minutes. Android sets the timing. Charges may apply.")){
        g.set("noticeCache",it);if(it)enable();g.hub.publish()
    }
    Section("Widget")
    Hint(t("Auf dem Startbildschirm eine freie Stelle gedrückt halten, „Widgets“ wählen und VoltLane hinzufügen. Größe am Rahmen ändern. Öffne danach einmal die Autoansicht für dein 3D-Bild.",
        "Long press the home screen, choose Widgets and add VoltLane. Drag the edges to resize. Reopen the car view once to render your 3D portrait."))
    H()
    MainButton(g,t("Widget hinzufügen","Add widget"),I.Widgets){
        val m=android.appwidget.AppWidgetManager.getInstance(ctx)
        if(!m.isRequestPinAppWidgetSupported || !m.requestPinAppWidget(android.content.ComponentName(ctx,VoltWidget::class.java),null,null))
            g.toast(t("Bitte über den Startbildschirm hinzufügen.","Please add it from the home screen."))
        g.sheet=Panel.NONE
    }
}
@Composable fun Appearance(g:Garage)=ScreenPad{
    val l=g.look
    Row(horizontalArrangement=Arrangement.spacedBy(10.dp),modifier=M.fillMaxWidth()){
        l.quick.forEachIndexed{i,k->
            Column(M.weight(1f).glass(g,accent(g),RoundedCornerShape(18.dp)).tap{g.menu=i.toString();g.sheet=Panel.ACTIONS}
                .padding(vertical=16.dp,horizontal=2.dp),horizontalAlignment=Alignment.CenterHorizontally){
                Sym(actionIcon(k),size=24,color=accent(g));H(8);Ink(shortcutName(k),12,lines=2,center=true)
            }
        }
    }
    H(9)
    Hint(t("Tippe auf eine Aktion, um sie auszutauschen.","Tap a shortcut to replace it."))
    Section(t("Glas","Glass"),"${l.glass} %")
    BoxGroup{
        Meter(g,l.glass.toFloat(),0f..100f,1f){g.style(l.copy(glass=it.roundToInt()))}
        Line()
        Item(I.AutoAwesome,t("Akzentfarbe","Accent color"),"#"+l.accent,tint=accent(g),arrow=false)
        Swatches(g,l.accent,studioAccents){g.style(l.copy(accent=it))}
        H(7)
    }
    Section(t("Startseite","Home"))
    val names=listOf(Page.ENERGY.label(),Page.PLANS.label(),Page.CLIMATE.label(),Page.TRAVEL.label(),Page.SOFTWARE.label(),Page.CONNECTIONS.label())
    val all=l.order+(sections-l.order.toSet())
    BoxGroup{
        all.forEachIndexed{i,k->
            val on=k in l.order
            val n=l.order.indexOf(k)
            Row(M.fillMaxWidth().heightIn(min=52.dp),verticalAlignment=Alignment.CenterVertically){
                Ink(names[sections.indexOf(k)],15,if(on)Chalk else Muted,mod=M.weight(1f))
                if(on){
                    IconButton(enabled=n>0,onClick={g.style(l.copy(order=l.order.toMutableList().apply{removeAt(n);add(n-1,k)}))}){
                        Sym(I.KeyboardArrowUp,t("Nach oben","Move up"),color=if(n==0)Muted else Chalk)
                    }
                    IconButton(enabled=n<l.order.lastIndex,onClick={g.style(l.copy(order=l.order.toMutableList().apply{removeAt(n);add(n+1,k)}))}){
                        Sym(I.KeyboardArrowDown,t("Nach unten","Move down"),color=if(n==l.order.lastIndex)Muted else Chalk)
                    }
                }
                Checkbox(on,{g.style(l.copy(order=if(on)l.order-k else l.order+k))},enabled=!on||l.order.size>1)
            }
            if(i<all.lastIndex)Line()
        }
    }
    Section(t("Startperspektive","Default camera"))
    Picker(g,defaultShots.map{it to cameraName(it)},l.preferred){g.style(l.copy(preferred=it))}
    Section(t("Anzeige","Display"))
    BoxGroup{
        Toggle(g,t("Nachts abdunkeln","Darken at night"),l.night,I.Bedtime){g.style(l.copy(night=it))}
        Toggle(g,t("Haptisches Feedback","Haptic feedback"),l.feedback,I.Vibration){g.style(l.copy(feedback=it))}
        Toggle(g,t("Batterie zuerst","Battery first"),l.batteryFirst,I.BatteryFull){g.style(l.copy(batteryFirst=it))}
        Toggle(g,t("Animationen reduzieren","Reduce motion"),l.reduce,I.MotionPhotosOff){g.style(l.copy(reduce=it))}
        Toggle(g,t("Kamera zurücksetzen","Reset camera"),l.motionHome,I.CenterFocusStrong){g.style(l.copy(motionHome=it))}
        Toggle(g,t("Rechtslenker","Right-hand drive"),l.right,I.SwapHoriz){g.style(l.copy(right=it))}
        Toggle(g,t("Kennzeichen ausblenden","Hide license plate"),l.hiddenPlate,I.VisibilityOff){g.style(l.copy(hiddenPlate=it))}
        Item(I.Language,t("Sprache","Language"),LANGUAGES[g.language].orEmpty()){g.sheet=Panel.LANGUAGE}
    }
    H()
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Picker(g,listOf("km" to "km","mi" to "mi"),if(l.miles)"mi" else "km",M.weight(1f)){g.style(l.copy(miles=it=="mi"))}
        Picker(g,listOf("c" to "°C","f" to "°F"),if(l.fahrenheit)"f"else "c",M.weight(1f)){g.style(l.copy(fahrenheit=it=="f"))}
    }
    H()
    Chip(g,t("Standard wiederherstellen","Restore defaults"),I.Undo,mod=M.fillMaxWidth()){
        g.ask(t("Darstellung zurücksetzen?","Reset appearance?"),t("Dein Fahrzeugdesign bleibt erhalten.","Your vehicle design will be preserved.")){
            g.style(l.copy(order=sections,quick=quicks.take(4),glass=64,accent="78E7CD",miles=false,fahrenheit=false,right=false,reduce=false,motionHome=true,batteryFirst=true,hiddenPlate=false))
        }
    }
}
@Composable fun AboutPage(g:Garage)=ScreenPad{
    if(g.page==Page.CREDITS){
        val ctx=LocalContext.current
        var doc by remember{mutableStateOf("Quellen.md")}
        listOf("Quellen.md","Lizenzen.txt","SDK-Lizenzen.txt","Android.txt").forEach{k->
            Item(if(doc==k)I.Check else I.Description,k){doc=k}
        }
        H()
        val contents=remember(doc){runCatching{ctx.assets.open("credits/$doc").bufferedReader().use{it.readText()}}.getOrDefault("–")}
        SelectionContainer{Text(contents,color=Dim,fontSize=13.sp,lineHeight=19.sp)}
    }else{
        Box(M.fillMaxWidth().height(166.dp).glass(g,accent(g),RR),contentAlignment=Alignment.Center){
            Column(horizontalAlignment=Alignment.CenterHorizontally){
                Icon(androidx.compose.ui.res.painterResource(R.drawable.lane),null,M.size(48.dp),tint=accent(g))
                Ink("VoltLane",29,weight=FontWeight.Bold);Ink(BuildConfig.VERSION_NAME,14,Dim)
            }
        }
        H()
        Hint(t("Unabhängige Testversion für Android. VoltLane gehört nicht zu Tesla. Prüfe Fahrzeugzustand und wichtige Aktionen direkt am Fahrzeug.",
            "Independent Android test build. VoltLane is unaffiliated with Tesla. Verify vehicle state and important actions directly at the car."))
        Section(t("Hilfe","Help"))
        BoxGroup{
            Item(I.BugReport,Page.DIAGNOSTICS.label()){g.go(Page.DIAGNOSTICS)};Line()
            Item(I.OpenInNew,"GitHub","VoltLane"){g.pendingUri=Uri.parse("https://github.com/OopsItsLucy/VoltLane")};Line()
            Item(I.Description,Page.CREDITS.label()){g.go(Page.CREDITS)}
        }
        Section(t("Datenschutz","Privacy"))
        Hint(t("Deine Tesla-Verbindung läuft direkt zum Fahrzeug oder zu Tesla. Der Fahrbericht ist eine freiwillige Verbindung zu Not a Tesla App. Diagnoseereignisse bleiben auf dem Gerät, bis du sie selbst teilst.",
            "Tesla connections go directly to the car or Tesla. The driving report is an optional connection to Not a Tesla App. Diagnostic events remain on this device until you share them."))
    }
}
