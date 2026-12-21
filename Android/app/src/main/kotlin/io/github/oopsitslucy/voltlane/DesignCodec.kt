package io.github.oopsitslucy.voltlane

import org.json.*
import kotlin.math.*
import java.util.Base64

/** Interchange with the Apple app. Files shared as designs intentionally omit
 * name, plate image, vehicle ID, geolocation, account, keys and schedules. */
object DesignCodec {
    const val FORMAT="voltlane.design.v1"
    const val WHEEL="voltlane.wheel.v1"
    val plateInks=listOf("FFFFFF","131721","FFE0A0","FF997F","8FFFE6","BFCCFF")
    val platePaints=listOf("F5F7F9","131820","5F1B2C","17375C","27645C","765632")
    fun wheel(l:Look,options:List<Rim>):JSONObject{
        val style=l.wheel
        val preset=options.find{it.id==style}
        require(preset!=null || style=="photo" && WheelLab.valid(l.photoWheel))
        val form=json(if(preset==null)l.photoWheel else preset.form)
        val data=mapJson("style" to style,"diameter" to form.optInt("size",20),"depth" to form.optInt("depth",43),
            "invert" to false,"mirror" to false,"threshold" to 8)
        if(style!="photo")return data
        val bands=form.getJSONArray("bands")
        val n=bands.getJSONObject(0).getInt("n")
        val pitch=PI*2/n
        val samples=ByteArray(720)
        for(j in 0..17)for(i in 0..39) {
            val hit=(0 until bands.length()).any{k->
                val row=bands.getJSONObject(k).getJSONArray("rows").getJSONArray(j)
                val center=row.getInt(1)/1000.0
                val half=row.getInt(2)/1000.0
                val delta=i*pitch/40-center
                abs(delta-round(delta/pitch)*pitch)<=half
            }
            samples[j*40+i]=if(hit)15 else 0
        }
        val shape=mapJson("count" to n,"section" to Base64.getEncoder().encodeToString(samples))
        val straight=form.optBoolean("straight")&&n<=12
        if(straight){
            val rows=bands.getJSONObject(0).getJSONArray("rows")
            fun half(i:Int)=rows.getJSONArray(i).let{(it.getDouble(0)*sin(it.getDouble(2)/1000)/.88).roundToInt()}
            val phase=rows.getJSONArray(8).getDouble(1)/1000/pitch
            shape.put("walls",mapJson("inner" to half(3).coerceIn(30,160),"outer" to half(13).coerceIn(40,200),
                "phase" to ((phase-floor(phase))*1000).roundToInt()))
        }
        require(samples.any{it<=5}&&samples.any{it>=10})
        return data.put("shape",shape).put("straight",straight).put("silverBrake",form.optBoolean("silverBrake"))
    }
    private fun spokeForm(w:JSONObject):String{
        val shape=w.getJSONObject("shape")
        val pixels=Base64.getDecoder().decode(shape.getString("section"))
        require(pixels.size==720 && pixels.all{it in 0..15} && pixels.any{it>=10} && pixels.any{it<=5})
        val n=shape.getInt("count")
        val level=w.getInt("threshold")
        require(n in 3..24 && level in 4..12)
        val pitch=PI*2/n
        val walls=shape.optJSONObject("walls")
        val flat=w.optBoolean("straight",walls!=null)
        val flip=if(w.optBoolean("mirror"))-1 else 1
        val invert=w.optBoolean("invert")
        data class Line(val angle:Double,val width:Double)
        fun spans(j:Int):List<Line>{
            fun high(i:Int)=(if(invert)15-pixels[j*40+(i+40)%40] else pixels[j*40+(i+40)%40].toInt())>=level
            val row=mutableListOf<Line>()
            for(i in 0..39)if(high(i)&&!high(i-1)){
                var k=i
                while(k<i+40 && high(k))k++
                if(k-i in 3..37)row+=Line((i+k-1)/80.0,(k-i)/80.0)
            }
            return row.sortedByDescending{it.width}
        }
        val sections=(0..17).map(::spans)
        val split=!flat && n<=12 && sections.count{it.size>=2}>=11
        require(flat || sections.count{it.isNotEmpty()}>=9)
        val bands=JSONArray()
        repeat(if(split)2 else 1){branch->
            val rows=JSONArray()
            var prior=sections.firstOrNull{it.size>branch}?.get(branch)?:Line(0.0,.13)
            for(j in 0..17) {
                val t=j/17.0
                val r=if(flat).195+.777*t else .21+.775*t
                val point=if(flat){
                    val k=min(1.0,5.0/n)
                    val inner=walls?.getInt("inner")?.also{require(it in 30..160)}?.div(1000.0)?:.093*k
                    val outer=walls?.getInt("outer")?.also{require(it in 40..200)}?.div(1000.0)?:.122*k
                    val phase=(walls?.getInt("phase")?:0).also{require(it in 0..1000)}/1000.0
                    val width=.88*(1+(8-level)*.085)
                    val line=max(.026*k,inner+(outer-inner)*(r-.34)/.46)*width
                    val fillet=(.017*(1-t).pow(14)+.016*t.pow(19))*k
                    Line(phase,min(.486,asin(min(.92,(line+fillet)/r))/pitch))
                }else {
                    val options=sections[j].take(if(split)2 else 1).map{it.copy(angle=it.angle+round(prior.angle-it.angle))}
                    options.minByOrNull{abs(it.angle-prior.angle)+abs(it.width-prior.width)*.4}?:prior
                }
                prior=point
                rows.put(JSONArray(listOf((r*1000).roundToInt(),(point.angle*flip*pitch*1000).roundToInt(),(point.width*pitch*1000).roundToInt().coerceIn(8,1047))))
            }
            bands.put(mapJson("n" to n,"finish" to 0,"z" to 0,"lean" to if(flat)0 else flip*4,"rows" to rows))
        }
        require(w.getInt("diameter") in 18..20)
        return mapJson("size" to w.getInt("diameter"),"depth" to w.getInt("depth"),"straight" to flat,
            "silverBrake" to w.optBoolean("silverBrake",walls!=null),"studs" to true,"shell" to false,"covered" to false,"bands" to bands)
            .toString().also{require(WheelLab.valid(it))}
    }
    fun applyWheel(w:JSONObject?,l:Look,options:List<Rim>):Look{
        val style=w?.str("style")?:"standard"
        if(w==null)return l.copy(wheel="standard")
        if(style=="photo")return l.copy(wheel=style,photoWheel=spokeForm(w))
        val preset=options.firstOrNull{it.id==style}?:error("wheel")
        val f=json(preset.form)
        require(f.optInt("size",20)==w.getInt("diameter") && f.optInt("depth",43)==w.getInt("depth"))
        return l.copy(wheel=style)
    }
    fun export(l:Look,options:List<Rim>,wheelOnly:Boolean=false):JSONObject{
        val w=wheel(l,options)
        if(wheelOnly){
            require(l.wheel=="photo")
            return mapJson("format" to WHEEL,"wheel" to w,"tint" to l.rims)
        }
        return mapJson("format" to FORMAT,"light" to l.studio,"paint" to l.paint,"rims" to l.rims,"calipers" to l.calipers.ifEmpty{null},"interior" to l.seats,
            "accent" to l.accent.takeIf{it in studioAccents}.orEmpty().ifEmpty{studioAccents[0]},"wheel" to w.takeIf{l.wheel!="standard"},
            "satin" to l.satin,"carbon" to l.spoiler,"trim" to l.trim,"tinted" to l.tinted,
            "lamps" to l.lights,"air" to l.fx,"nightMode" to l.night,"camera" to l.preferred,
            "shortcuts" to JSONArray(l.quick),"overview" to JSONArray(l.order))
    }
    fun load(j:JSONObject,l:Look,options:List<Rim>,wheelOnly:Boolean=false):Look{
        fun color(k:String)=j.getString(k).also{require(paintRE.matches(it))}.uppercase()
        if(j.str("format")==WHEEL){
            val w=j.getJSONObject("wheel")
            require(w.str("style")=="photo")
            return applyWheel(w,l,options).copy(rims=color("tint"),follow=false)
        }
        require(!wheelOnly && j.str("format") in setOf(FORMAT,"snowflake.design.v1"))
        val quick=j.getJSONArray("shortcuts").texts()
        val order=j.getJSONArray("overview").texts()
        val accent=color("accent")
        val studio=j.str("light")
        val camera=j.str("camera")
        require(quick.size==4 && quick.distinct().size==4 && quicks.containsAll(quick) && order.isNotEmpty() &&
            order.distinct().size==order.size && sections.containsAll(order)&&camera in defaultShots&&studio in mapNames&&accent in studioAccents)
        return applyWheel(j.optJSONObject("wheel"),l,options).copy(paint=color("paint"),seats=color("interior"),accent=accent,rims=color("rims"),
            calipers=if(j.has("calipers"))color("calipers") else "",
            studio=studio,satin=j.getBoolean("satin"),spoiler=j.getBoolean("carbon"),trim=j.getBoolean("trim"),tinted=j.getBoolean("tinted"),
            lights=j.getBoolean("lamps"),fx=j.getBoolean("air"),night=j.getBoolean("nightMode"),preferred=camera,quick=quick,order=order,follow=false)
    }
}
