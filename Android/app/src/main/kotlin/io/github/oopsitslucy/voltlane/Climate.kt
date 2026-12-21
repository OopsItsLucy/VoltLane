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

@Composable fun ClimatePanel(g:Garage) {
    val c=g.cabinInput.preview
    val tempL=c.left?:21.0
    val tempR=c.right?:tempL
    var right by remember{mutableStateOf(false)}
    var dragging by remember{mutableStateOf<Float?>(null)}
    val current=if(right)tempR else tempL
    val v=dragging?.toDouble()?:current
    val a=accent(g)
    val on=c.climate==true
    fun set(x:Double){
        val value=(round(x*2)/2.0).coerceIn(15.0,28.0)
        val latest=g.cabinInput.preview
        if(g.linked)g.cabinInput.edit("temp",value)
        else g.cabinInput.edit("dualTemp",if(right)latest.left?:tempL else value,if(right)value else latest.right?:tempR)
    }
    fun step(by: Double) {
        val latest=g.cabinInput.preview
        set(((if(right) latest.right else latest.left) ?: v) + by)
    }
    Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically){
        Sym(I.Thermostat,size=18,color=a);W(5)
        Ink(t("Innen","Inside"),14,Dim);W(8);Ink(g.temp(c.inside),16,weight=FontWeight.Bold)
        Spacer(M.weight(1f));Ink(t("Außen","Outside"),14,Dim);W(8);Ink(g.temp(c.outside),16)
    }
    H(15)
    Row(M.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)){
        Chip(g,t("Links","Left")+"   "+g.temp(c.left,false),on=g.linked||!right,mod=M.weight(1f)){
            if(g.linked)g.linked=false
            right=false
        }
        Orb(g,if(g.linked)I.Link else I.LinkOff,t("Beide Seiten","Both sides"),42,g.linked){
            g.linked=!g.linked
            right=false
            if(g.linked && tempL!=tempR)set(tempL)
        }
        Chip(g,t("Rechts","Right")+"   "+g.temp(c.right,false),on=g.linked||right,mod=M.weight(1f)){
            if(g.linked)g.linked=false
            right=true
        }
    }
    H(14)
    Row(M.fillMaxWidth().padding(vertical=2.dp),verticalAlignment=Alignment.CenterVertically){
        Orb(g,I.PowerSettingsNew,if(on)actionName("off")else actionName("heat"),48,on,!g.busy){g.quick("climate")}
        W(13);Box(M.width(1.dp).height(32.dp).background(Color.White.copy(.12f)));W(13)
        Orb(g,I.Remove,t("Kälter","Cooler"),42,enabled=v>15 && g.cabinInput.editable && c.left!=null){step(-.5)}
        Column(M.weight(1f),horizontalAlignment=Alignment.CenterHorizontally){
            Ink(if(c.left==null && !g.demo)"–" else g.temp(v,false),35,weight=FontWeight.SemiBold)
            Ink(if(g.cabinInput.pending)t("Ausstehend","Pending") else if(g.linked)t("Beide Seiten","Both sides")else if(right)t("Rechts","Right")else t("Links","Left"),12,Dim)
        }
        Orb(g,I.Add,t("Wärmer","Warmer"),42,enabled=v<28 && g.cabinInput.editable && c.left!=null){step(.5)}
    }
    Slider(value=v.toFloat().coerceIn(15f,28f),onValueChange={dragging=round(it*2)/2},onValueChangeFinished={
        val pending=dragging;dragging=null;pending?.let{set(it.toDouble())}
    },valueRange=15f..28f,enabled=g.cabinInput.editable && c.left!=null,colors=SliderDefaults.colors(activeTrackColor=a,thumbColor=Chalk,inactiveTrackColor=Chalk.copy(.13f)))
    Item(I.AcUnit,t("Enteisen","Defrost"),yesNo(c.defrost),tint=if(c.defrost==true)Fire else Dim){g.quick("defrost")};Line()
    Item(I.Window,t("Fenster","Windows"),opening(c.anyWindow)){g.quick("windows")}
    Section(t("Sitze & Lenkrad","Seats & steering"))
    BoxGroup{
        val names=listOf(t("Vorne links","Front left"),t("Vorne rechts","Front right"),t("Hinten links","Rear left"),t("Hinten Mitte","Rear center"),t("Hinten rechts","Rear right"))
        c.heat.forEachIndexed{i,lvl->
            if(lvl!=null){
                Row(M.fillMaxWidth().heightIn(min=51.dp),verticalAlignment=Alignment.CenterVertically){
                    Ink(names[i],14,mod=M.weight(1f),lines=2)
                    Row(M.background(Chalk.copy(.06f),Pill).padding(3.dp)){
                        for(n in 0..3)Box(M.size(35.dp,35.dp).clip(Pill).background(if(lvl==n)if(n>0)Fire.copy(.23f)else Dim.copy(.24f) else Color.Transparent)
                            .tap{g.cabinInput.edit(seatOps[i],n)},contentAlignment=Alignment.Center){
                                Ink(if(n==0)t("Aus","Off") else n.toString(),12,if(lvl==n&&n>0)Fire else Chalk)
                            }
                    }
                };Line()
            }
        }
        if(c.wheel!=null)Toggle(g,t("Lenkradheizung","Heated steering wheel"),c.wheel,I.SportsMotorsports){g.cabinInput.edit("wheel",if(it)1 else 0)}
        if(c.autoL!=null)Toggle(g,t("Automatik links","Auto · left"),c.autoL){g.act("autoLeft",if(it)1 else 0)}
        if(c.autoR!=null)Toggle(g,t("Automatik rechts","Auto · right"),c.autoR){g.act("autoRight",if(it)1 else 0)}
    }
    if(c.keeper!=null){
        Section(t("Klima halten","Keep climate"))
        Picker(g,listOf("0" to t("Aus","Off"),"1" to t("Halten","Keep"),"2" to t("Hund","Dog"),"3" to "Camp"),c.keeper.toString()){g.act("keeper",it.toInt())}
    }
    if(c.overheat!=null){
        Section(t("Überhitzungsschutz","Cabin overheat protection"))
        Picker(g,listOf("0" to t("Aus","Off"),"1" to t("An","On"),"2" to t("Ohne A/C","No A/C")),c.overheat.toString()){g.act("overheat",it.toInt())}
    }
    H();Item(I.Event,t("Vorklimatisierung planen","Plan preconditioning")){g.go(Page.PLANS)}
    if(!g.demo)ConnectionStrip(g)
}
