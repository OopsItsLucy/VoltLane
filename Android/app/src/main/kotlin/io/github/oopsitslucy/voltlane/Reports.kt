package io.github.oopsitslucy.voltlane

import org.json.*
import java.time.*
import android.net.Uri

data class ReportProfile(val name:String, val slot:Int) {
    val valid get()=name.length in 1..80 && name.isNotBlank() && name.none{it.isISOControl()} && slot in 1..9999
    val path get()="/vehicles/$slot"
    val drives get()=Reports.SITE+path+"/drives"
    val history get()=Reports.SITE+path+"/software-update-history"
    fun asJson()=mapJson("name" to name,"slot" to slot)
}
object Reports {
    const val SITE="https://www.notateslaapp.com"
    private val version=Regex("""^20\d\d(?:\.\d{1,4}){2,4}$""")
    private val fsd=Regex("""^\d{1,2}(?:\.\d{1,4}){1,4}(?: Lite| Supervised)?$""",RegexOption.IGNORE_CASE)
    fun allowed(uri:Uri?)=uri!=null && uri.isHierarchical && uri.scheme=="https" && uri.encodedAuthority=="www.notateslaapp.com" && uri.userInfo==null
    fun key(g:Garage)="report."+(if(g.hub.vin.isEmpty() || g.demo)"single" else g.hub.vin.slotID())
    fun profile(g:Garage):ReportProfile?{
        val j=json(g.read(key(g)+".profile"))
        return ReportProfile(j.str("name"),j.optInt("slot")).takeIf{it.valid}
    }
    fun restore(g:Garage):Report=runCatching{
        val j=json(g.read(key(g)))
        parse(j,j,j.optLong("observed"))
    }.getOrDefault(Report())
    fun parse(d:JSONObject,h:JSONObject?,now:Long):Report {
        val today=Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).toLocalDate()
        val days=d.getJSONArray("daily")
        require(days.length() in 1..366)
        val byDate=days.list{j->
            val date=LocalDate.parse(j.str("date"))
            val km=j.getDouble("km")
            require(date.year>=2000 && date<=today.plusDays(1) && km in 0.0..5000.0)
            TripDay(date,km)
        }.sortedByDescending{it.day}
        require(byDate.size==days.length() && byDate.distinctBy{it.day}.size==byDate.size)
        val odo=d.getDouble("odometer")
        val annual=d.getDouble("yearKm")
        val forecast=d.getDouble("forecast")
        require(odo in .1..10000000.0 && annual in 0.0..odo && forecast in 0.0..1000000.0)
        val releases=h?.optJSONArray("releases")?.takeIf{it.length()<=10}?.list{j->
            val build=j.str("firmware").takeIf{it.matches(version)}?:return@list null
            val date=runCatching{LocalDate.parse(j.str("date"))}.getOrNull()?.takeIf{it.year>=2000 && it<=today.plusDays(1)}?:return@list null
            Install(date.toString(),build,j.str("fsd").takeIf{it.matches(fsd)}.orEmpty())
        }.orEmpty().sortedByDescending{it.date}
        return Report(odo,annual,forecast,byDate,releases.firstOrNull()?.version.orEmpty(),releases.firstOrNull()?.fsd.orEmpty(),releases,now)
    }
    fun encode(r:Report)=mapJson("daily" to JSONArray(r.days.map{mapJson("date" to it.day.toString(),"km" to it.km)}),
        "yearKm" to r.year,"forecast" to r.forecast,"odometer" to r.odometer,"observed" to r.observed,
        "releases" to JSONArray(r.releases.map{mapJson("date" to it.date,"firmware" to it.version,"fsd" to it.fsd)}))
    fun save(g:Garage,p:ReportProfile,r:Report) {
        require(p.valid && r.days.isNotEmpty())
        if(g.demo)g.select(Route.REPORT)
        val id=key(g)
        g.vault.put(id+".profile",p.asJson().toString())
        g.vault.put(id,encode(r).toString())
        g.report=r
        if(g.route==Route.REPORT || g.route==Route.LOCAL && g.hub.vin.isBlank()){
            if(g.route!=Route.REPORT)g.select(Route.REPORT)
            g.car=Reading(source=Source.REPORT,timestamp=r.observed,odometer=r.odometer,version=r.firmware)
        }
    }
    fun forget(g:Garage) {
        val id=key(g)
        g.vault.remove(id+".profile",id)
        android.webkit.CookieManager.getInstance().removeAllCookies(null)
        android.webkit.WebStorage.getInstance().deleteOrigin(SITE)
        g.set("reportAuto",false)
        if(!g.demo)g.report=Report()
        if(g.route==Route.REPORT)g.select(Route.PREVIEW)
    }
}
data class TripPeriod(val start:LocalDate,val end:LocalDate,val offset:Int,val length:Int,val samples:List<TripDay>,val calendar:Boolean) {
    val total get()=samples.sumOf{it.km}
    val peak get()=samples.maxOfOrNull{it.km}?:0.0
    fun lookup(date:LocalDate)=samples.find{it.day==date}?.km
    companion object{
        fun select(log:List<TripDay>,choice:Int,offset:Int,today:LocalDate=LocalDate.now()):TripPeriod {
            val week=choice==0
            val n=if(choice in listOf(7,14,30))choice else 7
            val base=if(week)today.plusDays(7L-today.dayOfWeek.value) else today
            val oldest=log.minOfOrNull{it.day}?:today
            val max=(java.time.temporal.ChronoUnit.DAYS.between(oldest,base)/n).coerceIn(0,10000).toInt()
            val index=offset.coerceIn(0,max)
            val until=base.minusDays(index*n.toLong())
            val start=until.minusDays(n-1L)
            return TripPeriod(start,until,index,n,log.filter{it.day>=start&&it.day<=until},week)
        }
    }
}
