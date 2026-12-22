package io.github.oopsitslucy.voltlane

import org.junit.*
import org.junit.Assert.*
import org.json.*

import java.time.*
import java.io.IOException
class VehicleTests{
    private val vin="0003"+"0".repeat(5)+"N"+"0".repeat(7)
    private val now=1800000000000L
    private fun car(src:Source=Source.CLOUD)=demoCar(now).copy(source=src,version="2026.40.4 xyz",update=Update("available","2026.44.2",100,0,1800,now))
    private fun read(obj:JSONObject,previous:Reading=Reading(),src:Source=Source.CLOUD)=VehicleCodec.read(obj,src,vin,previous,now)
    @Test fun earlyAndLateConsole(){
        val classic=Look()
        val previous=vin.replaceRange(9,10,"K")
        assertTrue(VehicleCodec.earlyConsole(classic,previous))
        assertFalse(VehicleCodec.earlyConsole(classic,vin))
        assertTrue(VehicleCodec.earlyConsole(classic.copy(earlyConsole=true),vin))
        assertFalse(VehicleCodec.earlyConsole(classic.copy(earlyConsole=false),previous))
        assertFalse(VehicleCodec.earlyConsole(classic.copy(series="highland",earlyConsole=true),previous))
        val forced=classic.copy(earlyConsole=false)
        assertFalse(VehicleCodec.earlyConsole(Look.read(forced.asJson()),previous))
        assertNull(Look.read(JSONObject()).earlyConsole)
    }
    @Test fun families(){
        assertEquals(17,vin.length);assertTrue(VehicleCodec.validVin(vin));assertFalse(VehicleCodec.validVin(vin+"x"))
        assertFalse(VehicleCodec.validVin(vin.replace('0','I')))
        assertEquals("classic3",VehicleCodec.vinBody(vin))
        val s=vin.replace('3','S').replace('N','G')
        assertFalse(VehicleCodec.keyCapable(s));assertTrue(VehicleCodec.keyCapable(s.replace('G','M')))
        assertEquals("highland",VehicleCodec.vinBody(vin.replace('N','S')))
        assertEquals("juniper",VehicleCodec.vinBody(vin.replace('N','T').replace('3','Y')))
        assertEquals("refreshX",VehicleCodec.vinBody(vin.replace('3','X')))
        assertEquals("truck",VehicleCodec.vinBody(vin.replace('3','C')))
        assertEquals(12,models.size)
    }
    @Test fun matchingWheelCodesStayInFamily(){
        fun wheel(body:String,name:String,caps:Boolean?=null)=VehicleCodec.appearance(
            mapJson("wheel_type" to name,"wheel_caps_on" to caps),body).wheel
        assertEquals("geminiCover",wheel("classic3","Gemini19"))
        assertEquals("geminiCoverY",wheel("originalY","Gemini19"))
        assertEquals("uberturbine21",wheel("originalY","Überturbine21"))
        assertEquals("photonCover",wheel("highland","Glider18"))
        assertEquals("photon",wheel("highland","Photon18",false))
        assertEquals("crossflowBare",wheel("juniper","Crossflow19",false))
        assertEquals("arachnidY",wheel("juniper","Arachnid21"))
        assertEquals("arachnidS",wheel("refreshS","Arachnid21"))
        assertEquals("turbineBlack22",wheel("refreshX","Turbine22Black"))
        assertEquals("cyber20",wheel("truck","Cyber20",false))
        assertEquals("",wheel("refreshX","Warp20"))
        assertEquals("",wheel("","Photon18"))
    }
    @Test fun rejectOtherVehicle(){
        assertThrows(IllegalArgumentException::class.java){read(mapJson("vin" to vin.reversed()))}
    }
    @Test fun timeDetection(){
        assertEquals(now,VehicleCodec.time(now/1000,now))
        assertEquals(0,VehicleCodec.time(1L,now))
        assertEquals(0,VehicleCodec.time(now+35000,now))
    }
    @Test fun correctConventions(){
        val obj=mapJson("drive_state" to mapJson("speed" to 50.0,"shift_state" to "R","timestamp" to now/1000,"odometer" to 200),
            "charge_state" to mapJson("charging_state" to "Charging","battery_level" to 49,"battery_range" to 162,"minutes_to_full_charge" to 30,
                "charge_rate" to 15,"timestamp" to now),
            "climate_state" to mapJson("climate_keeper_mode" to "camp","defrost_mode" to 1,"timestamp" to now,"seat_heater_right" to 3),
            "vehicle_state" to mapJson("timestamp" to now,"locked" to false,"df" to 1,"rp_window" to 1,"rt" to 0,"sentry_mode" to true,
                "media_info" to mapJson("audio_volume" to 3,"audio_volume_max" to 12,"audio_playback_status" to "playing")))
        val r=read(obj)
        assertEquals(80.4672,r.speed!!,.0001);assertEquals(321.8688,r.odometer!!,.001)
        assertTrue(r.moving);assertEquals("R",r.gear);assertEquals(true,r.charging)
        assertEquals(260.7137,r.range!!,.001);assertEquals(24.14,r.rate!!,.01);assertEquals(now+1800000,r.eta)
        assertEquals(false,r.locked);assertEquals(true,r.doors[0]);assertNull(r.doors[2]);assertEquals(true,r.anyWindow)
        assertEquals(3,r.keeper);assertEquals(true,r.defrost);assertEquals(3,r.heat[1])
        assertEquals(25.0,r.volume!!,.001);assertEquals(true,r.playing)
    }
    @Test fun missingIsNotParked(){
        val absent=mapJson("timestamp" to now)
        assertEquals("",read(mapJson("drive_state" to absent)).gear)
        absent.put("shift_state",JSONObject.NULL).put("speed",JSONObject.NULL)
        assertEquals("P",read(mapJson("drive_state" to absent)).gear)
        absent.put("speed",5);assertEquals("",read(mapJson("drive_state" to absent)).gear)
    }
    @Test fun radioPerSectionAge(){
        val d=car().copy(movementAt=now-120000,speed=66.0,gear="D",locked=false)
        val r=read(mapJson("charge_state" to mapJson("timestamp" to now,"battery_level" to 91)),d,Source.BLUETOOTH)
        assertEquals(91.0,r.battery!!,.0);assertFalse(r.motionFresh(now));assertEquals(false,r.locked)
        val newer=read(mapJson("drive_state" to mapJson("timestamp" to now,"speed" to 1.0,"shift_state" to "D")),r,Source.BLUETOOTH)
        assertTrue(newer.motionFresh(now));assertFalse(newer.motionFresh(now+5000))
        val late=read(mapJson("drive_state" to mapJson("timestamp" to now-6000,"speed" to 100.0)),newer,Source.BLUETOOTH)
        assertEquals(newer.speed,late.speed)
        val absent=read(mapJson("drive_state" to mapJson("speed" to 200)),newer,Source.BLUETOOTH)
        assertEquals(newer.speed,absent.speed)
    }
    @Test fun noLocationWithoutScope(){
        val drive=mapJson("timestamp" to now,"latitude" to 53.0,"longitude" to 12.0)
        val data=mapJson("drive_state" to drive)
        assertNull(read(data).latitude)
        assertEquals(53.0,VehicleCodec.read(data,Source.CLOUD,vin,now=now,location=true).latitude!!,.0)
    }
    @Test fun studioProjection(){
        val a=VehicleCodec.appearance(mapJson("exterior_color" to "PearlWhiteMultiCoat","wheel_type" to "Pinwheel18","wheel_caps_on" to false),"classic3")
        assertEquals("F3F6FC",a.paint);assertEquals("aero",a.wheel)
        val blank=VehicleCodec.appearance(JSONObject(),"classic3")
        assertNull(blank.trim);assertTrue(blank.wheel.isEmpty());assertNull(blank.spoiler)
    }
    @Test fun awakeRequired(){
        val j=Job("unlock")
        assertEquals(Problem.STALE,ControlGate.issue(car(Source.CACHE),j,now,false))
        assertEquals(Problem.HOLD,ControlGate.issue(car().copy(gear="D"),j,now,false))
        assertEquals(Problem.HOLD,ControlGate.issue(car().copy(movementAt=now-90000),j,now,false))
        assertEquals(Problem.STALE,ControlGate.issue(car().copy(status="offline"),j,now,false))
        assertEquals(Problem.STALE,ControlGate.issue(car().copy(locked=false),j,now,false))
        assertEquals(Problem.STALE,ControlGate.issue(car().copy(bodyAt=now-60000),j,now,false))
        assertNull(ControlGate.issue(car(),j,now,false))
    }
    @Test fun safetyMatrix(){
        assertEquals(Priority.AUTH,Job("drive").priority);assertFalse(Job("drive").supportsRadio)
        assertFalse(Job("scheduleFirmware").supportsRadio);assertEquals(Priority.AUTH,Job("scheduleFirmware").priority)
        assertEquals(Priority.WARNING,Job("trunk").priority)
        val r=car(Source.BLUETOOTH).copy(localFields=RadioField.entries.toSet())
        assertEquals(Problem.UNSUPPORTED,ControlGate.issue(r,Job("garage"),now,true))
        assertEquals(Problem.STALE,ControlGate.issue(r,Job("frunk"),now,false))
        assertEquals(Problem.STALE,ControlGate.issue(r.copy(climate=true,keeper=2),Job("off"),now,true))
        assertNull(ControlGate.issue(r.copy(climate=true,keeper=2),Job("off",cause="keeperOff"),now,true))
        assertEquals(Problem.STALE,ControlGate.issue(r,Job("amps",48.0),now,true))
        assertEquals(Problem.STALE,ControlGate.issue(r.copy(trunk=true),Job("trunk"),now,true))
    }
    @Test fun approvalFence(){
        val r=Review(Job("wake"),now,vin,Route.FLEET,true,"id")
        assertTrue(ControlGate.validReview(r,vin,Route.FLEET,now,"id"))
        assertFalse(ControlGate.validReview(r,vin,Route.FLEET,now+90001,"id"))
        assertFalse(ControlGate.validReview(r,vin,Route.LOCAL,now,"id"))
        assertFalse(ControlGate.validReview(r,vin,Route.FLEET,now,"another"))
        assertFalse(ControlGate.validReview(r,vin.replace("3","Y"),Route.FLEET,now,"id"))
    }
    @Test fun firmwareAuthorisation(){
        val j=Job("scheduleFirmware",version="2026.44.2")
        assertNull(ControlGate.issue(car(),j,now,false))
        val c=car()
        listOf(c.copy(keeper=null),c.copy(keeper=3),c.copy(movementAt=now-60000),
            c.copy(gear="R"),c.copy(update=c.update.copy(stamp=now-35000)),c.copy(update=c.update.copy(state="downloading")),
            c.copy(version=j.version),c.copy(version="2026.50.0"),c.copy(update=c.update.copy(version="2026.44.3")),c.copy(source=Source.CACHE)
        ).forEach{assertNotNull(ControlGate.issue(it,j,now,false))}
        assertTrue(ControlGate.newer("2026.10.3","2026.9.4"));assertFalse(ControlGate.newer("bad","2026.1"))
    }
    @Test fun scheduleRules(){
        val monday=LocalDateTime.of(2026,12,14,7,30)
        assertEquals(monday,Plan(mask=2).next(monday.minusMinutes(1)))
        assertEquals(monday.plusWeeks(1),Plan(mask=2).next(monday))
        val overnight=Plan(charge=true,mask=62,start=1320,end=360)
        assertTrue(overnight.valid)
        assertFalse(overnight.copy(start=360).valid)
        assertFalse(Plan(mask=0).valid)
        assertFalse(Plan(temperature=41.0).valid)
        val slot=mapJson("id" to 200,"enabled" to true,"precondition_time" to 450,"latitude" to 10,"longitude" to 3,"days_of_week" to "MON,TUE,WED,THU,FRI")
        val r=read(mapJson("preconditioning_schedule_data" to mapJson("precondition_schedules" to JSONArray().put(slot))))
        assertTrue(r.plans.single().hasPoint);assertFalse(r.plans.single().local);assertEquals(62,r.plans.single().mask)
    }
    @Test fun liveNotificationsExpire(){
        val c=car().copy(climate=true,left=22.0,inside=14.0,charging=false)
        fun shown(r:Reading,stamp:Long=now):Boolean{
            if(r.demo || r.source==Source.EMPTY)return false
            return ActivityPolicy.hasClimate(r,stamp)
        }
        assertTrue(shown(c));assertFalse(shown(c.copy(inside=22.0)));assertFalse(shown(c.copy(gear="D")));assertFalse(shown(c.copy(occupied=true)))
        assertFalse(shown(c,now+120000));assertTrue(shown(c.copy(inside=22.0,keeper=2)))
        assertFalse(shown(c.copy(source=Source.BLUETOOTH),now+56000))
    }
    @Test fun reportWindows(){
        val today=LocalDate.of(2026,12,18)
        val all=List(95){TripDay(today.minusDays(it.toLong()),it.toDouble())}
        for(n in listOf(7,14,30)){
            val a=TripPeriod.select(all,n,0,today);val b=TripPeriod.select(all,n,1,today)
            assertEquals(n,a.samples.size);assertEquals(a.start.minusDays(1),b.end)
            assertEquals(today,a.end);assertEquals(n*n.toDouble(),b.total-a.total,.0)
            assertEquals(0,TripPeriod.select(all,n,-1,today).offset)
        }
        val week=TripPeriod.select(all,0,0,today)
        assertEquals(DayOfWeek.MONDAY,week.start.dayOfWeek);assertEquals(DayOfWeek.SUNDAY,week.end.dayOfWeek)
        assertNull(week.lookup(week.end))
    }
    @Test fun invalidDrivingReport(){
        val entry=mapJson("date" to "2026-01-02","km" to 77)
        val j=mapJson("daily" to JSONArray().put(entry),"yearKm" to 1800,"forecast" to 16200,"odometer" to 40000)
        val r=Reports.parse(j,null,now)
        assertEquals(77.0,r.days.first().km,.0)
        assertEquals(r,Reports.parse(Reports.encode(r),null,now))
        j.getJSONArray("daily").put(entry)
        assertThrows(IllegalArgumentException::class.java){Reports.parse(j,null,now)}
    }
    @Test fun gattFraming(){
        val cases=listOf(byteArrayOf(1),ByteArray(1683){it.toByte()},ByteArray(16384){(it*11).toByte()})
        for(mtu in listOf(20,244,512)){
            val packets=cases.flatMap{Framing.chunks(it,mtu)}
            assertTrue(packets.all{it.size<=mtu})
            val data=packets.fold(java.io.ByteArrayOutputStream()){o,b->o.apply{write(b)}}.toByteArray()
            val frames=Framing()
            val out=mutableListOf<ByteArray>()
            for(i in data.indices step 137)frames.receive(data.copyOfRange(i,minOf(data.size,i+137))){out.add(it)}
            assertEquals(3,out.size);cases.indices.forEach{assertArrayEquals(cases[it],out[it])}
        }
        assertThrows(IOException::class.java){Framing().receive(byteArrayOf(0,0)){}}
    }
    @Test fun scanFilter(){
        val name=Discovery.beacon(vin)
        assertTrue(Discovery.matches(name,name.lowercase()))
        assertFalse(Discovery.matches(name,null))
        assertFalse(Discovery.matches(name,name.dropLast(1)+"A"))
        assertFalse(Discovery.matches(name,"Tesla Model 3"))
    }
}
