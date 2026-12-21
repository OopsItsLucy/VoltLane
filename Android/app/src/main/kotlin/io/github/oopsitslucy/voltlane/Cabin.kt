package io.github.oopsitslucy.voltlane

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.rounded.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import kotlin.math.*

// Screen coordinates in dp, matching the orthographic span in cabinLayout.js.
// Commands stay in native controls. There is no vehicle access from WebGL.
internal class CabinProjection(val width:Float,val height:Float,val zoom:Boolean,truck:Boolean,val right:Boolean) {
    val unit=if(zoom)min(height*1.82f,width*1.62f) else min(height,width*1.24f)
    val depth=if(truck).82f else 1f
    private val shift=if(zoom)-.012f*depth else if(truck)-.062f else 0f
    fun project(x:Float,z:Float)=Offset(width/2+unit*x,height/2+unit*(shift+z*depth))
    fun anchor(n:Int)=when(n){
        0,1->project(if(n==0)-.067f else .067f,-.005f)
        in 2..4->project((n-3)*.061f,.143f)
        5->project(if(right).067f else -.067f,-.109f)
        else->project(0f,-.212f)
    }
    fun target(n:Int):Offset{
        if(height<162){
            val column=when(n){0,3->1;1,4->2;2->0;5->if(right)3 else 0;else->if(right)0 else 3}
            return Offset(25f+column*(width-56f)/3,if(n in 2..4)height-26 else 26f)
        }
        val here=anchor(n)
        val middle=width/2
        val sign=if(n==6)if(right)-1 else 1 else if(here.x<middle)-1 else 1
        val bottom=max(24f,height-24f)
        if(zoom){
            val front=anchor(0).y
            val x=if(n==3||n==6)middle else middle+sign*max(49f,abs(here.x-middle))
            val y=when(n){
                5,6->min(front-49f,here.y)
                in 2..4->max(front+49f,here.y)
                else->front
            }
            return Offset(x,y.coerceIn(24f,bottom))
        }
        val rail=max(50f,min(middle-(if(height<275)81 else 26),unit*.236f+44))
        val row=min(height/2+12,max(75f,anchor(0).y))
        val gap=max(50f,unit*.193f)
        if(n==3)return Offset(middle,min(bottom,project(0f,.323f).y))
        val y=when(n){5,6->row-gap;in 2..4->row+gap;else->row}
        return Offset(middle+rail*sign,y.coerceIn(24f,bottom))
    }
}

@Composable fun Cabin(g:Garage,zoom:Boolean,toggleZoom:()->Unit){
    val car=g.cabinInput.preview
    val style=g.look
    val run=car.climate==true && (car.active||g.demo)
    val targets=listOf(t("Vorne links","Front left"),t("Vorne rechts","Front right"),
        t("Hinten links","Rear left"),t("Hinten Mitte","Rear center"),t("Hinten rechts","Rear right"))
    BoxWithConstraints(M.fillMaxSize().clipToBounds().testTag("cabin.map")){
        val plan=CabinProjection(maxWidth.value,maxHeight.value,zoom,style.series=="truck",style.right)
        if(plan.width<206 || plan.height<104)return@BoxWithConstraints
        if(run && style.fx){
            val tint=if((car.left?:0.0)>(car.inside?:50.0)+.3)Fire else Sky
            Airflow(plan,tint, !style.reduce && g.foreground)
        }
        @Composable fun touch(n:Int,icon:ImageVector,title:String,count:Int,enabled:Boolean,act:()->Unit){
            val from=plan.anchor(n)
            val to=plan.target(n)
            val active=count>0
            val ok=enabled && (if (n < 6) g.cabinInput.editable else !g.busy)
            val level=if(n<5)count.coerceIn(0,3) else if(active)1 else 0
            val size=if(zoom && plan.unit<600)32 else 38
            if(!zoom && plan.height>=162){
                Canvas(M.fillMaxSize()){
                    val source=from*density
                    val end=to*density
                    drawLine(Color.Black.copy(.54f),end,source,2.dp.toPx())
                    drawLine(if(active)Fire else Chalk.copy(.6f),end,source,.9.dp.toPx())
                    drawCircle(Color.Black.copy(.6f),3.7.dp.toPx(),source)
                    drawCircle(if(active)Fire else Color.White,2.7.dp.toPx(),source)
                }
                // The exact seat remains tappable even with its larger accessible
                // control on the rail. Never give close neighbours overlapping hits.
                val area=min(46f,plan.unit*.058f)
                val latest by rememberUpdatedState(act)
                if(ok)Box(M.absoluteOffset((from.x-area/2).dp,(from.y-area/2).dp)
                    .size(area.dp).pointerInput(n,style.series,style.right){detectTapGestures{latest()}})
            }
            val description=if(count<=0)t("Aus","Off") else if(n<5)level.toString() else t("An","On")
            Box(M.absoluteOffset((to.x-24).dp,(to.y-24).dp).size(48.dp)
                .testTag("cabin.zone.$n").clip(CircleShape).tap(ok,act)
                .semantics{stateDescription=description}.alpha(if(ok)1f else .56f),contentAlignment=Alignment.Center){
                Column(M.size(size.dp).clip(CircleShape)
                    .background((if(active)Color(0xFF87391A) else Color(0xFF141B23)).copy(if(zoom).83f else .94f))
                    .border(.9.dp,if(active)Fire.copy(.75f) else Chalk.copy(.24f),CircleShape),
                    horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
                    Sym(icon,title,if(n>=5)18 else 16,if(active)Color(0xFFFFC08B) else Chalk)
                    if(n<5) {
                        H(2)
                        Row(horizontalArrangement=Arrangement.spacedBy(2.dp)){
                            repeat(3){i->Box(M.size(5.dp,2.5.dp).background(if(i<level)Fire else Chalk.copy(.36f),Pill))}
                        }
                    }
                }
            }
        }
        for(n in targets.indices){
            val level=car.heat.getOrNull(n)
            touch(n,I.Waves,targets[n],level?:0,level!=null){g.cabinInput.edit(seatOps[n], ((g.cabinInput.preview.heat.getOrNull(n) ?: 0)+3)%4)}
        }
        touch(5,I.SportsMotorsports,t("Lenkrad","Steering wheel"),if(car.wheel==true)1 else 0,car.wheel!=null){
            g.cabinInput.edit("wheel",if(g.cabinInput.preview.wheel==true)0 else 1)
        }
        touch(6,I.AcUnit,t("Enteisen","Defrost"),if(car.defrost==true)1 else 0,car.defrost!=null){g.quick("defrost")}
        Box(M.align(Alignment.BottomEnd).padding(end=7.dp,bottom=6.dp).size(48.dp)
            .testTag("cabin.zoom").clip(CircleShape).tap(action=toggleZoom),contentAlignment=Alignment.Center){
            Box(M.size(33.dp).background(Chalk.copy(.09f),Pill).border(.75.dp,Chalk.copy(.14f),Pill),
                contentAlignment=Alignment.Center){
                Sym(if(zoom)I.FullscreenExit else I.OpenInFull,
                    if(zoom)t("Auto","Car") else t("Innenraum","Interior"),16)
            }
        }
    }
}

@Composable private fun Airflow(plan:CabinProjection,tint:Color,moving:Boolean){
    val phase=if(!moving)null else rememberInfiniteTransition(label="air").animateFloat(0f,1f,
        infiniteRepeatable(tween(2200,easing=LinearEasing)),label="flow")
    Canvas(M.fillMaxSize()){
        val scale=plan.unit/540f*density
        val origin=plan.project(0f,0f)*density
        withTransform({translate(origin.x,origin.y);scale(scale,scale*plan.depth,Offset.Zero)}){
            for(side in listOf(-1,1))for(lane in -2..2){
                val x=side*(32f+lane*7.1f)
                val path=Path().apply{moveTo(x,-76f);cubicTo(x-side*6,-39f,x+side*6,-8f,side*(32f+lane*9.5f),58f-abs(lane)*9)}
                drawPath(path,Brush.verticalGradient(listOf(tint.copy(.16f),tint.copy(.36f),Color.Transparent),-76f,55f),style=Stroke(4f))
                val wave=((phase?.value?:.24f)+abs(lane)*.062f)%1f
                val pm=PathMeasure();pm.setPath(path,false)
                val p=Path();pm.getSegment(pm.length*.73f*wave,pm.length*(.73f*wave+.255f),p,true)
                drawPath(p,tint.copy(.69f*sin(wave*PI).toFloat()),style=Stroke(1.8f,cap=StrokeCap.Round))
            }
        }
    }
}
