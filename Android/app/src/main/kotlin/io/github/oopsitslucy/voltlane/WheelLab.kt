package io.github.oopsitslucy.voltlane

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.content.Context
import android.net.Uri
import androidx.exifinterface.media.ExifInterface
import java.io.ByteArrayOutputStream
import kotlin.math.*
import org.json.*

fun loadPhoto(ctx:Context,uri:Uri):Bitmap {
    require(uri.scheme=="content")
    val bytes=checkNotNull(ctx.contentResolver.openInputStream(uri)).buffered().use { input->
        val out=ByteArrayOutputStream()
        val tmp=ByteArray(32768)
        while(true){
            val n=input.read(tmp);if(n<1)break
            require(out.size()+n<=45000000);out.write(tmp,0,n)
        }
        out.toByteArray()
    }
    val exif=runCatching{ExifInterface(bytes.inputStream())}.getOrNull()
    val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
    require(opts.outWidth in 64..20000 && opts.outHeight in 40..20000 && opts.outWidth.toLong()*opts.outHeight<120000000L)
    opts.inJustDecodeBounds=false
    while(max(opts.outWidth,opts.outHeight)/opts.inSampleSize>1900)opts.inSampleSize*=2
    val b=checkNotNull(BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts))
    val matrix=Matrix().apply{
        if(exif?.isFlipped==true)postScale(-1f,1f)
        if(exif!=null)postRotate(exif.rotationDegrees.toFloat())
    }
    return Bitmap.createBitmap(b,0,0,b.width,b.height,matrix,true)
}
fun validPlate(base64:String,compact:Boolean):Boolean=runCatching{
    require(base64.length in 80..9600)
    val b=base64.b64decode()
    require(b.size<=7168)
    val o=BitmapFactory.Options().apply{inJustDecodeBounds=true}
    BitmapFactory.decodeByteArray(b,0,b.size,o)
    o.outMimeType=="image/jpeg" && o.outWidth==(if(compact)320 else 504) && o.outHeight==(if(compact)160 else 90)
}.getOrDefault(false)
data class Fit(val x:Float=.5f,val y:Float=.5f,val radius:Float=.38f,val aspect:Float=1f)
fun plateCrop(b:Bitmap,compact:Boolean,zoom:Float,x:Float,y:Float):android.graphics.RectF {
    val ratio=if(compact)2f else 5.6f
    val w=min(b.width.toFloat(),b.height*ratio)/zoom.coerceAtLeast(1f)
    val h=w/ratio
    val left=(b.width-w).coerceAtLeast(0f)*x.coerceIn(0f,1f)
    val top=(b.height-h).coerceAtLeast(0f)*y.coerceIn(0f,1f)
    return android.graphics.RectF(left,top,left+w,top+h)
}
fun makePlate(b:Bitmap,compact:Boolean,zoom:Float,x:Float,y:Float):String{
    val w=if(compact)320 else 504; val h=if(compact)160 else 90
    val out=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888)
    val src=android.graphics.Rect()
    plateCrop(b,compact,zoom,x,y).round(src)
    android.graphics.Canvas(out).drawBitmap(b,src,android.graphics.Rect(0,0,w,h),android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
    for(q in listOf(91,83,70,59,48,38,25,16,10)){
        val stream=ByteArrayOutputStream()
        if(out.compress(Bitmap.CompressFormat.JPEG,q,stream) && stream.size()<=7168)return stream.toByteArray().b64()
    }
    error("plate")
}

// Radial spoke sampling. Each row represents a cross-section through a cast 3D spoke.
// Only normalized geometry leaves this module. The original photograph stays in memory.
object WheelLab{
    data class Analysis(val n:Int,val phi:Double,val width:Double,val curve:Double,val confidence:Double,val tint:String)
    fun edge(b:Bitmap):Fit{
        val longest=max(b.width,b.height)
        val f=min(1f,520f/longest)
        val bmp=Bitmap.createScaledBitmap(b,(b.width*f).toInt().coerceAtLeast(1),(b.height*f).toInt().coerceAtLeast(1),true)
        val w=bmp.width;val h=bmp.height
        val px=IntArray(w*h);bmp.getPixels(px,0,w,0,0,w,h)
        fun lum(x:Int,y:Int):Int{
            val p=px[y*w+x];return ((p shr 16 and 255)*3+(p shr 8 and 255)*6+(p and 255))/10
        }
        val span=min(w,h);if(span<120)return Fit()
        val dx=DoubleArray(54){cos(it*2*PI/54)}
        val dy=DoubleArray(54){sin(it*2*PI/54)}
        var high=-1e9
        var bx=w/2;var by=h/2;var br=(.37*span).roundToInt()
        fun test(cx:Int,cy:Int,r:Int){
            if(cx-r<4 || cy-r<4 || cx+r>=w-4 || cy+r>=h-4)return
            var sum=0.0;var good=0
            for(i in dx.indices){
                val d1=lum(cx+((r-2)*dx[i]).roundToInt(),cy+((r-2)*dy[i]).roundToInt())
                val d2=lum(cx+((r+2)*dx[i]).roundToInt(),cy+((r+2)*dy[i]).roundToInt())
                if(abs(d1-d2)>14)good++
                sum+=min(abs(d1-d2),65) + if(d2<80)6.0 else -6.0
            }
            val score=sum+good*18-abs(r-span*.36)*1.5-abs(cy-h*.51)*1.5-abs(cx-w*.5)*1.5
            if(score>high){high=score;bx=cx;by=cy;br=r}
        }
        val step=max(2,span/85)
        for(x in (w*.33).toInt()..(w*.67).toInt() step step)
            for(y in (h*.28).toInt()..(h*.72).toInt() step step)
                for(r in (span*.2).toInt()..(span*.465).toInt() step step) test(x,y,r)
        val ax=bx;val ay=by;val ar=br
        for(x in ax-step..ax+step)for(y in ay-step..ay+step)for(r in ar-step..ar+step)test(x,y,r)
        return Fit(bx.toFloat()/w,by.toFloat()/h,br.toFloat()/span)
    }
    fun analyze(b:Bitmap,fit:Fit):Analysis{
        val size=360
        val rad=min(b.width,b.height)*fit.radius
        val data=Array(12){i->DoubleArray(size){j->
            val r=rad*(.34+.048*i)
            val a=j*2*PI/size
            val x=(fit.x*b.width+sin(a)*r*fit.aspect).roundToInt().coerceIn(0,b.width-1)
            val y=(fit.y*b.height-cos(a)*r).roundToInt().coerceIn(0,b.height-1)
            val p=b.getPixel(x,y)
            ((p shr 16 and 255)*.28+(p shr 8 and 255)*.61+(p and 255)*.11)
        }}
        fun coeff(row:DoubleArray,n:Int):Pair<Double,Double>{
            var x=0.0;var y=0.0
            for(i in row.indices){
                val d=2*PI*i*n/size
                x+=cos(d)*row[i];y+=sin(d)*row[i]
            }
            return hypot(x,y)/size to atan2(y,x)/n
        }
        val scores=(3..24).map{n-> n to data.map{coeff(it,n).first}.sorted().subList(2,10).average()}.sortedByDescending{it.second}
        val (n,amp)=scores.first()
        val pitch=PI*2/n
        val ref=coeff(data[6],n).second
        val phases=data.map{r->val raw=coeff(r,n).second;raw+round((ref-raw)/pitch)*pitch}
        val curve=(phases.takeLast(4).average()-phases.take(4).average()).coerceIn(-pitch*.42,pitch*.42)
        val signals=data.flatMap{it.asList()}.sorted()
        val bright=signals[(signals.size*.79).toInt()].coerceIn(54.0,198.0)
        val tint=bright.roundToInt().toString(16).padStart(2,'0').repeat(3).uppercase()
        val ratio=data.map{r->val lim=r.average();r.count{it>=lim}/size.toDouble()}.average()
        val confidence=min(amp/10,amp/(scores[1].second+.2)/2.0).coerceIn(0.0,1.0)
        return Analysis(n,phases.average(),ratio.coerceIn(.18,.69),curve,confidence,tint)
    }
    fun shape(n:Int,phase:Double,breadth:Double,bend:Double,inches:Int,depth:Int,flat:Boolean,silver:Boolean):String{
        val pitch=2*PI/n
        val rows=JSONArray()
        repeat(18){j->
            val t=j/17.0;val r=.208+.774*t
            val half=if(flat)min(.42*pitch,breadth*.5*pitch*(.40+.28*t)/r)else pitch*breadth*(.68-.45*t+.29*t*t)
            rows.put(JSONArray(listOf((r*1000).roundToInt(),((phase+if(flat)0.0 else (t-.5)*bend)*1000).roundToInt().coerceIn(-13000,13000),
                ((half+.018*(1-t).pow(10))*1000).roundToInt().coerceIn(8,min(1048,(PI/n*990).toInt())))))
        }
        return mapJson("size" to inches,"depth" to depth,"straight" to flat,"silverBrake" to silver,"studs" to true,
            "shell" to false,"covered" to false,"bands" to JSONArray().put(mapJson("n" to n,"finish" to 0,"z" to 0,
            "lean" to if(bend<0)-4 else 4,"rows" to rows))).toString()
    }
    fun valid(text:String):Boolean=runCatching{
        require(text.length in 10..9600)
        val o=JSONObject(text)
        require(o.getInt("size") in 18..22 && o.getInt("depth") in 0..100)
        val a=o.getJSONArray("bands");require(a.length() in 1..5)
        var total=0
        repeat(a.length()){
            val b=a.getJSONObject(it);val n=b.getInt("n")
            require(n in 3..24 && b.getInt("finish") in 0..1 && b.getInt("lean") in -12..12 && b.getInt("z") in -10..5)
            val rows=b.getJSONArray("rows");require(rows.length()==18)
            total+=n
            var last=0
            repeat(18){i->
                val row=rows.getJSONArray(i)
                require(row.getInt(0) in (last+1)..1000 && row.getInt(1) in -13000..13000 && row.getInt(2) in 1..1048)
                last=row.getInt(0)
            }
        }
        total<=48
    }.getOrDefault(false)
}
