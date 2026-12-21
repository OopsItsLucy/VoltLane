package io.github.oopsitslucy.voltlane

import org.junit.*
import org.junit.Assert.*
import org.json.*

import java.io.File
import java.net.InetAddress
import java.net.Socket
import java.net.ServerSocket
import java.util.concurrent.TimeUnit
import java.util.concurrent.Executors
import java.util.Base64

class InterchangeTests {
    private val dir=File("src/main/assets")
    private val rims=JSONArray(dir.resolve("wheels.json").readText()).let{catalog->
        List(catalog.length()){i->with(catalog.getJSONObject(i)){Rim(str("id"),str("title"),str("tint"),str("form"))}}
    }
    private val wire=PreferenceWire(rims)
    private val now=1800000000000L
    private val phone=Look(nick="Test / Phone",plate="DEMO 15",paint="BA4D32",goal=24000)
    private val tablet=Look(nick="Other",paint="004433",satin=true)
    private fun capture(l:Look,p:Boolean=true)=wire.capture(Preferences(l),emptyMap(),p,now)
    private fun apply(data:ByteArray)=wire.apply(wire.decode(data,now),Look()).look
    @Test fun compatibleWithPublishedLooks(){
        val designs=dir.resolve("designs").listFiles()!!.filter{it.extension=="json"}
        assertEquals(4,designs.size)
        designs.forEach{
            val target=DesignCodec.load(JSONObject(it.readText()),phone,rims)
            assertEquals(target,DesignCodec.load(DesignCodec.export(target,rims),phone,rims))
            assertEquals(phone.plate,target.plate)
            assertEquals(phone.nick,target.nick)
        }
    }
    @Test fun publicDesignIncludesNoPersonalFields(){
        val style=phone.copy(pixels="hiddenPixels",plateMode="picture",hiddenPlate=true,language="fr")
        val obj=DesignCodec.export(style,rims)
        assertFalse(listOf(phone.nick,phone.plate,"hiddenPixels","hiddenPlate","language","pixels","plate").any{it in obj.toString()})
        assertFalse(obj.has("nick"))
        obj.put("shortcuts",JSONArray(listOf("lock","lock","climate","charge")))
        assertTrue(runCatching{DesignCodec.load(obj,Look(),rims)}.isFailure)
    }
    @Test fun allFactoryRimsAndTrimsRoundTrip(){
        assertEquals(52,rims.size)
        assertEquals(22,models.sumOf{it.variants.size})
        assertEquals(50,wheelFamilies.size)
        rims.forEach{r->
            val l=phone.copy(wheel=r.id)
            assertEquals(l,apply(wire.encode(capture(l))))
        }
        models.forEach{model->model.variants.forEach{variant->
            val l=phone.copy(calipers="A20156").choose(model,variant)
            assertEquals("A20156",l.calipers)
            assertEquals(l,Look.read(l.asJson()))
            assertEquals(model.family,wheelFamilies[l.displayedWheel])
            assertEquals(if(variant in setOf("performance","plaid"))"D72129" else "DCE0E5",l.factoryBrake)
            assertEquals(l,apply(wire.encode(capture(l))))
        }}
    }
    @Test fun tintAndOlderDesignFrames(){
        val custom=phone.copy(calipers="E8326F")
        val exported=DesignCodec.export(custom,rims)
        assertEquals("E8326F",DesignCodec.load(exported,phone,rims).calipers)
        assertEquals("E8326F",apply(wire.encode(capture(custom))).calipers)
        val frame=JSONObject(wire.encode(capture(custom)).decodeToString())
        frame.remove("calipers")
        assertEquals("",apply(frame.toString().encodeToByteArray()).calipers)
        assertTrue(runCatching{DesignCodec.load(exported.put("calipers","BAD"),phone,rims)}.isFailure)
        exported.remove("calipers")
        assertEquals("",DesignCodec.load(exported,custom,rims).calipers)
    }
    @Test fun conflictPolicyIsPerField(){
        val phoneData=capture(phone)
        val macData=capture(tablet,false)
        val first=wire.merge(phoneData,macData)
        assertEquals(phone.copy(satin=true),wire.apply(first,Look()).look)
        assertArrayEquals(wire.encode(first),wire.encode(wire.merge(macData,phoneData)))
        val newer=wire.capture(Preferences(tablet.copy(goal=12000)),macData,false,now)
        val final=wire.merge(first,newer)
        assertEquals(phone.copy(goal=12000,satin=true),apply(wire.encode(final)))
        assertArrayEquals(wire.encode(final),wire.encode(wire.merge(newer,final)))
    }
    @Test fun malformedOrExpandedSyncRejected(){
        fun reject(mod:(JSONObject)->Unit){
            val obj=JSONObject(wire.encode(capture(phone)).decodeToString())
            mod(obj)
            assertTrue(runCatching{apply(obj.toString().encodeToByteArray())}.isFailure)
        }
        reject{it.put("version",2)}
        reject{it.getJSONObject("items").put("secret","no")}
        reject{it.put("vehicle","no")}
        reject{it.getJSONObject("glass").put("tick",now+300001)}
        reject{it.getJSONObject("glass").put("value",Base64.getEncoder().encodeToString("101".toByteArray()))}
        reject{it.getJSONObject("items").remove("accent")}
        reject{it.getJSONObject("plateStyle").put("origin","device")}
        assertTrue(runCatching{wire.decode(ByteArray(32769),now)}.isFailure)
    }
    @Test fun provisionedProfilesAreSeparate(){
        val secret=ByteArray(32){(it+1).toByte()}
        val a=PeerSecret.from(secret,"demo")
        val b=PeerSecret.from(secret,"0003"+"0".repeat(5)+"N"+"0".repeat(7))
        assertNotEquals(a.service,b.service)
        assertTrue(a.service.matches(Regex("VL-[0-9a-f]{24}")))
        assertFalse(a.key.contentEquals(b.key))
        assertArrayEquals(a.key,PeerSecret.from(secret,"demo").key)
        assertTrue(runCatching{PeerSecret.from(ByteArray(32),"demo")}.isFailure)
    }
    @Test fun phoneAndComputerExchangeOverLocalTLS(){
        val serverKey=PeerSecret.from(ByteArray(32){(it+1).toByte()},"demo")
        val clientKey=PeerSecret.from(ByteArray(32){(it+1).toByte()},"demo")
        val worker=Executors.newSingleThreadExecutor()
        val ip=InetAddress.getLoopbackAddress()
        try {
            ServerSocket(0,1,ip).use{listener->
                listener.soTimeout=5000
                val result=worker.submit<Look>{
                    listener.accept().use{sock->PeerTls.open(sock,serverKey.key,true).use{server->
                        val fromPhone=wire.decode(server.receive(),now)
                        val canonical=wire.encode(wire.merge(capture(tablet,false),fromPhone))
                        server.send(canonical)
                        apply(canonical)
                    }}
                }
                Socket(ip,listener.localPort).use{sock->PeerTls.open(sock,clientKey.key,false).use{client->
                    assertTrue(runCatching{client.send(ByteArray(32769))}.isFailure)
                    client.send(wire.encode(capture(phone)))
                    assertEquals(phone.copy(satin=true),apply(client.receive()))
                }}
                assertEquals(phone.copy(satin=true),result.get(8,TimeUnit.SECONDS))
                assertArrayEquals(serverKey.key,clientKey.key)
            }
        }finally{worker.shutdownNow()}
    }

    @Test fun privateLocalAddressesOnly(){
        fun allowed(address:String,prefix:Int=24)=localPeer(InetAddress.getByName("192.168.10.22"),prefix,InetAddress.getByName(address))
        assertTrue(allowed("192.168.10.24"))
        assertTrue(allowed("192.168.11.24",23))
        assertFalse(allowed("192.168.11.24"))
        assertFalse(allowed("192.168.10.22"))
        assertFalse(allowed("192.168.10.130",25))
        assertFalse(allowed("127.0.0.1"))
        assertFalse(allowed("2001:db8::1"))
        assertFalse(allowed("192.168.10.23",0))
        assertFalse(allowed("193.168.10.23",6))
    }
}
