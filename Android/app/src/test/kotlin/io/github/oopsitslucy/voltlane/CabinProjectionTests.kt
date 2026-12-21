package io.github.oopsitslucy.voltlane

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.*
import org.junit.Test
import kotlin.math.*

class CabinProjectionTests {
    @Test fun climateTargetsRemainSeparateWhenRotatedOrEnlarged(){
        for((w,h) in listOf(320 to 220,402 to 309,390 to 187,265 to 140,280 to 165,420 to 240,
            357 to 319,393 to 347,760 to 697,981 to 528)){
            for(config in 0..7){
                val map=CabinProjection(w.toFloat(),h.toFloat(),config and 1>0,config and 2>0,config and 4>0)
                val buttons=(0..6).map{map.target(it)} + Offset(w-31f,h-30f)
                for((index,a) in buttons.withIndex()){
                    assertTrue("within stage",a.x in 24f..w-24f && a.y in 24f..h-24f)
                    for(b in buttons.drop(index+1))assertTrue("overlap $w x $h / $config / $index",
                        max(abs(a.x-b.x),abs(a.y-b.y))>=47.99f)
                }
                assertEquals(map.right,map.anchor(5).x>w/2)
            }
        }
    }
}
