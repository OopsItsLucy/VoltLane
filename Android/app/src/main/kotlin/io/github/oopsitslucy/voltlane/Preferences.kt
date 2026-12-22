package io.github.oopsitslucy.voltlane

import org.json.*
import java.util.Base64
import java.util.Locale
import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import org.bouncycastle.crypto.generators.HKDFBytesGenerator
import org.bouncycastle.crypto.params.HKDFParameters
import org.bouncycastle.crypto.digests.SHA256Digest

class PeerSecret(val key:ByteArray,val service:String){
    companion object{
        fun from(material:ByteArray,vin:String):PeerSecret{
            require(material.size==32 && material.any{it.toInt()!=0} && (vin=="demo"||VehicleCodec.validVin(vin)))
            val profile=if(vin=="demo")"demo" else Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-256").digest(("tesla/"+vin).toByteArray()))
            val hkdf=HKDFBytesGenerator(SHA256Digest())
            hkdf.init(HKDFParameters(material,"voltlane.settings.v1".toByteArray(),profile.toByteArray()))
            val k=ByteArray(32)
            hkdf.generateBytes(k,0,k.size)
            val h=Mac.getInstance("HmacSHA256")
            h.init(SecretKeySpec(k,"HmacSHA256"))
            return PeerSecret(k,"VL-"+h.doFinal("bonjour".toByteArray()).take(12).joinToString(""){String.format(Locale.ROOT,"%02x",it.toInt() and 255)})
        }
    }
}

/** A closed set of versioned appearance preferences. It deliberately has no
 * fields for permissions, notifications, Bluetooth, Tesla, reports or plans. */
data class Preferences(val look:Look,val shelf:JSONObject=JSONObject())
class PreferenceWire(val rims:List<Rim>){
    private val extras=setOf("glass","wheelModel","plateStyle","bodyStyle","calipers")
    private val base=Base64.getEncoder()
    private val decoder=Base64.getDecoder()
    private fun quote(s:String):String {
        val dst=StringBuilder("\"")
        for(ch in s)when(ch){
            '/','"','\\'->dst.append('\\').append(ch)
            '\n'->dst.append("\\n");'\r'->dst.append("\\r");'\t'->dst.append("\\t")
            else->{require(!ch.isISOControl());dst.append(ch)}
        }
        return dst.append('"').toString()
    }
    private fun canonical(v:Any):String=when(v){
        is JSONObject->v.keys().asSequence().toList().sorted().joinToString(",","{","}"){quote(it)+":"+canonical(v.get(it))}
        is JSONArray->(0 until v.length()).joinToString(",","[","]"){canonical(v.get(it))}
        is Number->JSONObject.numberToString(v)
        is String->quote(v)
        is Boolean->v.toString()
        else->error("Unsupported field")
    }
    private fun entry(l:Look,shelf:JSONObject):Map<String,Any> {
        val plate=mapJson("theme" to l.plateMode,"compact" to l.compact,"tag" to l.plateTag.takeIf{it in tags}.orEmpty().ifEmpty{"D"},
            "customInk" to l.ink.takeIf{it in DesignCodec.plateInks},"background" to l.fill.takeIf{it in DesignCodec.platePaints},
            "image" to l.pixels.takeIf{l.plateMode=="picture"},"shadow" to if(l.shadow)l.shade else 0)
        val shell=mapJson("selection" to mapJson("series" to l.series,"edition" to l.edition),
            "lip" to l.spoiler,"blackTrim" to l.trim,"earlyConsole" to l.earlyConsole,"winter" to when(l.winter){"on"->"preview";"off"->"off";else->"vehicle"})
        val values=linkedMapOf<String,Any>("language" to l.language.ifEmpty{"system"},"glass" to l.glass,"wheelModel" to DesignCodec.wheel(l,rims),
            "plateStyle" to plate,"bodyStyle" to shell,"accent" to l.accent.takeIf{it in studioAccents}.orEmpty().ifBlank{studioAccents.first()},
            "paint" to l.paint,"wheels" to l.rims,"calipers" to l.calipers,"seats" to l.seats,"studio" to l.studio,
            "satin" to l.satin,"spoiler" to l.spoiler,"trim" to l.trim,"tinted" to l.tinted,
            "lamps" to l.lights,"air" to l.fx,"night" to l.night,"markers" to l.markers,"reduce" to l.reduce,
            "feedback" to l.feedback,"distanceFirst" to !l.batteryFirst,"camera" to l.preferred,
            "shortcuts" to JSONArray(l.quick),"overview" to JSONArray(l.order),"rate" to l.rate,"goal" to l.goal,
            "name" to l.nick.filterNot{it.isISOControl()}.take(24),"plate" to l.plate.uppercase(Locale.ROOT).filter{it in 'A'..'Z'||it in '0'..'9'||it in " -"
                || it.code in 192..214 || it.code in 216..222 || it.code in 256..383}.take(10))
        slots.forEach{key->values[key]=mapJson("preset" to shelf.optJSONObject(key))}
        return values
    }
    private val defaults by lazy{entry(Look(),JSONObject()).mapValues{canonical(it.value)}}
    class Value(val raw:String,val tick:Long,val phone:Boolean) {
        fun betterThan(o:Value):Boolean {
            if(tick!=o.tick)return tick>o.tick
            if(phone!=o.phone)return phone
            val l=raw.toByteArray();val r=o.raw.toByteArray()
            for(i in 0 until minOf(l.size,r.size))if(l[i]!=r[i])return (l[i].toInt() and 255)>(r[i].toInt() and 255)
            return l.size>r.size
        }
    }
    fun capture(p:Preferences,last:Map<String,Value>,phone:Boolean,now:Long,prior:Preferences?=null):Map<String,Value>{
        val before=prior?.let{entry(it.look,it.shelf)}
        return entry(p.look,p.shelf).mapValues{(k,v)->
            val old=last[k]
            val raw=canonical(v)
            if(old!=null && (old.raw==raw || before?.get(k)?.let(::canonical)==raw))old else
                Value(raw,if(old==null){if(raw==defaults[k])0 else 1}else maxOf(old.tick+1,now),phone)
        }
    }
    fun merge(local:Map<String,Value>,remote:Map<String,Value>):Map<String,Value>{
        require(local.keys==defaults.keys&&remote.keys==defaults.keys)
        return local.mapValues{(k,v)->val other=remote.getValue(k);if(other.betterThan(v))other else v}
    }
    fun encode(values:Map<String,Value>):ByteArray{
        require(values.keys==defaults.keys)
        val items=JSONObject()
        val message=mapJson("version" to 1,"items" to items)
        values.forEach{(k,v)->
            val bytes=v.raw.toByteArray()
            require(bytes.size<(if(k=="plateStyle")12288 else 4096))
            (if(k in extras)message else items).put(k,mapJson("tick" to v.tick,"origin" to if(v.phone)"phone" else "mac",
                "value" to base.encodeToString(bytes)))
        }
        return canonical(message).toByteArray().also{require(it.size in 1..32768)}
    }
    fun decode(data:ByteArray,now:Long):Map<String,Value>{
        require(data.size in 1..32768)
        val msg=JSONObject(String(data,Charsets.UTF_8))
        val items=msg.getJSONObject("items")
        require(msg.getInt("version")==1 && msg.keys().asSequence().toSet()+"calipers"==extras+setOf("version","items"))
        require(items.keys().asSequence().toSet()==defaults.keys-extras)
        return defaults.mapValues{(k,_)->
            if(k=="calipers" && !msg.has(k))return@mapValues Value(defaults.getValue(k),0,false)
            val v=(if(k in extras)msg else items).getJSONObject(k)
            val origin=v.getString("origin")
            val tick=v.getLong("tick")
            require(origin in setOf("mac","phone") && tick in 0..now+300000)
            val b=decoder.decode(v.getString("value"))
            require(b.isNotEmpty() && b.size<(if(k=="plateStyle")12288 else 4096))
            val raw=String(b,Charsets.UTF_8)
            val obj=JSONTokener(raw).nextValue()
            require(canonical(obj)==raw)
            Value(raw,tick,origin=="phone")
        }
    }
    fun apply(values:Map<String,Value>,old:Look):Preferences{
        require(values.keys==defaults.keys)
        val fields=JSONObject()
        values.forEach{(k,v)->fields.put(k,JSONTokener(v.raw).nextValue())}
        return with(fields){
            val p=getJSONObject("plateStyle")
            val theme=p.str("theme")
            val cols=platePalette.getValue(theme)
            val compact=p.getBoolean("compact")
            val pixels=p.str("image")
            require((theme=="picture"&&validPlate(pixels,compact)) || (theme!="picture"&&pixels.isEmpty()))
            val shadow=p.getInt("shadow").also{require(it in 0..85)}
            val t=p.str("tag").also{require(it in tags)}
            val ink=p.str("customInk").ifBlank{cols.first}.also{require(it==cols.first || it in DesignCodec.plateInks)}
            val fill=p.str("background").ifBlank{cols.second}.also{require(it==cols.second || it in DesignCodec.platePaints)}
            val body=getJSONObject("bodyStyle")
            val selected=body.optJSONObject("selection")
            val m=if(selected==null)old.model else models.first{it.id==selected.getString("series")}
            val edition=if(selected==null)old.edition else selected.getString("edition").also{require(it in m.variants)}
            val quick=getJSONArray("shortcuts").texts()
            val order=getJSONArray("overview").texts()
            require(quick.size==4 && quick.distinct().size==4 && quicks.containsAll(quick)&&order.isNotEmpty()&&sections.containsAll(order)&&order.size==order.distinct().size)
            val lang=getString("language").also{require(it=="system"||it in LANGUAGES)}
            val plate=getString("plate").also{require(it.length<=10&&it.none(Char::isISOControl))}
            val name=getString("name").also{require(it.length<=48&&it.none(Char::isISOControl))}
            fun color(k:String)=getString(k).also{require(it.matches(paintRE))}
            val l=DesignCodec.applyWheel(getJSONObject("wheelModel"),old,rims).copy(language=lang.takeUnless{it=="system"}.orEmpty(),
                glass=getInt("glass").also{require(it in 0..100)},series=m.id,edition=edition,
                accent=getString("accent").also{require(it in studioAccents)},paint=color("paint"),rims=color("wheels"),
                calipers=getString("calipers").also{require(it.isEmpty()||it.matches(paintRE))},seats=color("seats"),
                studio=getString("studio").also{require(it in mapNames)},satin=getBoolean("satin"),spoiler=getBoolean("spoiler"),
                trim=getBoolean("trim"),tinted=getBoolean("tinted"),lights=getBoolean("lamps"),fx=getBoolean("air"),night=getBoolean("night"),
                markers=getBoolean("markers"),reduce=getBoolean("reduce"),feedback=getBoolean("feedback"),batteryFirst=!getBoolean("distanceFirst"),
                preferred=getString("camera").also{require(it in defaultShots)},quick=quick,order=order,
                rate=getDouble("rate").also{require(it in 0.0..2.0)},goal=getInt("goal").also{require(it in 1000..120000)},nick=name,plate=plate,
                plateMode=theme,ink=ink,fill=fill,plateTag=t,pixels=pixels,compact=compact,shade=shadow,shadow=shadow>0,
                earlyConsole=body.opt("earlyConsole") as? Boolean,
                winter=when(body.str("winter")){"preview"->"on";"off"->"off";else->"auto"})
            val shelf=JSONObject()
            slots.forEach{k->
                getJSONObject(k).optJSONObject("preset")?.let{design->
                    val parsed=DesignCodec.load(design,old,rims)
                    shelf.put(k,DesignCodec.export(parsed,rims))
                }
            }
            Preferences(l,shelf)
        }
    }
}
