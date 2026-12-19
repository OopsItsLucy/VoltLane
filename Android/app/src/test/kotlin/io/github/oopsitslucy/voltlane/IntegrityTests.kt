package io.github.oopsitslucy.voltlane

import org.junit.*
import org.junit.Assert.*
import org.json.*

class IntegrityTests{
    private val vin="0003"+"0".repeat(5)+"N"+"0".repeat(7)
    private val now=1800000000000L
    private fun car(j:JSONObject)=VehicleCodec.read(j,Source.CLOUD,vin,Reading(),now)
    private fun heat()=mapJson("id" to 15,"days_of_week" to JSONArray(listOf("Mon","TUESDAY","Thu")),"lat" to 1.0,
        "lon" to 2.0,"name" to "Day","enabled" to true,"precondition_time" to 498)
    private fun planRows(vararg plans:JSONObject,stamp:Long=now)=mapJson("preconditioning_schedule_data" to
        mapJson("timestamp" to stamp,"precondition_schedules" to JSONArray(plans.toList())))
    @Test fun noPlanEditsOnMissingStaleOrPartialData(){
        val live=car(planRows(heat()))
        val p=live.plans.single()
        assertTrue(p.hasPoint)
        assertEquals(22,p.mask)
        val r=Review(Job("addPrecondition",plan=p.copy(end=555)),now,vin,Route.FLEET,false,"session",false,p)
        assertTrue(ControlGate.verifyPlan(live,r,now))
        assertFalse(ControlGate.verifyPlan(live,r.copy(originalPlan=null),now))
        assertFalse(ControlGate.verifyPlan(live,r.copy(originalPlan=p.copy(end=499)),now))
        assertFalse(ControlGate.verifyPlan(live,r,now+36000))
        val missing=listOf(planRows(heat(),heat()),planRows(heat(),JSONObject()),planRows(heat(),stamp=now-96000),
            planRows(heat().put("days_of_week","Mon,Res")),planRows(heat().put("days_of_week","MON,Mon")),
            planRows(heat().put("lat",200)),planRows(heat().put("enabled",3)),planRows(heat().put("id",1.3)))
        for(row in missing){
            val read=car(row)
            assertFalse(false in read.planKinds)
            assertFalse(ControlGate.verifyPlan(read,r,now))
        }
        val charging=car(mapJson("charge_schedule_data" to JSONArray()))
        assertEquals(setOf(true),charging.planKinds)
        assertFalse(ControlGate.verifyPlan(charging,r,now))
    }
    @Test fun independentScheduleLimits(){
        val live=car(planRows(heat()).apply{
            getJSONObject("preconditioning_schedule_data").put("max_num_precondition_schedules",1)
            put("charge_schedule_data",JSONArray(listOf(mapJson("id" to 121,"enabled" to true,"days_of_week" to 62,
                "start_enabled" to true,"end_enabled" to true,"start_time" to 1340,"end_time" to 199,
                "latitude" to 1.5,"longitude" to 2.4))))
        })
        assertEquals(2,live.planKinds.size)
        assertTrue(live.plans.any{it.charge && it.start>it.end})
        val p=live.plans.first{!it.charge}
        val fresh=Review(Job("addPrecondition",plan=p.copy(id=2)),now,vin,Route.FLEET,false,"session")
        assertFalse(ControlGate.verifyPlan(live,fresh,now))
        assertTrue(ControlGate.verifyPlan(live.copy(planLimits=mapOf(false to 2)),fresh,now))
        val drop=fresh.copy(job=Job("removePrecondition",plan=p))
        assertTrue(ControlGate.verifyPlan(live,drop,now))
        assertFalse(ControlGate.verifyPlan(live.copy(plans=listOf(p.copy(location="Elsewhere"))),drop,now))
        assertFalse(p.copy(once=true).valid)
    }
    @Test fun radioCannotReuseFreshFleetMotionOrActuator(){
        fun ble(c:Reading,name:String,vararg fields:Pair<String,Any>)=
            VehicleCodec.read(mapJson(name to mapJson(*fields).put("timestamp",now)),Source.BLUETOOTH,vin,c,now)
        val c=demoCar(now).copy(source=Source.CLOUD)
        val q=ble(c,"charge_state","charging_state" to "Charging","battery_level" to 90)
        assertFalse(q.motionFresh(now))
        assertEquals(Problem.HOLD,ControlGate.issue(q,Job("unlock"),now,true))
        val d=ble(q,"drive_state","shift_state" to "P","speed" to 0)
        assertTrue(d.motionFresh(now))
        assertEquals(Problem.STALE,ControlGate.issue(d,Job("unlock"),now,true))
        val z=ble(d,"vehicle_state","locked" to true)
        assertNull(ControlGate.issue(z,Job("unlock"),now,true))
        assertEquals(Problem.STALE,ControlGate.issue(z,Job("heat"),now,true))
        val disconnect=z.copy(source=Source.CACHE)
        assertEquals(setOf(RadioField.CABIN),ble(disconnect,"climate_state","is_climate_on" to true).localFields)
    }
    @Test fun snapshotOnlyStoresTelemetry(){
        val u=mapJson("status" to "available","version" to "2026.40","unknown" to "private")
        val item=mapJson("timestamp" to now,"car_version" to "2026.39","software_update" to u,"media_info" to "private",
            "locked" to true,"latitude" to 50.55,"vin" to "private","secret" to "private")
        val j=VehicleCodec.snapshot(mapJson("charge_state" to item.put("battery_level",58),"vehicle_state" to item,
            "climate_state" to item.put("inside_temp",11),"display_name" to "private","location_data" to item))
        assertFalse(listOf("private","50.55","vin","media_info","location_data","secret").any{it in j.toString()})
        assertEquals(58,j.getJSONObject("charge_state").getInt("battery_level"))
        assertEquals("2026.40",car(j).update.version)
    }
    @Test fun matchesAppleGenerationsAndEquipment(){
        fun fit(family:Char,motor:Char='0',year:Char='N',vararg data:Pair<String,String>)=
            VehicleCodec.inferred(vin.toCharArray().apply{this[3]=family;this[7]=motor;this[9]=year}.concatToString(),mapJson(*data))
        assertEquals("classic3" to "performance",fit('3','C'))
        assertEquals("highland" to "performance",fit('3','T'))
        assertEquals("originalY" to "base",fit('Y','0','S',"wheel_type" to "Gemini19"))
        assertEquals("standardY" to "base",fit('Y','0','T',"car_type" to "Juniper Standard"))
        assertEquals("longY" to "base",fit('Y','0','T',"car_type" to "Model Y L"))
        assertEquals("juniper" to "performance",fit('Y','F','S'))
        assertEquals("refreshX" to "plaid",fit('X','6'))
        assertEquals("refreshS" to "plaid",fit('S','0','N',"trim_badging" to "Plaid+"))
        assertEquals("classicS" to "base",fit('S','0','K',"vehicle_name" to "Plaid"))
        assertEquals("truck" to "beast",fit('C','E'))
    }
}
