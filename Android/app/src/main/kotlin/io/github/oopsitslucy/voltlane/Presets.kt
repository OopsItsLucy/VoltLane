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
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

fun Garage.shelfKey()="looks."+styleSlot
fun Garage.shelf()=json(read(shelfKey()))
val slots=listOf("first","second","third")
fun Garage.saveShelf(obj:JSONObject){
    vault.put(shelfKey(),obj.toString());settingsRev++
    hub.appearanceChanged()
}
@Composable fun Presets(g:Garage) {
    Section(t("Meine Designs","My designs"))
    val items=remember(g.settingsRev,g.hub.vin){g.shelf()}
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(10.dp)){
        slots.forEachIndexed{i,k->
            val old=items.optJSONObject(k)
            val preset=old?.let{runCatching{DesignCodec.load(old,g.look,g.wheels)}.getOrNull()}
            fun save(){
                runCatching{g.saveShelf(g.shelf().put(k,DesignCodec.export(g.look,g.wheels)))}.onSuccess{g.toast(t("Gespeichert","Saved"))}
                    .onFailure{g.toast(t("Speichern fehlgeschlagen","Could not save"))}
            }
            Column(M.weight(1f).glass(g,preset?.let{hex(it.paint)}?:Color.White,RR).tap{
                if(preset==null)save() else {g.style(preset);g.view(preset.preferred)}
            }.padding(vertical=11.dp),horizontalAlignment=Alignment.CenterHorizontally){
                H(5)
                Sym(if(preset==null)I.Add else I.DirectionsCar,size=29,color=preset?.let{hex(it.paint)}?:Dim)
                H(8);Ink(t("Design","Design")+" "+(i+1),14,weight=FontWeight.Bold)
                if(old!=null)Row{
                    IconButton(onClick={g.ask(t("Überschreiben?","Overwrite?"),t("Aktuelles Design speichern","Save current design")){save()}}){
                        Sym(I.Save,t("Speichern","Save"),17,Dim)}
                    IconButton(onClick={g.ask(t("Löschen?","Delete?"),t("Gespeichertes Design entfernen","Remove this saved design"),danger=true){
                        g.saveShelf(g.shelf().apply{remove(k)})}}){Sym(I.DeleteOutline,t("Löschen","Delete"),17,Dim)}
                }else{H(8);Hint(t("Speichern","Save"));H(14)}
            }
        }
    }
    H()
    val samples=remember{g.app.assets.list("designs")?.sorted().orEmpty()}
    Row(M.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(7.dp)){
        samples.forEach{item->
            Chip(g,item.substringAfter(' ').substringBefore('.'),compact=true){
                val next=runCatching{
                    val d=g.app.assets.open("designs/"+item).bufferedReader().use{JSONObject(it.readText())}
                    DesignCodec.load(d,g.look,g.wheels)
                }.getOrNull()
                if(next==null)g.toast(t("Datei nicht erkannt","File not recognized"))
                else {g.style(next);g.view(next.preferred)}
            }
        }
    }
}
@Composable fun DesignExchange(g:Garage,wheelOnly:Boolean=false){
    val ctx=LocalContext.current
    val read=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null)g.scope.launch{
            val d=withContext(Dispatchers.IO){
                runCatching{
                    val text=checkNotNull(ctx.contentResolver.openInputStream(uri)).bufferedReader().use{r->
                        val b=CharArray(8193);var n=0
                        do{val sz=r.read(b,n,b.size-n);if(sz<=0)break;n+=sz}while(n<b.size)
                        require(n<=8192);String(b,0,n)
                    }
                    val obj=JSONObject(text)
                    require(text.toByteArray().size<=if(wheelOnly)4096 else 8192)
                    DesignCodec.load(obj,g.look,g.wheels,wheelOnly)
                }.getOrNull()
            }
            if(d==null){g.toast(t("Datei nicht erkannt","File not recognized"));return@launch}
            g.ask(t("Design übernehmen?","Apply design?"),if(wheelOnly)t("Nur die Felgen werden geändert.","Only the wheels will change.")else d.model.family+" · #"+d.paint){
                g.style(d)
            }
        }
    }
    Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
        Chip(g,t("Importieren","Import"),I.FileOpen,mod=M.weight(1f)){
            runCatching{read.launch(arrayOf("application/json","text/plain","application/octet-stream"))}
                .onFailure{g.toast(t("Keine Dateien-App gefunden","No file manager found"))}
        }
        Chip(g,t("Exportieren","Export"),I.Share,on=true,mod=M.weight(1f),enabled=!wheelOnly||g.look.wheel=="photo"){
            g.ask(t("Design teilen?","Share design?"),if(wheelOnly)t("Die Datei enthält die Felgenform und Farbe.","The file contains the wheel shape and color.")
                else t("Geteilt werden Design und Anordnung. Fahrzeugname, Kennzeichen, Fotos und Zugangsdaten bleiben privat.",
                    "Includes styling and layout. Name, plate, pictures and credentials stay private.")){
                runCatching{
                    val content=DesignCodec.export(g.look,g.wheels,wheelOnly).toString()
                    require(content.toByteArray().size<=if(wheelOnly)4096 else 8192)
                    shareText(ctx,if(wheelOnly)"VoltLane-Wheel.json" else "VoltLane-Design.json",content,"application/json")
                }.onFailure{g.toast(t("Teilen fehlgeschlagen","Could not share"))}
            }
        }
    }
    H(8)
    Hint(t("Kompatibel mit VoltLane für iPhone und Mac.","Compatible with VoltLane for iPhone and Mac."))
}
