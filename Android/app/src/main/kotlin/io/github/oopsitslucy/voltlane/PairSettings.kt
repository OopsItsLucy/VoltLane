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

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import java.security.SecureRandom
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
@Composable fun PairSettings(g:Garage)=ScreenPad{
    val c=LocalContext.current
    val p=g.hub.pair
    val label=p.id
    var pending by remember{mutableStateOf("")}
    val export=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/octet-stream")){uri->
        if(uri!=null && p.id==pending && label==pending){
            val buf=ByteArray(32).also{SecureRandom().nextBytes(it)}
            runCatching{
                try{
                    checkNotNull(c.contentResolver.openOutputStream(uri,"wt")).use{it.write(buf)}
                    p.install(buf,true)
                }finally{buf.fill(0)}
            }.onFailure{g.toast(t("Speichern fehlgeschlagen","Could not save"))}
        }
        pending=""
    }
    val load=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null && p.id==pending && label==pending)g.scope.launch{
            val secret=ByteArray(32)
            try{
                withContext(Dispatchers.IO){
                    java.io.DataInputStream(checkNotNull(c.contentResolver.openInputStream(uri))).use{
                        it.readFully(secret);require(it.read()<0)
                    }
                }
                check(p.id==label)
                p.install(secret,false)
                g.toast(t("Kopplung gespeichert","Pairing saved"))
            }catch(_:Exception){g.toast(t("Kopplungsdatei ungültig","Invalid pairing file"))}
            finally{secret.fill(0)}
        }
        pending=""
    }
    val title=when{p.connected->t("Verbunden","Connected");p.joining->t("Suche im WLAN","Looking on Wi-Fi")
        p.trusted()->t("Pausiert","Paused");else->t("Geräte koppeln","Pair devices")}
    BoxGroup{
        Item(I.Devices,title,if(g.demo)"Demo"else "",detail=if(p.trusted()&&p.lastSeen>0)t("Letzter Abgleich","Last sync")+"  ·  "+dateText(p.lastSeen)
            else t("Im selben WLAN mit beiden Apps im Vordergrund","On the same Wi-Fi with both apps open"),arrow=false)
    }
    H()
    Hint(t("Überträgt Darstellung, Sprache, Schnellaktionen, Designplätze, Anzeigename und das fertige Kennzeichenbild verschlüsselt. Anmeldungen, Schlüssel, Messwerte, Standorte und Pläne bleiben getrennt.",
        "Shares appearance, language, shortcuts, design slots, display name and the finished plate securely. Sign-ins, keys, readings, locations and schedules remain separate."))
    if(p.trusted()){
        Section(t("Abgleich","Sync"))
        Toggle(g,t("Automatisch abgleichen","Sync automatically"),p.on,I.Sync,if(p.host)t("Dieses Gerät wartet auf die Verbindung.","This device hosts the connection.") else t("Dieses Gerät sucht nach dem Partner.","This device looks for its peer.")){
            g.set(p.id,it)
            if(it)p.resume()else p.stop()
        }
        H(8)
        Item(I.LinkOff,t("Kopplung löschen","Forget pairing"),color=Danger){
            g.ask(t("Verbindung entfernen?","Remove pairing?"),t("Lokale Einstellungen bleiben erhalten.","Local settings are kept."),t("Entfernen","Remove"),true){p.remove()}
        }
    }else if(p.profile.isNotBlank()){
        Section(t("WLAN-Kopplung","Wi-Fi pairing"))
        Hint(t("Nutze auf beiden Android-Geräten dasselbe Fahrzeug oder die Demo. Erstelle auf einem Gerät eine private Datei und übertrage sie sicher auf das zweite. Dort importieren und danach die Datei löschen. Bei Gleichstand hat das importierende Gerät Vorrang.",
            "Select the same vehicle or demo on both Android devices. Create a private file on one phone and transfer it securely to the second. Import there, then delete the file. The importing device wins ties."))
        H(12)
        MainButton(g,t("Kopplungsdatei erstellen","Create pairing file"),I.Key){
            g.ask(t("Private Datei erstellen?","Create private file?"),t("Die Datei ermöglicht den Zugriff auf deine Darstellung. Nur lokal speichern und niemals als Diagnose teilen.",
                "This file grants access to appearance settings. Store locally and never share it as diagnostics.")){
                g.auth(t("Kopplung erlauben","Authorise pairing")){
                    pending=p.id
                    runCatching{export.launch("VoltLane-Preferences-v1.pair")}.onFailure{g.toast(t("Keine Dateien-App gefunden","No file manager found"))}
                }
            }
        }
        H()
        Chip(g,t("Kopplungsdatei öffnen","Open pairing file"),I.FileOpen,mod=M.fillMaxWidth()){
            g.auth(t("Kopplung erlauben","Authorise pairing")){
                pending=p.id
                runCatching{load.launch(arrayOf("*/*"))}.onFailure{g.toast(t("Keine Dateien-App gefunden","No file manager found"))}
            }
        }
    }else Item(I.Link,t("Fahrzeug verbinden","Connect a vehicle")){g.go(Page.CONNECTIONS)}
    Section("iPhone & Mac")
    Hint(t("Für den automatischen Abgleich mit einem Mac ist eine dafür eingerichtete persönliche Version nötig. Mit den öffentlichen Apple-Versionen kannst du Design-Dateien austauschen.",
        "Automatic sync with a Mac requires a specially provisioned personal build. Public Apple builds support design file exchange."))
    H();DesignExchange(g)
}
