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
import android.provider.Settings
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import java.util.Locale

@Composable fun RadioSetup(g:Garage)=ScreenPad{
    val c=LocalContext.current
    val h=g.hub
    val radio=h.radio
    val selected=h.vin
    val driver=h.driver
    var manual by remember(selected){mutableStateOf("")}
    var pending by remember{mutableStateOf(false)}
    fun authorizePair(){
        val v=selected
        val role=driver
        g.auth(t("Kopplung erlauben","Authorise pairing")){
            if(g.foreground && g.page==Page.RADIO && v==h.vin && role==h.driver && Discovery.allowed(c)){
                g.set("bleControl",role)
                h.enableRadio(true,true)
            }
        }
    }
    val support=c.packageManager.hasSystemFeature("android.hardware.bluetooth_le") && RadioNative.loaded
    val launch=rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()){
        if(Discovery.allowed(c)){
            if(pending)authorizePair()
            else h.enableRadio(true)
        }else {g.link=Link.PERMISSION;Trace.event(EventCode.PERMISSION_DENIED)}
        pending=false
    }
    fun begin(pair:Boolean){
        if(!Discovery.allowed(c)){pending=pair;launch.launch(Discovery.permissions)}
        else if(pair)authorizePair()
        else h.enableRadio(true)
    }
    val notifications=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){granted->
        if(granted){g.set("bleBackground",true);if(radio.active)DriveService.start(c)}
        else Trace.event(EventCode.PERMISSION_DENIED)
    }
    val connected=radio.usable
    val searching=radio.active&&!connected
    val tone=if(connected)accent(g)else if(g.link in listOf(Link.LOST,Link.REJECTED,Link.PERMISSION))Fire else Dim
    Row(M.fillMaxWidth().glass(g,tone,RR).padding(18.dp),verticalAlignment=Alignment.CenterVertically){
        Box(M.size(52.dp).background(tone.copy(.12f),Pill),contentAlignment=Alignment.Center){
            if(searching&&!g.look.reduce)CircularProgressIndicator(M.size(50.dp),strokeWidth=1.5.dp,color=tone)
            Sym(if(connected)I.BluetoothConnected else I.BluetoothSearching,size=28,color=tone)
        }
        W(16)
        Column(M.weight(1f)){
            Ink(if(support)g.radioLabel()else t("Nicht verfügbar","Unavailable"),20,tone,FontWeight.Bold,lines=2)
            H(3)
            Hint(if(selected.isNotBlank())g.title+"  ·  "+selected.takeLast(4) else t("Kein Fahrzeug gewählt","No vehicle selected"))
        }
    }
    if(!support){H();Hint(t("Dieses Gerät bietet keine kompatible Bluetooth-LE-Verbindung.","No compatible Bluetooth LE connection on this device."));return@ScreenPad}
    if(selected.isBlank()){
        Section(t("Fahrzeug wählen","Choose vehicle"))
        if(h.vehicles.isNotEmpty()){
            Item(I.DirectionsCar,"Tesla Fleet"){g.sheet=Panel.VEHICLES};Line()
        }else Item(I.Link,t("Mit Tesla verbinden","Connect with Tesla")){g.go(Page.SETUP)}
        val own=g.read("localVin").orEmpty()
        if(VehicleCodec.keyCapable(own))Item(I.Key,t("Gespeichertes Fahrzeug","Saved vehicle"),"•••• "+own.takeLast(4)){h.choose(own,true)}
        H()
        Hint(t("Ohne Tesla-Login kannst du dein eigenes Auto über seine 17-stellige Fahrzeugnummer koppeln. Die Nummer bleibt auf diesem Gerät.",
            "You can pair your own car without a Tesla login using its 17-character VIN. The number stays on this device."))
        H(7)
        Field(manual,"VIN",limit=17){manual=it.trim().uppercase(Locale.ROOT)}
        if(manual.length==17&&!VehicleCodec.keyCapable(manual))Hint(t("Nummer oder Fahrzeugtyp wird nicht unterstützt.","VIN or vehicle type unsupported."),color=Fire)
        H()
        MainButton(g,t("Dieses Fahrzeug verwenden","Use this car"),I.ArrowForward,enabled=VehicleCodec.keyCapable(manual)){h.choose(manual,true)}
        return@ScreenPad
    }
    if(!VehicleCodec.keyCapable(selected)){
        H()
        Hint(t("Für dieses Modell steht der lokale Schlüssel nicht zur Verfügung.","A local key is not available for this model."))
        return@ScreenPad
    }
    if(radio.detail.isNotBlank()){H();Hint(radio.detail,color=tone)}
    if(radio.pairing){
        Section(if(g.link==Link.APPROVE)t("Im Auto bestätigen","Approve in the car") else t("Verbindung prüfen","Check connection"))
        Hint(t("Sicher parken. Folge der Meldung im Fahrzeug und lege deine Schlüsselkarte auf den Kartenleser. Lass diese Seite geöffnet. Der Schlüssel wird nach der Bestätigung automatisch geprüft.",
            "Park safely. Follow the in-car prompt and place your key card on the reader. Leave this page open. VoltLane checks the key automatically after approval."))
        H()
        Chip(g,t("Kopplung beenden","Stop pairing"),I.Close,mod=M.fillMaxWidth()){h.enableRadio(false)}
        return@ScreenPad
    }
    Section(t("Zugriff","Access"))
    Picker(g,listOf("read" to t("Nur lesen","Read only"),"driver" to t("Fahrerzugriff","Driver access")),if(driver)"driver" else "read"){
        if(!g.busy)h.setRole(it=="driver")
    }
    val detail=if(driver)t("Ein Fahrerschlüssel kann grundsätzlich entriegeln und Fahren freigeben. VoltLane führt beides nie automatisch aus.",
        "A driver key can unlock and authorise driving. VoltLane never does either automatically.")
        else t("Der Leseschlüssel ist für Fahrzeugdaten. Für die Bedienung nutzt VoltLane bei Freigabe den Fleet-Zugang.",
            "A reader key is for vehicle data. Fleet controls remain available with permission.")
    Hint(detail,M.padding(vertical=8.dp))
    val known=h.keys.present(DeviceKeys.local(selected,driver))
    if(known){
        BoxGroup{
            Toggle(g,t("In der Nähe verbinden","Connect nearby"),radio.enabled,I.Bluetooth,enabled=!g.busy){
                if(it)begin(false)else h.enableRadio(false)
            }
            if(driver){
                Line()
                Toggle(g,t("Bluetooth bevorzugen","Prefer Bluetooth"),g.bool("bleControl"),I.Tune,
                    t("Fleet ist die Ausweichverbindung, wenn die lokale Funktion vor dem Senden fehlt.","Fleet is used if a local control is unavailable before sending.")){
                    if(it)g.auth(t("Fahrerzugriff erlauben","Allow driver access")){g.set("bleControl",true)} else g.set("bleControl",false)
                }
            }
            Line()
            Toggle(g,t("Auch bei gesperrtem Display","While screen is locked"),g.bool("bleBackground"),I.Notifications,
                t("Mit sichtbarer Android-Benachrichtigung. Kann den Akku belasten.","With a visible Android notification. Can use additional battery.")){
                if(it && !Signals.allowed(c)&&android.os.Build.VERSION.SDK_INT>=33)notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
                else {
                    g.set("bleBackground",it)
                    if(it && radio.active)DriveService.start(c)else DriveService.stop(c)
                }
            }
        }
        H()
        if(!connected)Chip(g,t("Verbindung neu prüfen","Check connection again"),I.Refresh,mod=M.fillMaxWidth(),enabled=!g.busy){begin(false)}
    }
    if(!known || !connected){
        H()
        MainButton(g,if(known)t("Kopplung prüfen","Verify pairing")else t("Mit Schlüsselkarte koppeln","Pair with key card"),I.Key,enabled=!g.busy){
            g.ask(if(driver)t("Fahrerschlüssel koppeln?","Pair a driver key?")else t("Leseschlüssel koppeln?","Pair a reader key?"),
                detail+"\n\n"+t("Nur im geparkten Auto mit eigener Schlüsselkarte. Bestätige die neue Rolle am Fahrzeug.",
                    "Only in your parked car with your own key card. Confirm the new role on the vehicle."),t("Koppeln","Pair")){
                begin(true)
            }
        }
    }
    if(g.link in setOf(Link.PERMISSION,Link.UNSUPPORTED)){
        Item(I.Settings,t("Android-Einstellungen","Android settings")){
            runCatching{c.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+c.packageName)))}
        }
    }
    H()
    Hint(t("Das Bluetooth-Audio und der Tesla-Handyschlüssel sind eigene Verbindungen. Erst bestätigte Messwerte schalten VoltLane auf Bluetooth um.",
        "Bluetooth audio and Tesla Phone Key are separate connections. VoltLane switches to Bluetooth only after receiving verified measurements."))
    Item(I.BugReport,Page.DIAGNOSTICS.label()){g.go(Page.DIAGNOSTICS)}
    if(known)Item(I.KeyOff,t("Schlüssel auf dem Gerät entfernen","Remove key from this device"),color=Danger){
        g.ask(t("Lokalen Schlüssel entfernen?","Remove local key?"),t("Entferne diesen Schlüssel zusätzlich im Fahrzeug. Für einen neuen Schlüssel ist die Karte erneut nötig.",
            "Also remove this key in the car. A new key requires another card confirmation."),t("Entfernen","Remove"),true){
            g.auth(t("Schlüssel entfernen","Remove key")){h.forgetLocal()}
        }
    }
    if(g.route==Route.LOCAL)Item(I.SwapHoriz,t("Anderes Fahrzeug","Another vehicle")){
        g.ask(t("Fahrzeugauswahl zurücksetzen?","Reset vehicle selection?"),t("Vorhandene lokale Schlüssel bleiben erhalten.","Existing local keys will be retained.")){
            h.enableRadio(false);g.vault.remove("localVin");g.select(Route.PREVIEW);g.select(Route.LOCAL);g.go(Page.RADIO)
        }
    }
}
