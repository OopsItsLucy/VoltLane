package io.github.oopsitslucy.voltlane

import java.time.*
import kotlin.math.*

// Entirely in-memory. No receiver, alarms, network or vehicle command path.
// Each slot is the next occurrence or the current window. Crossing a boundary,
// not being inside a window, triggers charging, so a manual stop sticks.
data class DemoSlot(val start:Long,val end:Long?){
    fun active(at:Long)=start<=at && (end==null || at<end)
    fun edge(at:Long)=if(start>at)start else end
}
data class DemoClock(val at:Long,val slots:Map<Long,DemoSlot> = emptyMap()){
    val nextStart get()=slots.values.filter{it.start>at}.minOfOrNull{it.start}
    val nextEdge get()=slots.values.mapNotNull{it.edge(at)}.minOrNull()
}

private const val HOUR=3_600_000.0
private const val KWH_PER_PERCENT=.8
private val Reading.kw get()=(amp?:16).coerceIn(0,16)*.69
private val Reading.remaining get()=max(0.0,(limit?:90)-(battery?:76.0))
private val Reading.duration get()=ceil(remaining*KWH_PER_PERCENT*HOUR/(max(kw,.69)*.85)).toLong()

// Weekday is the START day for overnight windows and the FINISH day
// for end-only schedules. Local wall times skip gaps and use the first fold.
private fun Reading.slot(p:Plan,now:Long,zone:ZoneId,initial:Boolean):DemoSlot? {
    if(!p.charge || p.local || !p.enabled || !p.valid)return null
    val day=Instant.ofEpochMilli(now).atZone(zone).toLocalDate()
    fun time(date:LocalDate,minute:Int):Long? {
        val wall=date.atStartOfDay().plusMinutes(minute.toLong())
        val offset=zone.rules.getValidOffsets(wall).firstOrNull()?:return null
        return wall.toInstant(offset).toEpochMilli()
    }
    for(n in (if(initial)-1 else 0)..14){
        val date=day.plusDays(n.toLong())
        if(p.mask and (1 shl(date.dayOfWeek.value%7))==0)continue
        val stop=if(p.end<0)null else time(if(p.start>p.end)date.plusDays(1)else date,p.end)?:continue
        if(stop!=null && stop<=now)continue
        val start=if(p.start>=0)time(date,p.start)?:continue else stop!!-max(60_000L,duration)
        if(start<=now && p.start>=0 && (!initial || (stop==null && now-start>=60_000L)))continue
        if(stop!=null && start>=stop)continue
        return DemoSlot(max(now,start),stop)
    }
    return null
}

private fun Reading.flow(request:Boolean,now:Long):Reading {
    val full=remaining<.000001
    val on=request && plugged==true && !moving && kw>0 && !full
    val state=when{plugged!=true->"Disconnected";full->"Complete";on->"Charging";else->"Stopped"}
    return copy(charging=on,chargeState=state,power=if(on)kw else 0.0,current=if(on)(amp?:16).toDouble() else 0.0,
        rate=if(on)kw*.85/KWH_PER_PERCENT*315/76 else 0.0,eta=if(on)now+duration else null,chargeAt=now,timestamp=now)
}
private fun Reading.integrate(from:Long,to:Long):Reading{
    if(charging!=true || to<=from)return this
    if(plugged!=true || moving)return flow(false,to)
    val delta=min(remaining,kw*.85*(to-from)/HOUR/KWH_PER_PERCENT)
    return copy(battery=(battery?:76.0)+delta,range=(range?:315.0)+delta*315/76,
        added=(added?:0.0)+delta*KWH_PER_PERCENT).flow(true,to)
}

// Advance at the edges even after a pause. Coalesce ordinary progress so the
// 3D scene need not be republished for every second of a long charging session.
fun Reading.advanceDemo(now:Long,zone:ZoneId=ZoneId.systemDefault(),force:Boolean=false):Reading {
    val clock=demoClock?:return this
    if(!demo || now<=clock.at)return this
    if(!force && (clock.nextEdge?:Long.MAX_VALUE)>now && (charging!=true || now-clock.at<15_000 && (eta?:Long.MAX_VALUE)>now))return this
    var c=this
    val slots=clock.slots.toMutableMap()
    var cursor=clock.at
    while(cursor<now){
        val edge=slots.values.mapNotNull{it.edge(cursor)}.minOrNull()
        val at=minOf(edge?:now,now)
        c=c.integrate(cursor,at)
        if(at!=edge)break
        val starts=slots.values.any{it.start==at}
        val finished=slots.filterValues{it.end==at || it.start==at && it.end==null}.keys
        for(id in finished){
            slots.remove(id)
            val p=c.plans.firstOrNull{it.charge && it.id==id}?:continue
            if(p.once)c=c.copy(plans=c.plans.map{if(it==p)p.copy(enabled=false)else it},planAt=at)
            else c.slot(p,at,zone,false)?.let{slots[id]=it}
        }
        if(starts || slots.values.none{it.active(at)})c=c.flow(starts,at)
        cursor=at
    }
    return c.copy(demoClock=DemoClock(now,slots))
}

fun Reading.configureDemo(j:Job,now:Long,zone:ZoneId):Reading {
    if(!demo)return this
    val clock=demoClock?:DemoClock(now)
    val slots=clock.slots.toMutableMap()
    var running=charging==true
    when(j.op){
        "addChargePlan","removeChargePlan"->{
            val p=j.plan?:return this
            val previous=slots.remove(p.id)
            val next=if(j.op=="addChargePlan")slot(p,now,zone,true)else null
            if(next!=null)slots[p.id]=next
            if(next!=null || previous?.active(now)==true)running=slots.values.any{it.active(now)}
        }
        "plug"->running=plugged==true && (slots.isEmpty() || slots.values.any{it.active(now)})
        "start"->running=true
        "stop","chargeOpen","chargeClose","cable"->running=false
        "limit","amps"->{
            for(p in plans.filter{it.charge && it.start<0 && it.id in slots}){
                if(slots[p.id]?.active(now)==true)continue
                slot(p,now,zone,true)?.let{slots[p.id]=it;if(it.active(now))running=true}
            }
        }
        else->return this
    }
    // A start-only action saved during its start minute is due immediately.
    var result=flow(running,now)
    for((id,_) in slots.filterValues{it.start<=now && it.end==null}){
        slots.remove(id)
        val p=plans.firstOrNull{it.id==id && it.charge}?:continue
        if(p.once)result=result.copy(plans=result.plans.map{if(it==p)p.copy(enabled=false)else it})
        else slot(p,now,zone,false)?.let{slots[id]=it}
    }
    return result.copy(demoClock=DemoClock(now,slots))
}

fun demoStartLabel(at:Long,language:String):String{
    val start=Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault())
    val today=LocalDate.now()
    val prefix=if(start.toLocalDate()==today)"" else start.dayOfWeek.getDisplayName(
        java.time.format.TextStyle.SHORT,java.util.Locale.forLanguageTag(language))+" "
    return prefix+clock(at)
}
