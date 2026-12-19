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
import android.content.ClipData
import android.content.ClipboardManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.text.selection.SelectionContainer
import java.util.Locale
import java.security.MessageDigest

@Composable fun ConnectionStrip(g:Garage) {
    val h=g.hub
    val c=g.car
    val live=h.radio.usable || c.source==Source.CLOUD && c.readyToAct(g.now)
    val noCar=h.vin.isEmpty()
    val color=if(live)accent(g)else Dim
    if(!noCar) {
        Row(M.fillMaxWidth().clip(RR).tap{g.sheet=Panel.OFFLINE}.padding(vertical=11.dp),verticalAlignment=Alignment.CenterVertically){
            Sym(if(h.radio.usable)I.BluetoothConnected else if(c.status=="asleep")I.Bedtime else if(live)I.Sync else I.History,size=18,color=color)
            W(7)
            val state=when{h.radio.usable->"Bluetooth";live->"Tesla";c.status=="asleep"->t("Schläft","Asleep")
                c.status=="offline"->"Offline";c.source==Source.EMPTY->g.radioLabel();else->t("Speicher","Cache")}
            Ink(state+if(c.timestamp>0)"  ·  "+clock(c.timestamp,h.radio.usable) else "",14,color)
            Sym(I.ExpandMore,size=17,color=color)
            Spacer(M.weight(1f))
            if(h.radio.usable)Ink(if(h.radio.canSend)t("Steuern","Control")else t("Lesen","Read"),12,accent(g))
            else if(g.activeWindow>g.now)Ink("30 s",12,Dim)
            else if(c.status in setOf("offline","asleep") && h.commands)Chip(g,t("Weckversuch","Wake"),I.PowerSettingsNew,compact=true,enabled=!g.busy){g.act("wake")}
            else Chip(g,t("Aktualisieren","Refresh"),I.Refresh,compact=true,enabled=!g.busy){h.refresh(true,false)}
        }
        if(g.info.isNotBlank()){Hint(g.info,M.padding(bottom=9.dp),Fire)}
    }
}
@Composable fun ConnectionActions(g:Garage){
    val h=g.hub
    Ink(Page.CONNECTIONS.label(),22,weight=FontWeight.Bold)
    H()
    if(h.vin.isNotEmpty()){
        Hint(g.title+"  ·  "+dateText(g.car.timestamp))
        if(h.fleet){
            Item(I.CloudDownload,t("Tesla-Speicher","Tesla cache"),detail=t("Letzter Stand ohne Wecken","Last saved status without waking"),enabled=!g.busy){
                g.sheet=Panel.NONE;h.refresh(false,false)
            }
        }
        Item(I.Sync,t("Live aktualisieren","Refresh live"),detail=if(h.radio.usable)"Bluetooth" else t("Wecken erst nach Bestätigung","Wake only after confirmation"),enabled=!g.busy){
            g.sheet=Panel.NONE;h.refresh(true,false)
        }
        if(h.commands&&!h.radio.usable&&g.car.status!="online"){
            Item(I.PowerSettingsNew,t("Einmal aufwecken","Wake once"),enabled=!g.busy){g.sheet=Panel.NONE;g.act("wake")}
        }
        if(g.activeWindow>g.now)Item(I.Pause,t("Live pausieren","Pause live")){g.activeWindow=0;g.sheet=Panel.NONE}
        Line()
    }
    Item(I.Bluetooth,"Bluetooth",g.radioLabel()){g.go(Page.RADIO)}
    Item(I.Tune,t("Verbindungen verwalten","Manage connections")){g.go(Page.CONNECTIONS)}
    if(!g.demo)Item(I.PlayCircleOutline,t("Zur Demo","Switch to demo")){g.select(Route.DEMO)}
}
@Composable fun ConnectionPage(g:Garage)=ScreenPad{
    val h=g.hub
    val account=h.account
    if(g.demo){
        BoxGroup{
            Item(I.PlayCircleOutline,t("Demo aktiv","Demo active"),detail=t("Alle Aktionen bleiben im Beispielauto.","All controls act on the simulated car."),color=accent(g),arrow=false)
        }
        H()
    }
    BoxGroup{
        if(account!=null){
            Item(I.ElectricCar,"Tesla Fleet",if(account.us)"NA" else "EU",detail=if(h.fleet)g.title else t("Gespeicherte Anmeldung","Saved sign-in")){g.sheet=Panel.VEHICLES}
            Line()
        }
        Item(I.Link,if(account==null)t("Mit Tesla verbinden","Connect with Tesla")else t("Tesla-Zugang verwalten","Manage Tesla access"),
            detail=t("Über Internet · Eigene Fleet-App","Online · Own Fleet application")){g.go(Page.SETUP)}
        Line()
        Item(I.Bluetooth,"Bluetooth",g.radioLabel(),t("Direkt am Auto · Ohne Internet","Near the car · Offline")){g.go(Page.RADIO)}
        Line()
        Item(I.PlayCircleOutline,t("Demo starten","Start demo"),enabled=!g.demo&&!g.busy){g.select(Route.DEMO)}
    }
    Section(t("Fahrbericht","Driving report"))
    ReportSettings(g)
    Section(t("Aktualisierung","Refresh"))
    BoxGroup {
        Toggle(g,t("Tesla-Speicher","Tesla cache"),g.bool("cacheAuto",true),I.CloudDownload,
            t("Im Vordergrund alle fünf Minuten. Weckt das Fahrzeug nicht.","Every five minutes in foreground. Does not wake the vehicle.")){g.set("cacheAuto",it)}
        Line()
        Toggle(g,t("Kurz live bleiben","Keep live briefly"),g.bool("liveAuto",true),I.Sync,
            t("Nach einer Aktion eine Minute lang alle 30 Sekunden, solange das Auto online ist. Scrollen verlängert diese Zeit nicht.",
              "Every 30 seconds for a minute after an action while the car is online. Scrolling does not extend this time.")){
            g.set("liveAuto",it);if(!it)g.activeWindow=0
        }
        Line()
        Item(I.Notifications,t("Mitteilungen & Widgets","Notifications & widgets")){g.sheet=Panel.SETTINGS}
    }
    H()
    Hint(t("Tesla kann Abrufe berechnen. Live-Abfragen können das Einschlafen verzögern. Bei bestätigter Bluetooth-Verbindung liest VoltLane bevorzugt lokal.",
        "Tesla may bill for requests. Live reads can delay sleep. VoltLane prefers local data when Bluetooth is verified."))
    H()
    if(g.info.isNotBlank())Hint(g.info,color=Fire)
    Item(I.BugReport,Page.DIAGNOSTICS.label()){g.go(Page.DIAGNOSTICS)}
}
@Composable fun FleetSetup(g:Garage)=ScreenPad{
    val h=g.hub
    val a=h.account
    val ctx=LocalContext.current
    var client by remember{mutableStateOf(a?.client.orEmpty())}
    var secret by remember{mutableStateOf("")}
    var domain by remember{mutableStateOf(a?.domain.orEmpty())}
    var usa by remember{mutableStateOf(a?.us==true)}
    var commands by remember{mutableStateOf(a?.commands==true)}
    var location by remember{mutableStateOf(a?.location==true)}
    var consent by remember{mutableStateOf(false)}
    var expanded by remember{mutableStateOf(a==null)}
    fun identity()=SignIn(client.trim(),secret.trim(),domain.trim().lowercase(Locale.ROOT),usa,commands,location)
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/x-pem-file")){uri->
        if(uri!=null)runCatching{checkNotNull(ctx.contentResolver.openOutputStream(uri,"wt")).use{it.write(h.keys.pem().toByteArray())}}
            .onSuccess{g.toast(t("Öffentlicher Schlüssel gespeichert","Public key saved"))}.onFailure{g.toast(t("Speichern fehlgeschlagen","Could not save"))}
    }
    if(a!=null){
        BoxGroup{
            Item(I.DirectionsCar,t("Fahrzeug wählen","Choose vehicle"),if(h.fleet)g.title else "",tint=accent(g)){g.sheet=Panel.VEHICLES}
            Line()
            Item(I.VerifiedUser,if(a.commands)t("Steuerung freigegeben","Control authorised") else t("Nur Daten","Data only"),if(a.us)"NA" else "EU",
                detail=t("Standort","Location")+" · "+yesNo(a.location),arrow=false)
            if(h.fleet&&a.commands&&Fleet.validDomain(a.domain)&&h.keyExists){
                Line()
                Item(I.Key,t("Schlüssel bei Tesla bestätigen","Confirm key with Tesla"),detail=a.domain){
                    val v=h.vin
                    g.ask(t("Tesla-App öffnen?","Open Tesla app?"),a.domain+"  ·  "+v.takeLast(4)){
                        if(v==h.vin)g.pendingUri=Uri.parse("https://tesla.com/_ak/"+a.domain+"?vin="+v)
                    }
                }
            }
        }
        H()
        Item(I.Settings,t("Einrichtung","Setup"),tail={Sym(if(expanded)I.ExpandLess else I.ExpandMore)}){expanded=!expanded}
    }
    if(expanded){
        Section(t("1   Fleet-App","1   Fleet app"))
        Hint(t("Für diesen privaten Test brauchst du eine eigene Tesla-Entwickler-App. Füge dort diese Rücksprungadresse hinzu. Bestehende Einträge beibehalten.",
            "This personal test needs your own Tesla developer app. Add this redirect URI there and keep existing entries."))
        H()
        BoxGroup{
            Item(I.ContentCopy,t("Adresse kopieren","Copy address"),detail=Fleet.CALLBACK,arrow=false){
                ctx.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText("Redirect URI",Fleet.CALLBACK))
                g.toast(t("Kopiert","Copied"))
            }
            Line()
            Item(I.OpenInNew,"Tesla Developer"){g.pendingUri=Uri.parse("https://developer.tesla.com/")}
        }
        H()
        Picker(g,listOf("EU" to t("Europa","Europe"),"NA" to t("Nordamerika","North America")),if(usa)"NA"else "EU"){usa=it=="NA"}
        Field(client,"Client ID",limit=256){client=it}
        Field(secret,"Client Secret",hidden=true,limit=512){secret=it}
        Hint(t("Verwende nur die Daten deiner eigenen Fleet-App. Dein Tesla-Passwort gehört ausschließlich auf die Anmeldeseite von Tesla. Das Secret wird nicht gespeichert.",
            "Use your own Fleet app credentials. Only enter your Tesla password on Tesla’s sign-in page. The client secret is never saved."),M.padding(vertical=8.dp))
        Section(t("2   Rechte","2   Permissions"))
        BoxGroup{
            Toggle(g,t("Fahrzeugstandort","Vehicle location"),location,I.Place,t("Für Karten und Zeitpläne","For maps and schedules")){location=it}
            Line()
            Toggle(g,t("Fahrzeug steuern","Control vehicle"),commands,I.Key,t("Zusätzliche Berechtigung und virtueller Schlüssel","Extra permission and virtual key")){commands=it}
        }
        if(commands){
            H(14)
            Field(domain,t("Eigene Domain ohne https://","Own domain without https://"),limit=253){domain=it}
            val path="/.well-known/appspecific/"+Fleet.FILE
            H()
            if(!h.keyExists)MainButton(g,t("Flottenschlüssel erstellen","Create Fleet key"),I.Key,enabled=!g.busy){g.auth(t("Schlüssel erstellen","Create key")){h.createKey()}}
            else {
                BoxGroup{
                    Item(I.FileDownload,t("Öffentlichen Schlüssel speichern","Save public key"),detail=Fleet.FILE){runCatching{export.launch(Fleet.FILE)}.onFailure{g.toast(t("Keine Dateien-App gefunden","No file manager found"))}}
                    Line()
                    SelectionContainer{Hint(path,M.padding(vertical=11.dp))}
                }
                H(9)
                Hint(t("Veröffentliche nur die PEM-Datei unter diesem Pfad deiner eigenen HTTPS-Domain. Eine bestehende Schlüsseldatei nicht überschreiben. Dann diese Domain bei Tesla registrieren.",
                    "Host only the public PEM at this path on your own HTTPS domain. Do not overwrite another key. Then register the domain with Tesla."))
            }
        }
        Section(t("3   Anmeldung","3   Sign-in"))
        Toggle(g,t("Kostenhinweis gelesen","I understand possible charges"),consent,I.Info,
            t("Tesla kann Abrufe und Aktionen über dein Entwicklerkonto abrechnen.","Tesla may bill requests and controls to your developer account.")){consent=it}
        val valid=client.isNotBlank()&&secret.isNotBlank()&&consent&&!g.busy&&h.signIn==null&&(!commands||(h.keyExists&&Fleet.validDomain(domain.trim().lowercase(Locale.ROOT))))
        if(commands&&h.keyExists){
            Chip(g,t("Domain prüfen und registrieren","Verify and register domain"),I.Language,mod=M.fillMaxWidth(),enabled=valid){
                val data=identity()
                g.ask(t("Bei Tesla registrieren?","Register with Tesla?"),data.domain+" · "+if(data.us)"NA" else "EU"){
                    g.auth(t("Domain bestätigen","Confirm domain")){h.register(data)}
                }
            }
            H()
        }
        if(h.signIn==null)MainButton(g,t("Weiter zu Tesla","Continue to Tesla"),I.OpenInNew,enabled=valid){
            val data=identity()
            g.auth(t("Tesla-Anmeldung","Tesla sign-in")){secret="";h.login(data)}
        }else{
            Hint(t("Anmeldung im Browser abschließen. Kehre danach über „VoltLane“ zurück.","Complete sign-in in your browser and return via VoltLane."))
            Chip(g,t("Anmeldung abbrechen","Cancel sign-in"),I.Close,mod=M.fillMaxWidth()){h.abort()}
        }
        if(g.info.isNotBlank()){H();Hint(g.info,color=Fire)}
    }
    if(a!=null){
        Section(t("Zugang","Access"))
        Item(I.Logout,t("Tesla abmelden","Sign out of Tesla"),color=Danger){
            g.ask(t("Tesla abmelden?","Sign out of Tesla?"),t("Entfernt die Anmeldung auf diesem Gerät. Schlüssel im Fahrzeug separat verwalten.","Removes sign-in on this device. Manage vehicle keys separately."),t("Abmelden","Sign out"),true){h.signOut()}
        }
    }
}
