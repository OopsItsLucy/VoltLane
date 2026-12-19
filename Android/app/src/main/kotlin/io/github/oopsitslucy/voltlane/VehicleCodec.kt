package io.github.oopsitslucy.voltlane

import org.json.*
import kotlin.math.*
import java.util.Locale

/** Fleet and the filtered Bluetooth projection have the same section names.
 * Each section has its own measurement time. A radio frame for one section
 * must never make historical speed, doors or a software offer current. */
object VehicleCodec {
    const val KM=1.609344
    private val vinPattern=Regex("^[A-HJ-NPR-Z0-9]{3}[3YSXC][A-HJ-NPR-Z0-9]{13}$")
    fun validVin(v:String)=vinPattern.matches(v)
    fun keyCapable(v:String)=validVin(v) && (v[3] !in "SX" || v[9] in "MNPRSTVWXY")
    /** Prefer explicit equipment over model-year boundaries for overlapping production.
     * User-provided car names are never evidence for a particular model. */
    fun inferred(v:String,c:JSONObject=JSONObject()):Pair<String,String>? {
        if(!validVin(v))return null
        val year="ABCDEFGHJKLMNPRSTVWXY".indexOf(v[9]).takeIf{it>=0}?.plus(2010)
        val motor=v[7]
        fun code(k:String)=c.str(k).takeIf{it.length<90}.orEmpty().lowercase(Locale.ROOT).filter{it in 'a'..'z'||it in '0'..'9'}
        val family=code("car_type");val trim=code("trim_badging")
        val wheels=code("wheel_type");val badge=code("performance_package")
        val perf=trim in listOf("performance","p3d","p74d","p3dl","p100d","p90d","p85d","p85") ||
            badge in listOf("performance","performanceupgrade")
        val plaid=trim in listOf("plaid","plaidplus")
        fun result(s:String,p:Boolean=false)=s to if(p)"performance" else "base"
        return when(v[3]){
            '3'->{
                val modern="highland" in family || listOf("photon","warp","nova").any(wheels::startsWith) || motor=='T' || (year?:0)>=2024
                result(if(modern)"highland" else "classic3",perf || motor in "CT")
            }
            'Y'->{
                val premium="juniper" in family || family=="modelyrefresh" ||
                    listOf("crossflow","helix","helix2","araxy","spider","m53","machina","supernova").any(wheels::startsWith)
                val legacy=listOf("gemini","induction","uberturbine").any(wheels::startsWith)
                val modern=premium || !legacy && (year?:0)>=2025
                val performance=perf || motor in "FL"
                when{
                    !performance && family in setOf("modelyl","modelylong","juniperl")->result("longY")
                    !performance && (family in setOf("modelystandard","juniperstandard") || wheels.startsWith("aperture") ||
                        modern && trim in setOf("standard","standardrangebase"))->result("standardY")
                    else->result(if(modern)"juniper" else "originalY",performance)
                }
            }
            'S','X'->{
                val x=v[3]=='X'
                val newer=plaid || motor=='6' || "palladium" in family || (year?:0)>=2021
                if(newer)(if(x)"refreshX" else "refreshS") to (if(plaid || motor=='6')"plaid" else "base")
                else result(if(x)"classicX" else if((year?:2019)<2016)"noseS" else "classicS",perf)
            }
            'C'->"truck" to if(motor=='E'||trim=="cyberbeast")"beast" else "base"
            else->null
        }
    }
    fun vinBody(v:String)=inferred(v)?.first.orEmpty()
    private val savedFields=mapOf(
        "charge_state" to listOf("battery_level","battery_range","charge_limit_soc","charging_state","charger_power","charge_current_request",
            "charge_current_request_max","charger_actual_current","charger_voltage","charge_energy_added","charge_rate","minutes_to_full_charge","charge_port_door_open"),
        "climate_state" to listOf("is_climate_on","is_preconditioning","inside_temp","outside_temp","driver_temp_setting","passenger_temp_setting","defrost_mode",
            "steering_wheel_heater","steering_wheel_heat_level","seat_heater_left","seat_heater_right","seat_heater_rear_left","seat_heater_rear_center",
            "seat_heater_rear_right","auto_seat_climate_left","auto_seat_climate_right","climate_keeper_mode","cabin_overheat_protection"),
        "vehicle_state" to (listOf("locked","ft","rt","df","pf","dr","pr","sentry_mode","odometer","car_version","santa_mode","fd_window",
            "fp_window","rd_window","rp_window")+pressureKeys.map{"tpms_pressure_$it"})
    )
    fun snapshot(row:JSONObject):JSONObject {
        val out=JSONObject()
        fun collect(source:JSONObject,fields:List<String>):JSONObject{
            val target=JSONObject()
            for(key in fields)when(val value=source.opt(key)){
                is Boolean,is Number->target.put(key,value)
                is String->if(value.length<=80)target.put(key,value)
            }
            return target
        }
        for((section,fields) in savedFields){
            val obj=row.optJSONObject(section)?:continue
            val reduced=collect(obj,fields+"timestamp")
            if(section=="vehicle_state")obj.optJSONObject("software_update")?.let{
                reduced.put("software_update",collect(it,listOf("version","status","install_perc","download_perc","expected_duration_sec")))
            }
            if(reduced.length()>1)out.put(section,reduced)
        }
        return out
    }
    fun fleetCar(j:JSONObject):Vehicle? {
        val v=j.str("vin").uppercase(Locale.ROOT)
        if(!validVin(v))return null
        return Vehicle(v,j.str("display_name").take(40).ifBlank{modelOf(vinBody(v)).family},j.str("state"))
    }
    fun time(raw:Long,now:Long):Long {
        val t=if(raw in 1000000000L..4294967295L)raw*1000L else raw
        return if(t in 1200000000000L..(now+30000L)) min(now,t) else 0
    }
    private fun JSONObject.number(k:String,r:IntRange):Int?=dec(k)?.takeIf{it.toInt().toDouble()==it && it.toInt() in r}?.toInt()
    private fun JSONObject.stamp(now:Long)=time(optLong("timestamp"),now)
    private fun JSONObject.mode(k:String,vararg options:String):Int? {
        return number(k,options.indices) ?: options.indexOf(str(k).lowercase(Locale.ROOT)).takeIf{it>=0}
    }
    fun read(row:JSONObject,via:Source,vin:String,old:Reading=Reading(),now:Long=timeMs(),location:Boolean=false):Reading {
        require(via in setOf(Source.CACHE,Source.CLOUD,Source.BLUETOOTH))
        require(validVin(vin) && (row.str("vin").isEmpty() || row.str("vin")==vin))
        val status=row.str("state").ifBlank{if(via==Source.CACHE)old.status else "online"}
        val identity=vinBody(vin)
        var r=old.copy(source=via,status=status,name=row.str("display_name").take(40).ifBlank{old.name},model=modelOf(identity).family,verified=if(via==Source.CACHE)0 else now)
        var local=if(via==Source.BLUETOOTH && old.source==Source.BLUETOOTH)old.localFields else emptySet()
        fun mark(part:RadioField){if(via==Source.BLUETOOTH)local=local+part}
        var latest=r.timestamp
        fun accept(j:JSONObject,prev:Long,apply:(Long)->Unit){
            val ms=j.stamp(now)
            if(ms>0 && ms>=prev){apply(ms);latest=max(latest,ms)}
        }
        row.optJSONObject("charge_state")?.let{q->accept(q,r.chargeAt){ms->
            mark(RadioField.ENERGY)
            val phase=q.str("charging_state")
            val known=phase in setOf("Disconnected","Complete","Starting","Stopped","NoPower","Charging")
            val on=if(known)phase=="Charging"||phase=="Starting" else null
            val mins=q.number("minutes_to_full_charge",1..10080)
            r=r.copy(chargeAt=ms,chargeState=phase,battery=q.dec("battery_level")?.takeIf{it in 0.0..100.0}?:r.battery,
                range=q.dec("battery_range")?.times(KM)?.takeIf{it in 0.0..5000.0}?:r.range,
                charging=on,plugged=if(known)phase!="Disconnected" else null,limit=q.number("charge_limit_soc",1..100),
                power=q.dec("charger_power"),amp=q.number("charge_current_request",0..100),ampMax=q.number("charge_current_request_max",0..100),
                current=q.dec("charger_actual_current"),volts=q.dec("charger_voltage"),added=q.dec("charge_energy_added"),
                rate=q.dec("charge_rate")?.times(KM),eta=if(on==true && mins!=null)ms+mins*60000L else null,port=q.flag("charge_port_door_open"))
        }}
        row.optJSONObject("climate_state")?.let{c->accept(c,r.climateAt){ms->
            mark(RadioField.CABIN)
            r=r.copy(climateAt=ms,climate=c.flag("is_climate_on")?:c.flag("is_preconditioning"),
                inside=c.dec("inside_temp"),outside=c.dec("outside_temp"),left=c.dec("driver_temp_setting"),right=c.dec("passenger_temp_setting"),
                defrost=c.flag("defrost_mode"),wheel=c.flag("steering_wheel_heater")?:c.flag("steering_wheel_heat_level"),
                heat=listOf("left","right","rear_left","rear_center","rear_right").map{c.number("seat_heater_$it",0..3)},
                autoL=c.flag("auto_seat_climate_left"),autoR=c.flag("auto_seat_climate_right"),
                keeper=c.mode("climate_keeper_mode","off","on","dog","camp"),overheat=c.mode("cabin_overheat_protection","off","on","fan"))
        }}
        val d=row.optJSONObject("drive_state")
        if(d!=null)accept(d,r.movementAt){ms->
            mark(RadioField.MOTION)
            val speed=d.dec("speed")?.times(KM)?.takeIf{abs(it)<=600}
            val shift=d.str("shift_state").uppercase(Locale.ROOT).takeIf{it in listOf("P","D","R","N")}
            val park=d.has("shift_state") && d.isNull("shift_state") && d.has("speed") && (d.isNull("speed") || speed==0.0)
            r=r.copy(movementAt=ms,speed=speed?:if(park||shift=="P")0.0 else null,gear=shift?:if(park)"P" else "",
                odometer=d.dec("odometer")?.times(KM)?:r.odometer)
        }
        if(location) {
            val l=row.optJSONObject("location_data")?:d
            if(l!=null)accept(l,r.locationAt){ms->
                val lat=l.dec("latitude")?.takeIf{it in -90.0..90.0}
                val lon=l.dec("longitude")?.takeIf{it in -180.0..180.0}
                if(lat!=null && lon!=null)r=r.copy(locationAt=ms,latitude=lat,longitude=lon,destination=l.str("active_route_destination").take(140),
                    distance=l.dec("active_route_miles_to_arrival")?.times(KM),arrival=l.dec("active_route_minutes_to_arrival")?.takeIf{it in 0.0..2880.0}?.let{ms+(it*60000).toLong()})
            }
        } else if(via!=Source.BLUETOOTH) r=r.copy(latitude=null,longitude=null,locationAt=0,destination="",distance=null,arrival=null)
        row.optJSONObject("vehicle_state")?.let{v->
            if(listOf("locked","df","ft","rt","sentry_mode","is_user_present").any(v::has))accept(v,r.bodyAt){ms->
                mark(RadioField.DOORS)
                r=r.copy(bodyAt=ms,locked=v.flag("locked"),frunk=v.flag("ft"),trunk=v.flag("rt"),sentry=v.flag("sentry_mode"),
                    doors=listOf("df","pf","dr","pr").map(v::flag),windows=listOf("fd_window","fp_window","rd_window","rp_window").map(v::flag),
                    occupied=v.flag("is_user_present"),santa=v.flag("santa_mode")?:r.santa,odometer=v.dec("odometer")?.times(KM)?:r.odometer)
            }
            if(pressureKeys.any{v.has("tpms_pressure_$it")})accept(v,r.tiresAt){ms->
                r=r.copy(tiresAt=ms,pressures=pressureKeys.map{v.dec("tpms_pressure_$it")?.takeIf{n->n in 0.0..9.0}},
                    warn=pressureKeys.map{v.flag("tpms_hard_warning_$it")==true || v.flag("tpms_soft_warning_$it")==true})
            }
            if(v.has("car_version") || v.has("software_update"))accept(v,r.update.stamp){ms->
                val u=v.optJSONObject("software_update")
                val build=v.str("car_version").take(70).ifBlank{r.version}
                r=r.copy(version=build,update=if(u!=null)Update(u.str("status").lowercase(Locale.ROOT),u.str("version").take(60),
                    u.number("download_perc",0..100),u.number("install_perc",0..100),u.number("expected_duration_sec",1..86400),ms)
                    else if(v.has("software_update"))Update(stamp=ms) else r.update)
            }
            v.optJSONObject("media_info")?.let{m->accept(v,r.mediaAt){ms->
                mark(RadioField.MEDIA)
                val top=m.dec("audio_volume_max")?.takeIf{it>0}
                r=r.copy(mediaAt=ms,song=m.str("now_playing_title").take(180),artist=m.str("now_playing_artist").take(160),
                    playing=when(m.str("audio_playback_status").lowercase(Locale.ROOT)){"playing"->true;"paused","idle","stopped"->false;else->null},
                    volume=m.dec("audio_volume")?.let{if(top!=null)(it/top*100).coerceIn(0.0,100.0) else null},maxVol=top)
            }}
        }
        row.optJSONObject("vehicle_config")?.takeIf{it.length()>0}?.let{config->
            val (series,edition)=requireNotNull(inferred(vin,config))
            r=r.copy(appearance=appearance(config,series).copy(edition=edition))
        }
        if(via==Source.CLOUD) {
            val groups=listOf(false,true).mapNotNull{charge->schedules(row,charge,now)?.let{charge to it}}.toMap()
            if(groups.isNotEmpty()){
                r=r.copy(plans=groups.values.flatMap{it.first},planKinds=groups.keys.toSet(),planAt=now,planLimits=groups.mapValues{it.value.second})
            }
        }
        return r.copy(timestamp=latest,localFields=local)
    }
    private fun dayMask(v:Any?):Int?{
        if(v is Number)return v.toInt().takeIf{it.toDouble()==v.toDouble() && it in 1..127}
        val names=listOf("sunday","monday","tuesday","wednesday","thursday","friday","saturday")
        val days=when(v){
            is JSONArray->{if(v.length() !in 1..7)return null;List(v.length()){v.optString(it)}}
            is String->v.split(",")
            else->return null
        }
        if(days.size !in 1..7)return null
        var mask=0
        for(token in days){
            val name=token.trim().lowercase(Locale.ROOT)
            val index=when(name){"tues"->2;"thurs"->4;else->names.indexOfFirst{it==name || it.take(3)==name}}
            if(index<0||mask and (1 shl index)!=0)return null
            mask=mask or (1 shl index)
        }
        return mask
    }
    /** Availability is independent for charging and departures. An absent, partial,
     * duplicate, stale or malformed section cannot authorize a change. */
    private fun schedules(row:JSONObject,charging:Boolean,now:Long):Pair<List<Plan>,Int>? {
        val sections=if(charging)listOf("charge_schedule_data","charge_schedule_state")
            else listOf("preconditioning_schedule_data","preconditioning_schedule_state","precondition_schedule_data")
        val arrays=if(charging)listOf("charge_schedules")else listOf("precondition_schedules","preconditioning_schedules")
        val raw=(sections+arrays).firstOrNull(row::has)?.let(row::opt)?:return null
        val details=raw as? JSONObject
        val list=raw as? JSONArray ?: arrays.firstNotNullOfOrNull{details?.optJSONArray(it)} ?:return null
        if(list.length()>64)return null
        if(details!=null && details.has("timestamp")){
            val stamp=details.optLong("timestamp")
            val ts=if(stamp<100000000000L)stamp*1000L else stamp
            if(ts<=0 || now-ts !in -20000L until 90000L)return null
        }
        val cap=arrays.map{"max_num_"+it}.firstOrNull{details?.has(it)==true}
        val max=if(cap==null)64 else details?.number(cap,1..64)?:return null
        if(list.length()>max)return null
        fun JSONObject.bit(key:String):Boolean?=when(val value=opt(key)){
            is Boolean->value
            is Number->when(value.toDouble()){0.0->false;1.0->true;else->null}
            else->null
        }
        val plans=mutableListOf<Plan>()
        for(i in 0 until list.length()){
            val q=list.optJSONObject(i)?:return null
            val mask=dayMask(q.opt("days_of_week"))?:return null
            val id=(q.opt("id") as? Number)?.toLong()?:return null
            if(id !in 1..9007199254740991L || id.toDouble()!=q.optDouble("id") || plans.any{it.id==id})return null
            val begin=if(charging)q.bit("start_enabled")?:return null else false
            val stop=if(charging)q.bit("end_enabled")?:return null else true
            val start=if(begin)q.number("start_time",0..1439)?:return null else -1
            val end=if(stop)q.number(if(charging)"end_time" else "precondition_time",0..1439)?:return null else -1
            val once=if(q.has("one_time"))q.bit("one_time")?:return null else false
            val enabled=q.bit("enabled")?:return null
            if(!q.isNull("name") && q.opt("name") !is String)return null
            val plan=Plan(id,charging,mask,start,end,once,enabled,q.str("name"),q.dec("latitude")?:q.dec("lat"),q.dec("longitude")?:q.dec("lon"),local=false)
            if(!plan.valid||!plan.hasPoint)return null
            plans.add(plan)
        }
        return plans to max
    }
    fun appearance(c:JSONObject,body:String):AutoLook {
        fun clean(k:String)=c.str(k).lowercase(Locale.ROOT).filter(Char::isLetterOrDigit)
        val paint=colors[clean("exterior_color")].orEmpty()
        val caps=c.flag("wheel_caps_on")
        val wheel=when(clean("wheel_type")){
            "pinwheel18","aero18","aero"->if(caps==false)"aero" else "aeroCover"
            "pinwheel18capkit","aero18capkit"->"aero"
            "pinwheelrefresh18","aerorefresh18","aerov218"->if(caps==false)"aero" else "aeroRefresh"
            "stiletto19","sport19","aeroturbine19"->"stiletto19"
            "stilettorefresh19","sportrefresh19","sportv219"->"sportRefresh"
            "stiletto20","sport20"->"stiletto20"
            "stiletto20dark","stiletto20darkstaggered","stiletto20darksquare"->"stilettoDark"
            "gemini19","gemini19square","gemini19staggered","apollo19"->if(caps==false)"gemini" else "geminiCover"
            "gemini19dark","apollo19metallicshadow"->"geminiDark"
            "apollo19capkit"->"gemini"
            "uberturbine20gunpowder","uberturbine20","uberturbine20black","uberturbine"->"uberturbine"
            "zerog20","zerog20gunpowder"->"zeroG"
            "glider18","photon18"->if(caps==false)"photon" else "photonCover"
            "photon18capkit"->"photon"
            "prismata18"->if(caps==false)"prismata" else "prismataCover"
            "nova19","helix19"->"nova"
            "nova19dark","nova19zerog"->"novaDark"
            "warp19","wishbone19staggered"->"warp19"
            "warp20","wishbone20staggered"->if(caps==true)"warpAero" else "warp20"
            else->""
        }
        val seats=when(clean("seat_type").ifBlank{clean("interior_trim_type")}){
            "black","allblack","blackconsole2","carbonblack","ebonyblack"->"222428"
            "white","whiteconsole2","blackandwhite","carbonwhite","walnutwhite"->"F1F1E9"
            "cream","walnutcream","carboncream"->"A78A65"
            else->""
        }
        val trim=when(clean("exterior_trim")){"chrome","standardchrome"->false;"black","satinblack"->true;else->null}
        val lip=when(clean("spoiler_type")){"none","nospoiler"->false;"carbon","carbonfiber","passive","performance"->true;else->null}
        return AutoLook(body,"",paint,wheel,lip,trim,seats)
    }
    private val colors=mapOf(
        "pearlwhite" to "F3F6FC","pearlwhitemulticoat" to "F3F6FC","pearl" to "F3F6FC","white" to "FFFFFF",
        "solidwhite" to "F8F9FB","black" to "111419","solidblack" to "111419","diamondblack" to "11131C",
        "obsidianblack" to "14151D","metallicblack" to "1C2027","silvermetallic" to "A3AAB1","silver" to "A3AAB1",
        "midnightsilver" to "414752","midnightsilvermetallic" to "414752","steelgrey" to "50545D","grey" to "50545D",
        "stealthgrey" to "373D47","stealthgray" to "373D47","quicksilver" to "AAADB1","lunarsilver" to "BBC1CA",
        "silkroadsilver" to "A8A299","deepblue" to "123368","deepbluemetallic" to "123368","blue" to "123368",
        "glacierblue" to "78A8BE","frostblue" to "9CBED7","marineblue" to "203C5E","coastalblue" to "638DA8",
        "redmulticoat" to "B11424","red" to "B11424","ultrared" to "990D27","garnetred" to "8F2029","midnightcherryred" to "660D22")
}
