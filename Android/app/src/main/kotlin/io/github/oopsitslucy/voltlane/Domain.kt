package io.github.oopsitslucy.voltlane

import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.*
import org.json.JSONArray
import org.json.JSONObject

fun timeMs() = System.currentTimeMillis()
fun arc(n:Number?,digits:Int=1):String {
    val x=n?.toDouble()?.takeIf{it.isFinite()} ?: return "–"
    return if (abs(x-x.roundToInt())<.05 || digits==0) x.roundToInt().toString()
    else String.format(Locale.getDefault(),"%.${digits}f",x)
}
fun hours(min:Int):String = "%02d:%02d".format(Locale.ROOT, (min/60)%24,min%60)
fun clock(millis:Long,seconds:Boolean=false):String = if(millis<=0L) "–" else Instant.ofEpochMilli(millis)
    .atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern(if(seconds) "HH:mm:ss" else "HH:mm"))
fun <T> JSONArray.list(f:(JSONObject)->T?):List<T> = (0 until length()).mapNotNull{optJSONObject(it)?.let(f)}
fun JSONObject.dec(k:String):Double? = if(isNull(k)) null else optDouble(k).takeIf{it.isFinite()}
fun JSONObject.flag(k:String):Boolean? = when(val v=opt(k)){is Boolean->v; is Number->v.toInt()!=0; else->null}
fun JSONObject.str(k:String) = if (isNull(k)) "" else optString(k).trim()
fun JSONObject.putIf(k:String,v:Any?):JSONObject {if(v!=null && v!=JSONObject.NULL) put(k,v);return this}
fun mapJson(vararg pairs:Pair<String,Any?>)=JSONObject().also { obj->pairs.forEach{(k,v)->obj.putIf(k,v)} }
fun json(s:String?)=runCatching{JSONObject(s?:"{}")}.getOrElse{JSONObject()}
fun JSONArray?.texts()=this?.let { a ->(0 until a.length()).map{a.optString(it)} }.orEmpty()
val LANGUAGES=mapOf("de" to "Deutsch","en" to "English","es" to "Español","fr" to "Français","it" to "Italiano","nl" to "Nederlands","pt" to "Português")

enum class Page { CAR, DOORS, CLIMATE, ENERGY, PLANS, MORE, STUDIO, TRAVEL, MEDIA, SECURITY, SOFTWARE, CONNECTIONS, DISPLAY, DIAGNOSTICS, SETUP, RADIO, SYNC, CREDITS, LOCATION, WHEEL, PLATE, ABOUT }
enum class RadioField { MOTION, DOORS, ENERGY, CABIN, MEDIA }
enum class Source { DEMO, EMPTY, CACHE, CLOUD, BLUETOOTH, REPORT }
enum class Route { DEMO, FLEET, LOCAL, REPORT, PREVIEW }
enum class Panel { NONE, CAMERAS, CHOOSE_BODY, EDIT_PLAN, ACTIONS, DIAG_PREVIEW, LANGUAGE, OUTBOUND, OFFLINE, SETTINGS, VEHICLES, IMPORT, CREDENTIALS, STUDIO_COLORS }
enum class Link { OFF, PERMISSION, SEARCH, CONNECT, VERIFY, APPROVE, READY, SLEEP, LOST, REJECTED, NOKEY, ADDED, UNSUPPORTED }
enum class Priority { NONE, WARNING, AUTH }
data class Model(val id:String,val family:String,val title:String,val base:String,val sport:String="standard",val edition:String="performance"){
    val variants get()=if(edition=="") listOf("base") else listOf("base",edition)
    val lip get()=id !in listOf("truck","classicX","refreshX")
    fun wheel(ed:String)=if(ed=="base") base else sport
}
val models=listOf(
    Model("classic3","Model 3","2017–2023","aeroCover","stiletto20"),
    Model("highland","Model 3","Highland","photonCover","warp20"),
    Model("originalY","Model Y","2020–2025","geminiCover","uberturbine"),
    Model("juniper","Model Y","Juniper · Premium","geminiDark","warpAero"),
    Model("standardY","Model Y","Juniper · Standard","aeroRefresh",edition=""),
    Model("longY","Model Y","Juniper · L","geminiDark",edition=""),
    Model("noseS","Model S","2012–2016","turbine13","turbine13"),
    Model("classicS","Model S","2016–2020","turbine13","turbine13"),
    Model("refreshS","Model S","2021+","novaDark","turbine13","plaid"),
    Model("classicX","Model X","2015–2020","turbine13","turbine13"),
    Model("refreshX","Model X","2021+","novaDark","turbine13","plaid"),
    Model("truck","Cybertruck","","prismataCover","prismataCover","beast"))
fun modelOf(id:String)=models.find{it.id==id}?:models.first()
val mapNames=mapOf("ice" to "Ice","graphite" to "Graphite","dusk" to "Dusk","midnight" to "Midnight","aurora" to "Aurora")
val defaultShots=listOf("studio","front","side","rear","top","port")
val studioAccents=listOf("78E7CD","7CB8FF","C5A3FF","FF9EBB","FFC075","F1F4FA")
val tags=listOf("D","A","B","BG","CY","CZ","DK","E","EST","F","FIN","GR","H","HR","I","IRL","L","LT","LV","M","NL","P","PL","RO","S","SK","SLO")
val platePalette=mapOf("graphite" to ("F7FBFF" to "15212D"),"europe" to ("17202B" to "F4F7FA"),"midnight" to ("FFD478" to "101218"),"coast" to ("20264F" to "FFF4D9"),"aurora" to ("E0FFF9" to "125463"),"picture" to ("FFFFFF" to "242A3B"))
val quicks=listOf("lock","climate","charge","trunk","frunk","sentry","flash","defrost","windows","media","planner","tires","journeys")
val sections=listOf("charge","planner","climate","journeys","software","links")
val seatOps=listOf("seatLeft","seatRight","rearLeft","rearCenter","rearRight")
val doorKeys=listOf("doorFL","doorFR","doorRL","doorRR")
val pressureKeys=listOf("fl","fr","rl","rr")
val palette=listOf("EFF3FC","14171F","505760","87919D","A41926","BE152B","243B75","1E5675","428478","2B4743","ECD4B3","BB765A","675387","F3ABC7","FAC94E","FF7433")
val paintRE=Regex("^[A-Fa-f0-9]{6}$")
fun safeHex(s:String,other:String)=s.takeIf(paintRE::matches)?.uppercase(Locale.ROOT)?:other
data class Rim(val id:String,val title:String,val tint:String,val form:String)
data class Look(
    val series:String="classic3",val edition:String="base",val paint:String="EFF3FC",
    val rims:String="9399A1",val seats:String="E1E0DB",val wheel:String="standard",val photoWheel:String="",
    val studio:String="ice",val satin:Boolean=false,val trim:Boolean=false,val spoiler:Boolean=false,
    val tinted:Boolean=false,val reduce:Boolean=false,val lights:Boolean=false,val fx:Boolean=true,val markers:Boolean=false,
    val plate:String="VOLTLANE",val plateMode:String="graphite",val plateTag:String="D",val ink:String="F7FBFF",val fill:String="15212D",
    val compact:Boolean=false,val shadow:Boolean=true,val pixels:String="",val winter:String="auto",val accent:String="78E7CD",
    val glass:Int=64,val nick:String="",val quick:List<String> = quicks.take(4), val order:List<String> = sections,
    val language:String="",val miles:Boolean=false,val fahrenheit:Boolean=false,val right:Boolean=false,
    val follow:Boolean=false,val batteryFirst:Boolean=true,val hiddenPlate:Boolean=false,val motionHome:Boolean=true,
    val preferred:String="studio",val night:Boolean=false,val feedback:Boolean=true,val rate:Double=.32,val goal:Int=16000,val shade:Int=36
) {
    val model get()=modelOf(series)
    val lip get()= model.lip && (spoiler || edition=="performance" || edition=="plaid")
    fun asJson()= mapJson("series" to series,"edition" to edition,"paint" to paint,"rims" to rims,"seats" to seats,
        "wheel" to wheel,"photoWheel" to photoWheel,"studio" to studio,"satin" to satin,"trim" to trim,"spoiler" to spoiler,
        "tinted" to tinted,"reduce" to reduce,"lights" to lights,"fx" to fx,"markers" to markers,"plate" to plate,
        "plateMode" to plateMode,"plateTag" to plateTag,"ink" to ink,"fill" to fill,"compact" to compact,
        "shadow" to shadow,"pixels" to pixels,"winter" to winter,"accent" to accent,"glass" to glass,"nick" to nick,
        "quick" to JSONArray(quick),"order" to JSONArray(order),"language" to language,"miles" to miles,
        "fahrenheit" to fahrenheit,"right" to right,"follow" to follow,"batteryFirst" to batteryFirst,"hiddenPlate" to hiddenPlate,"motionHome" to motionHome,
        "preferred" to preferred,"night" to night,"feedback" to feedback,"rate" to rate,"goal" to goal,"shade" to shade)
    fun plateData(hide:Boolean=false)=mapJson("theme" to if(hide)"graphite" else plateMode,"compact" to compact,"tag" to if(hide)"" else plateTag,
        "ink" to "#$ink","fill" to "#$fill","shadow" to if(shadow)shade else 0,"pixels" to if(plateMode=="picture"&&!hide)pixels else null)
    fun choose(m:Model,ed:String):Look {
        val e=ed.takeIf{it in m.variants}?:"base"
        return copy(series=m.id,edition=e,wheel=m.wheel(e),spoiler=false,trim=m.id !in listOf("classic3","noseS","classicS","classicX"),
            rims=if(e=="base") "999EA6" else "494D57",follow=false)
    }
    companion object {
        fun read(v:JSONObject):Look=with(v){
            val def=Look()
            val m=modelOf(str("series"))
            fun hex(k:String,f:String)=safeHex(str(k),f)
            val q=optJSONArray("quick").texts().distinct().filter{it in quicks}
            val o=optJSONArray("order").texts().distinct().filter{it in sections}
            val p=str("pixels").takeIf{it.length<=11000 && it.matches(Regex("^[0-9a-zA-Z+/=]*$"))}.orEmpty()
            Look(m.id,str("edition").takeIf{it in m.variants}?:"base",hex("paint",def.paint),hex("rims",def.rims),hex("seats",def.seats),
                optString("wheel","standard").take(22),str("photoWheel").take(16384),str("studio").takeIf{it in mapNames}?:"ice",
                optBoolean("satin"),optBoolean("trim"),optBoolean("spoiler"),optBoolean("tinted"),optBoolean("reduce"),
                optBoolean("lights"),optBoolean("fx",true),optBoolean("markers"),optString("plate",def.plate).take(10),
                str("plateMode").takeIf{it in platePalette && (it!="picture" || p.isNotEmpty())}?:"graphite",
                optString("plateTag","D").take(3),hex("ink",def.ink),hex("fill",def.fill),optBoolean("compact"),optBoolean("shadow",true),p,
                str("winter").takeIf{it in listOf("auto","on","off")}?:"auto",hex("accent",def.accent),optInt("glass",64).coerceIn(0,100),
                str("nick").take(28),q.takeIf{it.size==4}?:def.quick,o.takeIf{it.isNotEmpty()}?:def.order,
                str("language").takeIf{it in LANGUAGES}.orEmpty(),optBoolean("miles"),optBoolean("fahrenheit"),optBoolean("right"),
                optBoolean("follow"),optBoolean("batteryFirst",true),optBoolean("hiddenPlate"),optBoolean("motionHome",true),
                str("preferred").takeIf{it in defaultShots}?:"studio",optBoolean("night"),optBoolean("feedback",true),
                dec("rate")?.takeIf{it in 0.0..2.0}?:.32,optInt("goal",16000).coerceIn(1000,120000),optInt("shade",36).coerceIn(0,85))
        }
    }
}

data class Plan(
    val id:Long=0,val charge:Boolean=false,val mask:Int=62,val start:Int=-1,val end:Int=450,
    val once:Boolean=false,val enabled:Boolean=true,val location:String="",val lat:Double?=null,val lon:Double?=null,
    val temperature:Double?=null,val reminder:Boolean=false,val local:Boolean=true
) {
    val valid get()=id in 0..9007199254740991L && mask in 1..127 && (!once||mask.countOneBits()==1) && start in -1..1439 && end in -1..1439 &&
        (if(charge) start!=end else end>=0 && start<0) &&
        (temperature==null || temperature in 15.0..28.0) && location.length<=40 && location.toByteArray().size<=120 && location.none{it.isISOControl()}
    fun matches(other:Plan)=id==other.id && charge==other.charge && mask==other.mask && start==other.start &&
        end==other.end && once==other.once && enabled==other.enabled && location==other.location &&
        hasPoint && other.hasPoint && abs(lat!!-other.lat!!)<.00003 && abs(lon!!-other.lon!!)<.00003
    val hasPoint get()=lat!=null && lon!=null && lat in -90.0..90.0 && lon in -180.0..180.0
    fun asJson()=mapJson("id" to id,"charge" to charge,"mask" to mask,"start" to start,"end" to end,"once" to once,"enabled" to enabled,
        "location" to location,"lat" to lat,"lon" to lon,"temperature" to temperature,"reminder" to reminder,"local" to local)
    fun next(now:LocalDateTime=LocalDateTime.now()):LocalDateTime? {
        if(!enabled || !valid)return null
        val mm=if(charge && start>=0) start else end
        return (0..7).map {now.toLocalDate().plusDays(it.toLong()).atStartOfDay().plusMinutes(mm.toLong())}
            .firstOrNull{it>now && mask and (1 shl (it.dayOfWeek.value%7))!=0 }
    }
    companion object {
        fun read(j:JSONObject)=with(j){Plan(optLong("id"),optBoolean("charge"),optInt("mask"),optInt("start",-1),
            optInt("end",-1),optBoolean("once"),optBoolean("enabled"),str("location"),dec("lat"),dec("lon"),dec("temperature"),optBoolean("reminder"),optBoolean("local",true))}.takeIf{it.valid}
    }
}
data class TripDay(val day:LocalDate,val km:Double)
data class Install(val date:String,val version:String,val fsd:String="")
data class Report(val odometer:Double?=null,val year:Double?=null,val forecast:Double?=null,val days:List<TripDay> = emptyList(),
    val firmware:String="",val fsd:String="",val releases:List<Install> = emptyList(),val observed:Long=0)
data class Update(val state:String="",val version:String="",val download:Int?=null,val install:Int?=null,val duration:Int?=null,val stamp:Long=0) {
    val ready get()=state=="available"
    val active get()=state in setOf("available","downloading","downloading_wifi_wait","scheduled","installing","downloading_unknown","downloading_slow")
}
data class Reading(
 val source:Source=Source.EMPTY,val name:String="",val model:String="",val status:String="",val timestamp:Long=0,val verified:Long=0,
 val battery:Double?=null,val range:Double?=null,val charging:Boolean?=null,val plugged:Boolean?=null,val limit:Int?=null,
 val power:Double?=null,val amp:Int?=null,val ampMax:Int?=null,val current:Double?=null,val volts:Double?=null,val added:Double?=null,
 val rate:Double?=null,val eta:Long?=null,val port:Boolean?=null,
 val locked:Boolean?=null,val sentry:Boolean?=null,val trunk:Boolean?=null,val frunk:Boolean?=null,
 val doors:List<Boolean?> = List(4){null},val windows:List<Boolean?> = List(4){null},
 val climate:Boolean?=null,val inside:Double?=null,val outside:Double?=null,val left:Double?=null,val right:Double?=null,
 val defrost:Boolean?=null,val wheel:Boolean?=null,val heat:List<Int?> = List(5){null},val autoL:Boolean?=null,val autoR:Boolean?=null,
 val keeper:Int?=null,val overheat:Int?=null,val pressures:List<Double?> = List(4){null},val warn:List<Boolean> = List(4){false},
 val odometer:Double?=null,val speed:Double?=null,val gear:String="",val movementAt:Long=0,val occupied:Boolean?=null,
 val latitude:Double?=null,val longitude:Double?=null,val destination:String="",val distance:Double?=null,val arrival:Long?=null,
 val song:String="",val artist:String="",val playing:Boolean?=null,val volume:Double?=null,
 val version:String="",val update:Update=Update(),val santa:Boolean=false,val plans:List<Plan> = emptyList(),
 val localFields:Set<RadioField> = emptySet(),
 val planKinds:Set<Boolean> = emptySet(),val planLimits:Map<Boolean,Int> = emptyMap(),
 val planAt:Long=0,val chargeAt:Long=0,val climateAt:Long=0,val bodyAt:Long=0,val appearance:AutoLook?=null,
 val mediaAt:Long=0,val tiresAt:Long=0,val locationAt:Long=0,val chargeState:String="",val maxVol:Double?=null
) {
    val demo get()=source==Source.DEMO
    val active get()=source==Source.CLOUD || source==Source.BLUETOOTH
    val moving get()=gear in listOf("D","R","N") || abs(speed?:0.0)>0.1
    val anyWindow get()=when{windows.any{it==true}->true;windows.all{it==false}->false;else->null}
    val anyDoor get()=doors.any{it==true}
    fun motionFresh(now:Long)=now-movementAt in -1000L..(if(source==Source.BLUETOOTH) 4300L else 33500L) && (demo || active) && (source!=Source.BLUETOOTH || RadioField.MOTION in localFields)
    fun readyToAct(now:Long)=demo || (active && status=="online" && now-verified in 0..40000L)
}
data class AutoLook(val series:String="",val edition:String="",val paint:String="",val wheel:String="",val spoiler:Boolean?=null,val trim:Boolean?=null,val seats:String="")
data class Job(val op:String,val a:Double=0.0,val b:Double=0.0,val plan:Plan?=null,val version:String="",val cause:String="") {
    val priority get()=when(op){
        "scheduleFirmware","drive","garage","unlock"->Priority.AUTH
        "trunk","frunk","closeTrunk","flash","horn","chargeOpen","cable","wake","removePrecondition","removeChargePlan"->Priority.WARNING
        else->Priority.NONE
    }
    val supportsRadio get()=op in setOf("lock","unlock","frunk","trunk","vent","windows","chargeOpen","chargeClose","flash","horn","start","stop","heat","off","temp","dualTemp","defrost","sentry","seatLeft","seatRight","rearLeft","rearCenter","rearRight","autoLeft","autoRight","wheel","keeper","overheat","limit","amps","play","next","previous","volume")
}
data class Vehicle(val vin:String,val name:String,val state:String)
data class Review(val job:Job,val created:Long,val vin:String,val mode:Route,val wake:Boolean,val proof:String="",val radio:Boolean=false,val originalPlan:Plan?=null)

fun demoCar(now:Long=timeMs())=Reading(
 source=Source.DEMO,model="Model 3",name="",status="online",timestamp=now,verified=now,
 battery=76.0,range=315.0,charging=true,plugged=true,limit=90,power=11.0,amp=16,ampMax=16,
 current=16.0,volts=232.0,added=19.6,rate=64.0,eta=now+4_320_000,port=true,
 locked=true,sentry=false,trunk=false,frunk=false,doors=List(4){false},windows=List(4){false},
 climate=false,inside=19.5,outside=8.0,left=21.0,right=21.0,defrost=false,wheel=false,heat=List(5){0},
 keeper=0,overheat=0,autoL=false,autoR=false,pressures=listOf(2.9,2.9,3.0,2.9),odometer=126480.2,speed=0.0,gear="P",movementAt=now,occupied=false,
 song="Northern Line",artist="VoltLane",playing=false,volume=34.0,maxVol=100.0,version="2026.40.4",
 plans=listOf(Plan(1,location="Demo",local=false)),planKinds=setOf(false,true),planAt=now,climateAt=now,chargeAt=now,bodyAt=now,
 appearance=AutoLook("classic3","base","EFF3FC","aeroCover",false,false))
fun demoReport():Report {
    val distances=listOf(32,54,18,41,0,66,34,72,3,121,42,18,37,44,55,0,16,52,84,47,19,32,13,44,26,78,26,0,12,100,188,23,11,45,0,62,47,19,0,48,98,42,37)
    return Report(126480.0,14280.0,15700.0,distances.mapIndexed{i,k->TripDay(LocalDate.now().minusDays(i.toLong()),k.toDouble())},
        "2026.40.4","",listOf(Install(LocalDate.now().minusDays(4).toString(),"2026.40.4"),Install(LocalDate.now().minusDays(12).toString(),"2026.38.1","13.4"),Install(LocalDate.now().minusDays(27).toString(),"2026.32.3","13.2")),timeMs())
}
fun <T> List<T>.replacing(i:Int,v:T)=mapIndexed{n,x->if(n==i)v else x}
fun Reading.simulate(j:Job):Reading {
    require(demo)
    val v=j.a!=0.0
    val c=when(j.op){
        "lock","unlock"->copy(locked=j.op=="lock")
        "frunk"->copy(frunk=frunk!=true,locked=false)
        "trunk","closeTrunk"->copy(trunk=trunk!=true,locked=false)
        in doorKeys->copy(doors=doors.replacing(doorKeys.indexOf(j.op),doors[doorKeys.indexOf(j.op)]!=true),locked=false)
        "vent","windows"->copy(windows=List(4){j.op=="vent"})
        "sentry"->copy(sentry=v)
        "start"->copy(plugged=true,port=true,charging=true,power=11.0,current=amp?.toDouble(),eta=timeMs()+4_320_000)
        "stop"->copy(charging=false,power=0.0,current=0.0,eta=null)
        "chargeOpen","chargeClose","cable"->copy(port=j.op=="chargeOpen",charging=false,plugged=false,power=0.0,current=0.0,eta=null)
        "plug"->copy(plugged=v,charging=v,port=v,power=if(v)11.0 else 0.0,current=if(v)16.0 else 0.0,eta=if(v)timeMs()+4320000 else null)
        "limit"->copy(limit=j.a.toInt())
        "amps"->copy(amp=j.a.toInt(),current=if(charging==true) j.a else 0.0,power=if(charging==true)j.a*.69 else 0.0)
        "heat"->copy(climate=true)
        "off"->copy(climate=false,defrost=false,keeper=0,wheel=false,heat=List(5){0})
        "defrost"->copy(defrost=v,climate=v||climate==true)
        "temp"->copy(left=j.a,right=j.a)
        "dualTemp"->copy(left=j.a,right=j.b)
        "wheel"->copy(wheel=v)
        "autoLeft"->copy(autoL=v)
        "autoRight"->copy(autoR=v)
        in seatOps->copy(heat=heat.replacing(seatOps.indexOf(j.op),j.a.toInt()))
        "keeper"->copy(keeper=j.a.toInt(),climate=v||climate==true)
        "overheat"->copy(overheat=j.a.toInt())
        "volume"->copy(volume=j.a)
        "play"->copy(playing=playing!=true)
        "previous","next"->copy(playing=true,song=when(song){"Northern Line"->"After Hours";"After Hours"->"Polar Lights";else->"Northern Line"})
        "addPrecondition","addChargePlan"->j.plan?.let{p->copy(plans=plans.filterNot{it.id==p.id}+p.copy(local=false),left=p.temperature?:left,right=p.temperature?:right)}?:this
        "removePrecondition","removeChargePlan"->copy(plans=plans.filterNot{it.id==j.plan?.id})
        else->this
    }
    return c.copy(timestamp=timeMs())
}
