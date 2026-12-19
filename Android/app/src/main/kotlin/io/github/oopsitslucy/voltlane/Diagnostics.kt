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
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.ui.text.font.FontFamily
import android.content.Intent
import android.net.Uri
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

@Composable fun DiagnosticScreen(g:Garage) {
    val context=LocalContext.current
    ScreenPad {
        BoxGroup {
            Toggle(g,t("Fehlerprotokoll","Diagnostics log"),Trace.enabled,I.BugReport,
                t("Nur auf diesem Gerät. Bis zu 160 Ereignisse aus 48 Stunden.","On this device only. Up to 160 events from the last 48 hours.")){
                Trace.enable(context,it);g.refreshDiag()
            }
            Line()
            Toggle(g,t("Gerätemodell angeben","Include phone model"),g.showModel,I.Smartphone){
                g.showModel=it;g.refreshDiag()
            }
        }
        H(15)
        Hint(t("Wenn etwas hakt, wiederhole den Schritt im Stand. Öffne dann die Vorschau und prüfe, was du teilen möchtest.",
                "If something goes wrong, repeat the step while parked. Then preview the report and check what you want to share."))
        H(20)
        MainButton(g,t("Protokoll ansehen","Preview log"),I.Article){g.refreshDiag();g.sheet=Panel.DIAG_PREVIEW}
        H(8)
        Item(I.DeleteOutline,t("Protokoll löschen","Clear log"),color=Danger,arrow=false){
            g.ask(t("Protokoll löschen?","Clear log?"),t("Alle lokalen Einträge werden entfernt.","All local entries will be removed."),t("Löschen","Delete"),true){
                Trace.clear();java.io.File(context.cacheDir,"outgoing").listFiles()?.filter{it.name.startsWith("VoltLane-Log") }?.forEach{it.delete()};g.refreshDiag()
            }
        }
        Section(t("Datenschutz","Privacy"))
        Hint(t("Enthalten sind die App- und Android-Version, WebView, Bildschirmgröße, zeitliche Abstände und Ereigniscodes. Keine Fahrgestellnummer, Kontodaten, Messwerte, Standorte oder Schlüssel. Es gibt keinen automatischen Upload.",
            "Includes app and Android versions, WebView, screen size, time intervals and event codes. No VIN, credentials, readings, locations or keys. No automatic uploads."))
        Section(t("Tester-Feedback","Tester feedback"))
        Hint(t("Schreibe beim Teilen kurz dazu, was du gemacht und was du erwartet hast. Prüfe bei öffentlichen Fehlerberichten auch deine Screenshots.",
                "When sharing, add what you did and what you expected. Check screenshots for private details before filing a public issue."))
        H(7)
        Item(I.OpenInNew,"GitHub Issues",t("Öffentlich","Public")){g.pendingUri=Uri.parse("https://github.com/OopsItsLucy/VoltLane/issues/new")}
        Section("VoltLane")
        Item(null,"Build",BuildConfig.VERSION_NAME)
        Item(null,"Android","${android.os.Build.VERSION.RELEASE} · API ${android.os.Build.VERSION.SDK_INT}")
    }
}
@Composable fun LogPreview(g:Garage){
    val ctx=LocalContext.current
    val txt=g.diagText
    val file="VoltLane-Log-${BuildConfig.VERSION_CODE}.txt"
    val result=rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("text/plain")){u->
        if(u!=null)g.scope.launch{
            val ok=withContext(Dispatchers.IO){
                runCatching{checkNotNull(ctx.contentResolver.openOutputStream(u,"wt")).bufferedWriter().use{it.write(txt)}}.isSuccess
            }
            if(!ok)Trace.event(EventCode.FAILED_SHARE)
            g.sheet=Panel.NONE
            g.toast(if(ok)t("Gespeichert","Saved") else t("Speichern fehlgeschlagen","Could not save"))
        }
    }
    Ink(t("Diagnose teilen","Share diagnostics"),23,weight=FontWeight.Bold)
    H(8)
    Hint(t("Die Textdatei enthält genau diesen Inhalt. Du wählst das Ziel.","The text file contains exactly this preview. You choose where it goes."))
    H(12)
    SelectionContainer{
        Text(txt,M.fillMaxWidth().heightIn(min=135.dp,max=350.dp).clip(RoundedCornerShape(16.dp)).background(Night)
            .verticalScroll(rememberScrollState()).padding(14.dp),fontSize=12.sp,lineHeight=18.sp,fontFamily=FontFamily.Monospace,color=Chalk)
    }
    H(18)
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
        Chip(g,t("Speichern","Save"),I.Save,mod=M.weight(1f)){runCatching{result.launch(file)}.onFailure{g.sheet=Panel.NONE;g.toast(t("Keine Dateien-App gefunden","No file manager found"))}}
        Chip(g,t("Teilen","Share"),I.Share,on=true,mod=M.weight(1f)){
            runCatching{shareText(ctx,file,txt)}.onFailure{Trace.event(EventCode.FAILED_SHARE);g.sheet=Panel.NONE;g.toast(t("Teilen fehlgeschlagen","Could not share"))}
        }
    }
}
