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

import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.util.VelocityTracker

val pages=Page.entries.take(6)
@Composable fun NavBar(g:Garage,mod:Modifier,wide:Boolean) {
    val haptic=LocalHapticFeedback.current
    fun choose(page:Page){
        if(page!=g.page && g.look.feedback)haptic.performHapticFeedback(androidx.compose.ui.hapticfeedback.HapticFeedbackType.ContextClick)
        g.go(page)
    }
    var point by remember{mutableIntStateOf(-1)}
    val active=if(point>=0)point else if(g.page.ordinal<=5)g.page.ordinal else 5
    Box(mod.padding(start=12.dp,end=12.dp,bottom=if(wide)7.dp else 11.dp),contentAlignment=Alignment.BottomCenter){
        Row(M.widthIn(max=588.dp).fillMaxWidth().height(if(wide)66.dp else 73.dp).shadow(9.dp,Pill).clip(Pill).background(Color(0xFF10171E))
            .glass(g,shape=Pill,solid=true).padding(5.dp)
            .pointerInput(Unit){
                awaitEachGesture {
                    val down=awaitFirstDown(false,PointerEventPass.Initial)
                    var dragging=false
                    try{
                        while(true){
                            val change=awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull{it.id==down.id}?:break
                            if((change.position-down.position).getDistance()>viewConfiguration.touchSlop)dragging=true
                            if(dragging){
                                val p=change.position
                                point=if(p.y in -16f..size.height+16f && p.x in 0f..size.width.toFloat())((p.x/size.width)*6).toInt().coerceIn(0,5) else -1
                                change.consume()
                            }
                            if(change.changedToUpIgnoreConsumed()){
                                if(dragging && point in 0..5)choose(pages[point])
                                break
                            }
                        }
                    }finally{point=-1}
                }
            },verticalAlignment=Alignment.CenterVertically){
            pages.forEachIndexed{i,p->
                val on=active==i
                val color=if(on)accent(g)else Color(0xFFCFD5DE)
                val bg by androidx.compose.animation.animateColorAsState(if(on)accent(g).copy(.145f)else Color.Transparent,label="tab")
                Column(M.weight(1f).fillMaxHeight().clip(Pill).background(bg).semantics{selected=on}.tap{choose(p)},
                    horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                    Sym(p.icon(),size=if(wide)21 else 24,color=color);H(2)
                    Ink(p.navTitle(),if(wide)10 else 11,color,if(on)FontWeight.Bold else FontWeight.Medium,center=true)
                }
            }
        }
    }
}
@Composable fun Header(g:Garage,mod:Modifier,wide:Boolean){
    val c=g.car
    val home=g.page==Page.CAR
    val shade=when{
        g.demo->Fire
        c.source==Source.BLUETOOTH->accent(g)
        c.source==Source.CLOUD && c.status=="online" && c.readyToAct(g.now)->accent(g)
        else->Dim
    }
    val tag=when{
        g.demo->t("Demo","Demo")
        c.source==Source.BLUETOOTH && g.link==Link.READY->"Bluetooth"
        c.status=="asleep"->t("Schläft","Asleep")
        c.status=="offline"->"Offline"
        c.source==Source.CLOUD && c.readyToAct(g.now)->"Tesla"
        c.source==Source.REPORT->t("Bericht","Report")
        c.source==Source.CACHE || c.source==Source.CLOUD ->t("Gespeichert","Saved")
        g.link==Link.SEARCH ->t("Suche","Searching")
        else->t("Verbinden","Connect")
    }
    Column(mod.padding(horizontal=20.dp).padding(top=if(wide)8.dp else 13.dp)){
        Row(M.fillMaxWidth().height(if(wide)42.dp else 53.dp),verticalAlignment=Alignment.CenterVertically){
            if(!home){Orb(g,I.ChevronLeft,t("Zurück","Back"),39){g.back()};W(11)}
            Column(M.weight(1f)){
                Ink(if(home)g.title else g.page.label(),if(wide)21 else if(home)29 else 24,weight=FontWeight.Bold,
                    lines=if(!home && g.page.label().length>18)2 else 1)
                if(home&&!wide)Ink(if(g.demo)t("Demomodus","Demo mode")else c.model.ifBlank{g.look.model.family},12,Dim)
            }
            if(home || g.page in listOf(Page.DOORS,Page.ENERGY,Page.CLIMATE)){
                W(5)
                Chip(g,tag,if(c.source==Source.BLUETOOTH)I.Bluetooth else null,true,compact=true,shade=shade){
                    if(g.demo)g.go(Page.CONNECTIONS) else g.sheet=Panel.OFFLINE
                }
            }
            if(home){W(7);Orb(g,I.Palette,t("Anpassen","Customize"),38){g.go(Page.STUDIO)}}
            if(g.page==Page.STUDIO){Orb(g,I.Tune,t("Darstellung","Appearance"),38){g.go(Page.DISPLAY)}}
            if(g.page==Page.DIAGNOSTICS){Orb(g,I.Refresh,t("Aktualisieren","Refresh"),38){g.refreshDiag()}}
        }
        if(home){
            H(if(wide)2 else 9)
            Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
                Row(M.clip(Pill).tap{g.style(g.look.copy(batteryFirst=!g.look.batteryFirst))}.padding(vertical=2.dp),verticalAlignment=Alignment.CenterVertically){
                    val bat=c.battery
                    val tint=if(bat!=null && bat<16)Danger else if(c.charging==true)accent(g)else Chalk
                    Canvas(M.size(27.dp,15.dp)){
                        val w=size.width-3.dp.toPx()
                        drawRoundRect(Dim,size=Size(w,size.height),cornerRadius=CornerRadius(3.dp.toPx()),style=androidx.compose.ui.graphics.drawscope.Stroke(1.3.dp.toPx()))
                        drawRoundRect(tint,topLeft=Offset(2.dp.toPx(),2.dp.toPx()),size=Size((w-4.dp.toPx())*(bat?.toFloat()?:0f).coerceIn(0f,100f)/100f,size.height-4.dp.toPx()),cornerRadius=CornerRadius(1.8.dp.toPx()))
                        drawRoundRect(Dim,Offset(w+1.dp.toPx(),size.height*.32f),Size(2.dp.toPx(),size.height*.36f),CornerRadius(2f))
                    }
                    if(c.charging==true)Sym(I.Bolt,size=16,color=accent(g))
                    W(7)
                    val b=arc(bat,0)+" %";val r=g.distance(c.range)
                    Ink(if(g.look.batteryFirst)b else r,18,weight=FontWeight.SemiBold)
                    W(8);Ink(if(g.look.batteryFirst)r else b,14,Dim)
                }
                Spacer(M.weight(1f))
                if(c.motionFresh(g.now)&&c.moving){
                    Sym(if(c.gear=="R")I.ArrowDownward else I.ArrowUpward,size=15,color=accent(g));W(5)
                    Column(horizontalAlignment=Alignment.End){Ink(g.speed(c.speed),15);Ink(clock(c.movementAt,true),10,Dim)}
                }else if(c.locked!=null) {
                    Sym(if(c.locked) I.Lock else I.LockOpen,size=14,color=if(c.locked)Dim else Fire)
                    W(5);Ink(lockText(c.locked),12,if(c.locked)Dim else Fire)
                }
            }
        }
    }
}
val cameras=listOf("studio","front","side","rear","plate","top","climate","tires","port","rim")
fun cameraName(k:String)=when(k){
    "front"->t("Front","Front");"rear"->t("Heck","Rear");"side"->t("Profil","Side");"plate"->t("Kennzeichen","Plate")
    "top"->t("Oben","Top");"tires"->t("Reifendruck","Tire pressure");"port"->t("Anschluss","Charge port")
    "climate"->t("Innenraum","Cabin");"rim"->t("Felge","Wheel");else->"Studio"
}
@Composable fun StudioBar(g:Garage){
    Row(M.glass(g,solid=true).padding(horizontal=5.dp,vertical=3.dp),verticalAlignment=Alignment.CenterVertically){
        Box(M.size(37.dp).clip(Pill).tap{g.cinema=!g.cinema;g.tour=false},contentAlignment=Alignment.Center){
            Sym(if(g.cinema)I.FullscreenExit else I.OpenInFull,t("Vollbild","Fullscreen"),18)
        }
        Box(M.size(.7.dp,17.dp).background(Color.White.copy(.18f)))
        Row(M.clip(Pill).tap{g.sheet=Panel.CAMERAS}.padding(horizontal=12.dp,vertical=8.dp),verticalAlignment=Alignment.CenterVertically){
            Sym(I.ViewInAr,size=18,color=accent(g));W(7);Ink(cameraName(g.shot),13);W(2);Sym(I.KeyboardArrowDown,size=14,color=Dim)
        }
        Box(M.size(.7.dp,17.dp).background(Color.White.copy(.18f)))
        Box(M.size(37.dp).clip(Pill).tap{g.tour=false;g.view()},contentAlignment=Alignment.Center){
            Sym(I.CenterFocusStrong,t("Ansicht zurücksetzen","Reset view"),19)
        }
    }
}
fun Garage.camera(k:String){view(k);sheet=Panel.NONE}
@OptIn(ExperimentalMaterial3Api::class)
@Composable fun Dialogs(g:Garage){
    if(g.sheet!=Panel.NONE){
        val modal=rememberModalBottomSheetState(skipPartiallyExpanded=true)
        ModalBottomSheet(onDismissRequest={g.sheet=Panel.NONE},sheetState=modal,containerColor=Color(0xFF111820),contentColor=Chalk){
            Column(M.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start=22.dp,end=22.dp,bottom=35.dp)){
                when(g.sheet){
                    Panel.CAMERAS->{
                        Ink(t("Perspektive","Perspective"),22,weight=FontWeight.Bold);H()
                        cameras.chunked(2).forEach{row->
                            Row(M.fillMaxWidth(),horizontalArrangement=Arrangement.spacedBy(9.dp)){
                                row.forEach {k->Chip(g,cameraName(k),if(g.shot==k)I.Check else null,g.shot==k,M.weight(1f)){g.camera(k)}}
                            };H(8)
                        }
                        Item(I.RotateRight,t("360° im Vollbild","360° fullscreen")){g.cinema=true;g.tour=!g.tour;g.sheet=Panel.NONE}
                        Toggle(g,t("Markierungen","Markers"),g.look.markers,I.PinDrop){g.style(g.look.copy(markers=it))}
                        if(g.canReplayDemoCable){Item(I.PlayCircleOutline,t("Anschlussanimation wiederholen","Replay plug-in animation")){g.replayDemoCable()}}
                    }
                    Panel.LANGUAGE->{
                        Ink(t("Sprache","Language"),22,weight=FontWeight.Bold);H()
                        (mapOf("" to t("System","System"))+LANGUAGES).forEach{(k,v)->
                            Item(if(g.look.language==k)I.Check else I.Language,v){g.sheet=Panel.NONE;g.style(g.look.copy(language=k))}}
                    }
                    Panel.EDIT_PLAN->PlanForm(g)
                    Panel.OFFLINE->ConnectionActions(g)
                    Panel.DIAG_PREVIEW->LogPreview(g)
                    else->ExtraPanel(g)
                }
            }
        }
    }
    val ask=g.confirm
    if(ask!=null)AlertDialog(onDismissRequest={g.confirm=null},title={Text(ask.title)},text={Text(ask.msg)},dismissButton={
        TextButton(onClick={g.confirm=null}){Text(t("Abbrechen","Cancel"))}
    },confirmButton={TextButton(onClick={g.confirm=null;ask.action()}){Text(ask.ok,color=if(ask.danger)Danger else accent(g))}})
    val r=g.review
    if(r!=null)AlertDialog(onDismissRequest={g.review=null},title={Text(if(r.wake)t("Auto aufwecken?","Wake the vehicle?") else actionName(r.job.op))},
        text={Text(g.hub.reviewText(r))},dismissButton={TextButton(onClick={g.review=null}){Text(t("Abbrechen","Cancel"))}},
        confirmButton={TextButton(onClick={g.review=null;g.hub.confirm(r)}){Text(if(r.wake)t("Aufwecken","Wake")else t("Bestätigen","Confirm"),color=Fire)}})
    if(g.reportSite || g.reportQuiet)ReportBrowser(g)
}
