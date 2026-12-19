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

import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.animation.core.*
private fun DrawScope.interior(paint:Color,leather:Color,right:Boolean,square:Boolean){
    val scale=min(size.width/310f,size.height/317f)
    val d=Color(0xFF0B0F15); val light=Color(0xFF738198);val ink=Color.Black
    val lit=Color.White; val clear=Color.Transparent
    withTransform({translate(center.x,center.y);scale(scale,scale,Offset.Zero)}){
        fun block(x:Float,y:Float,w:Float,h:Float,r:Float,brush:Brush){
            drawRoundRect(brush,Offset(x,y),Size(w,h),CornerRadius(r))
        }
        fun grad(y:Float,to:Float,c1:Color,c2:Color,c3:Color?=null,c4:Color?=null,c5:Color?=null)=Brush.verticalGradient(listOfNotNull(c1,c2,c3,c4,c5),y,to)
        val top=if(square)106f else 91f
        val body=Path().apply{
            moveTo(-104f,162f);cubicTo(-127f,112f,-117f,-48f,-107f,-76f)
            lineTo(-top,-174f);lineTo(top,-174f);lineTo(107f,-76f)
            cubicTo(117f,-48f,127f,112f,104f,162f);close()
        }
        drawPath(body,paint)
        drawPath(body,Brush.horizontalGradient(listOf(d.copy(.8f),clear,lit.copy(.3f),ink.copy(.5f),lit.copy(.28f),clear,d.copy(.85f)),-122f,122f))
        drawPath(body,lit.copy(.4f),style=Stroke(1f))
        for(s in listOf(-1f,1f)){
            val mirror=Path().apply{moveTo(102*s,-92f);cubicTo(116*s,-103f,142*s,-81f,138*s,-70f);quadraticTo(131*s,-66f,106*s,-70f);close()}
            drawPath(mirror,grad(-95f,-68f,paint,paint,ink));drawPath(mirror,ink.copy(.6f),style=Stroke(1.3f))
        }
        block(-104f,-151f,208f,338f,53f,grad(-164f,157f,light,d,Color(0xFF222A35),ink))
        drawRoundRect(ink,Offset(-104f,-151f),Size(208f,338f),CornerRadius(53f),style=Stroke(3f))
        val window=Path().apply{
            moveTo(-100f,-64f);lineTo(-88f,-139f);quadraticTo(0f,-169f,88f,-139f);lineTo(100f,-64f);quadraticTo(0f,-84f,-100f,-64f);close()
        }
        drawPath(window,Brush.linearGradient(listOf(Color(0xFF0E1521),Color(0xFF334456),Color(0xFF1C2532),d),Offset(-78f,-126f),Offset(92f,-74f)))
        drawPath(window,lit.copy(.2f),style=Stroke(1.2f))
        drawPath(window,Brush.linearGradient(listOf(clear,lit.copy(.12f),clear),Offset(10f,-148f),Offset(48f,-94f)))
        for(s in listOf(-1f,1f)){
            drawCircle(Brush.radialGradient(listOf(ink,clear),Offset(s*60,-27f),45f),45f,Offset(s*60,-27f))
            if((s==1f)==right) for(q in listOf(-11f,9f)){
                block(s*60+q-4,-46f,if(q>0)8f else 16f,if(q>0)17f else 9f,2f,grad(-46f,-31f,ink,light.copy(.32f),ink))
            }
        }
        val dash=Path().apply{moveTo(-99f,-63f);quadraticTo(0f,-86f,99f,-63f);lineTo(91f,-50f);quadraticTo(0f,-58f,-91f,-50f);close()}
        drawPath(dash,grad(-77f,-48f,light,d,Color(0xFF363F4B),ink))
        drawLine(Mint.copy(.54f),Offset(-78f,-64f),Offset(78f,-64f),1f)
        block(-23f,-65f,46f,9f,4f,grad(-65f,-56f,ink,light,d))
        block(-17f,-38f,34f,98f,11f,grad(-38f,60f,light,d,ink,light,d))
        for(x in listOf(-8f,8f)){
            drawCircle(ink,6.6f,Offset(x,0f));drawCircle(light.copy(.35f),6.6f,Offset(x,0f),style=Stroke(.8f))
        }
        block(-15f,10f,30f,46f,8f,grad(8f,53f,Color(0xFF3A414D),d))
        fun seat(x:Float,y:Float,w:Float,h:Float){
            val a=x-w*.5f;val b=y-h*.5f
            block(a-2,b+1,w+4,h+5,17f,SolidColor(ink.copy(.83f)))
            val cushion=Path().apply{
                moveTo(x,b+1)
                for(side in listOf(1f,-1f)){
                    val s=side*w
                    cubicTo(x+s*.41f,b-2,x+s*.52f,b+2,x+s*.49f,b+h*.32f)
                    cubicTo(x+s*.45f,b+h*.55f,x+s*.52f,b+h*.68f,x+s*.46f,b+h*.78f)
                    quadraticTo(x+s*.39f,b+h*1.04f,x,b+h)
                    lineTo(x,b+1)
                };close()
            }
            drawPath(cushion,leather)
            drawPath(cushion,Brush.horizontalGradient(listOf(ink.copy(.1f),lit.copy(.27f),ink.copy(.12f),ink.copy(.26f),clear,lit.copy(.15f),ink.copy(.45f)),a,a+w))
            drawPath(cushion,grad(b,b+h,lit.copy(.18f),clear,d.copy(.74f)))
            drawRoundRect(ink.copy(.34f),Offset(a+9,b+5),Size(w-18,h-20),CornerRadius(9f),style=Stroke(1.2f))
            drawRoundRect(lit.copy(.36f),Offset(a+9,b+5),Size(w-18,h-20),CornerRadius(9f),style=Stroke(.7f,pathEffect=PathEffect.dashPathEffect(floatArrayOf(1.5f,1.9f))))
            for(s in listOf(-1f,1f)){
                val e=x+s*w*.29f
                drawPath(Path().apply{moveTo(e,b+5);cubicTo(e+s*4,b+15,e-s*4,b+h*.56f,e+s*2,b+h-13)},ink.copy(.22f),style=Stroke(3f))
            }
            for(i in listOf(.3f,.49f)){
                val z=b+i*h
                drawPath(Path().apply{moveTo(x-w*.265f,z);quadraticTo(x,z-5,x+w*.265f,z)},ink.copy(.20f),style=Stroke(1f))
            }
            val back=grad(b+h-19,b+h+4,lerp(leather,lit,.34f),leather,lerp(leather,ink,.56f))
            block(a+1,b+h-19,w-2,23f,9f,back)
            block(x-w*.246f,b+h-18,w*.492f,18f,7f,back)
            drawRoundRect(ink.copy(.45f),Offset(x-w*.246f,b+h-18),Size(w*.492f,18f),CornerRadius(7f),style=Stroke(1f))
        }
        seat(-60f,14f,76f,75f);seat(60f,14f,76f,75f)
        seat(-61f,98f,64f,65f);seat(0f,98f,56f,65f);seat(61f,98f,64f,65f)
    }
}
@Composable fun Cabin(g:Garage,m:Modifier){
    val c=g.car
    val warm=(c.left?:20.0)>(c.inside?:20.0)
    val tint=if(warm)Fire else Sky
    val run=c.climate==true && (c.active||g.demo)
    val heatLabels=listOf(t("Vorne links","Front left"),t("Vorne rechts","Front right"),t("Hinten links","Rear left"),t("Hinten Mitte","Rear center"),t("Hinten rechts","Rear right"))
    BoxWithConstraints(m.clipToBounds(),contentAlignment=Alignment.Center){
        val s=min(maxWidth.value/310f,maxHeight.value/317f)
        val l=g.look
        Canvas(M.fillMaxSize()){interior(hex(l.paint),hex(l.seats),l.right,l.series=="truck")}
        if(run){
            val phase=if(l.reduce || !g.foreground)null else rememberInfiniteTransition(label="air").animateFloat(0f,1f,infiniteRepeatable(tween(2070,easing=LinearEasing)),label="flow")
            Canvas(M.fillMaxSize()){
                val unit=min(size.width/310f,size.height/317f)
                withTransform({translate(center.x,center.y);scale(unit,unit,Offset.Zero)}){
                    for(side in listOf(-1,1))for(lane in -2..2){
                        val x=side*57f+lane*11
                        val path=Path().apply{moveTo(x,-58f);cubicTo(x-3*side,-30f,x+20*side,6f,x+13*side,50f)}
                        drawPath(path,Brush.verticalGradient(listOf(tint.copy(.2f),tint.copy(.44f),Color.Transparent),-57f,51f),style=Stroke(4.5f))
                        val wave=((phase?.value?:.24f)+abs(lane)*.08f)%1f
                        val pm=PathMeasure();pm.setPath(path,false)
                        val p=Path();pm.getSegment(pm.length*.77f*wave,pm.length*(.77f*wave+.2f),p,true)
                        drawPath(p,tint.copy(.7f*sin(wave*PI).toFloat()),style=Stroke(1.8f,cap=StrokeCap.Round))
                    }
                }
            }
        }
        @Composable fun touch(x:Int,y:Int,icon:ImageVector,title:String,level:Int,enabled:Boolean=true,act:()->Unit){
            val on=level>0
            Box(M.offset((x*s).dp,(y*s).dp).size((44*s).coerceIn(38f,54f).dp)
                .clip(CircleShape).background(if(on)Fire.copy(.72f) else Night.copy(.78f)).border(.9.dp,Chalk.copy(.45f),Pill)
                .tap(enabled,act),contentAlignment=Alignment.Center){
                Column(horizontalAlignment=Alignment.CenterHorizontally){
                    Sym(icon,title,if(s<.85f)17 else 21,if(enabled)Chalk else Muted)
                    if(on)Row(horizontalArrangement=Arrangement.spacedBy(2.dp)){
                        repeat(level.coerceAtMost(3)){Box(M.size(4.dp,2.dp).background(Color.White,Pill))}
                    }
                }
            }
        }
        touch(0,-118,I.AcUnit,t("Enteisen","Defrost"),if(c.defrost==true)1 else 0){g.quick("defrost")}
        touch(if(l.right)60 else -60,-61,I.SportsMotorsports,t("Lenkrad","Steering wheel"),if(c.wheel==true)1 else 0,c.wheel!=null){g.act("wheel",if(c.wheel==true)0 else 1)}
        for(i in 0..4){
            val z=c.heat.getOrNull(i)
            touch(listOf(-60,60,-60,0,60)[i],if(i<2)6 else 86,I.Waves,heatLabels[i],z?:0,z!=null){g.act(seatOps[i],((z?:0)+3)%4)}
        }
    }
}
