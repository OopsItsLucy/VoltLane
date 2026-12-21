package io.github.oopsitslucy.voltlane

import java.time.*
import org.junit.Test
import org.junit.Assert.*

class DemoChargeTests {
    private val zone=ZoneId.of("Europe/Berlin")
    private fun time(value:String)=LocalDateTime.parse(value).atZone(zone).toInstant().toEpochMilli()
    private val now=time("2026-12-19T13:29:31") // Saturday
    private val plan=Plan(2,charge=true,mask=64,start=810,end=812,local=false)
    private fun Reading.save(p:Plan=plan,t:Long=now)=simulate(Job("addChargePlan",plan=p),t,zone)
    private fun Reading.at(ms:Long)=advanceDemo(ms,zone)
    private val start=now+29000
    @Test fun demoWaitsStartsAndEnds(){
        val c=demoCar(now).save()
        assertEquals(false,c.charging);assertEquals(0.0,c.power);assertNull(c.eta)
        assertEquals(start,c.demoClock?.nextStart)
        assertEquals(false,c.at(start-1).charging)
        val a=c.at(start)
        assertEquals(true,a.charging);assertTrue(a.power!!>10);assertTrue(a.eta!!>start)
        assertSame(a,a.at(start+800))
        val b=a.at(start+120000)
        assertEquals(false,b.charging);assertTrue(b.added!!>19.6);assertTrue(b.battery!!>76)
        assertNull(b.eta);assertEquals(0.0,b.current)
        val resumed=c.at(start+130000)
        assertEquals(b.battery!!,resumed.battery!!,.0001)
        assertTrue(resumed.at(start+7*86400000).charging==true)
    }
    @Test fun onceOvernightAndManualStop(){
        val t=time("2026-12-19T23:58:02")
        val c=demoCar(t).save(plan.copy(once=true,start=1439,end=1),t)
        val a=c.at(time("2026-12-20T00:00"))
        assertEquals(true,a.charging)
        assertEquals(false,a.simulate(Job("stop"),t+120000,zone).at(t+150000).charging)
        val b=a.at(time("2026-12-20T00:02"))
        assertFalse(b.plans.last().enabled);assertEquals(false,b.charging)
        assertEquals(false,b.at(time("2026-12-27T00:00")).charging)
    }
    @Test fun unplugReplugLimitAndStartOnly(){
        val c=demoCar(now).save().simulate(Job("plug"),now,zone).at(start)
        assertEquals(false,c.charging)
        val connected=c.simulate(Job("plug",1.0),start+1000,zone)
        assertEquals(true,connected.charging)
        assertEquals(false,connected.simulate(Job("limit",75.0),start+2000,zone).charging)
        val open=demoCar(now).save(plan.copy(end=-1,once=true)).at(start)
        assertEquals(true,open.charging);assertFalse(open.plans.last().enabled)
        val done=open.at(start+36000000)
        assertEquals(90.0,done.battery!!,.00001);assertEquals(false,done.charging)
        assertEquals("Complete",done.chargeState)
    }
    @Test fun localDisabledAndRemovedNeverStart(){
        val c=demoCar(now).simulate(Job("stop"),now,zone)
        assertEquals(false,c.save(plan.copy(local=true)).at(start).charging)
        assertEquals(false,c.save(plan.copy(enabled=false)).at(start).charging)
        assertEquals(false,c.save().simulate(Job("removeChargePlan",plan=plan),now,zone).at(start).charging)
        val real=c.save().copy(source=Source.CLOUD)
        assertSame(real,real.at(start))
        val shifted=c.save().save(plan.copy(start=811))
        assertEquals(false,shifted.at(start).charging);assertEquals(true,shifted.at(start+60000).charging)
    }
    @Test fun endOnlyAndClockChange(){
        val c=demoCar(now).save(plan.copy(start=-1,end=960))
        assertEquals(false,c.charging);assertEquals(true,c.at(time("2026-12-19T15:00")).charging)
        assertEquals(false,c.at(time("2026-12-19T16:01")).charging)
        val spring=time("2026-03-29T01:57")
        val gap=demoCar(spring).save(plan.copy(mask=1,start=150,end=210),spring)
        assertEquals(time("2026-04-05T02:30"),gap.demoClock?.nextStart)
        val autumn=time("2026-10-25T01:57")
        val fold=demoCar(autumn).save(plan.copy(mask=1,start=150,end=155),autumn)
        assertEquals(false,fold.at(time("2026-10-25T02:31")+3600000).charging)
    }
}
