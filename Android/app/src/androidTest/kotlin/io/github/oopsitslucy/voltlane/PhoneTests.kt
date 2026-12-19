package io.github.oopsitslucy.voltlane

import org.junit.*
import org.junit.Assert.*
import org.json.*

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Color
import android.os.SystemClock
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.runner.RunWith
import java.net.*
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/** Use only on an isolated emulator. No login, network service or car is required. */
@RunWith(AndroidJUnit4::class)
class PhoneTests{
    private val app get()=InstrumentationRegistry.getInstrumentation().targetContext.app
    private val vin="0003"+"0".repeat(5)+"N"+"0".repeat(7)
    private val rims get()=JSONArray(app.assets.open("wheels.json").bufferedReader().use{it.readText()}).list{Rim(it.str("id"),it.str("title"),it.str("tint"),it.str("form"))}
    @Test fun signInAcceptsOnlyTheCurrentAndroidCallback(){
        val flow=SignIn("test-client","testing","example.org",false,false,false)
        val address=flow.uri()
        assertEquals("auth.tesla.com",address.host)
        assertEquals(Fleet.CALLBACK,address.getQueryParameter("redirect_uri"))
        assertEquals("S256",address.getQueryParameter("code_challenge_method"))
        assertEquals(flow.verifier.toByteArray().sha256().url64(),address.getQueryParameter("code_challenge"))
        assertFalse(address.toString().contains(flow.secret))
        val state=requireNotNull(address.getQueryParameter("state"))
        val callback=android.net.Uri.parse(Fleet.CALLBACK).buildUpon()
            .appendQueryParameter("code","dummy").appendQueryParameter("state",state).build()
        assertTrue(flow.accepts(callback))
        assertFalse(flow.accepts(callback.buildUpon().authority("other").build()))
        assertFalse(flow.accepts(callback.buildUpon().appendQueryParameter("state",state).build()))
        assertFalse(flow.accepts(callback.buildUpon().fragment("unexpected").build()))
        assertFalse(SignIn("test-client","testing","example.org",false,false,false).accepts(callback))
    }
    @Test fun encryptedVault(){
        val v=app.vault
        val id="test-only-profile"
        try{
            v.put(id,"test-only-value")
            assertEquals("test-only-value",v.read(id))
            assertTrue(app.getSharedPreferences("sealed-v1",0).all.values.none{"test-only-value" in it.toString()})
        }finally{v.remove(id)}
        assertNull(v.read(id))
    }
    @Test fun linkedNativeSDKCanPrepareUnsentFrames(){
        assertTrue("native bridge",RadioNative.loaded)
        val k=DeviceKeys(app.vault)
        val id="test-only-key"
        k.create(id)
        try{
            val pub=k.public(id)
            assertEquals(65,pub.size)
            val readOffer=requireNotNull(RadioNative.offer(pub,false))
            val driverOffer=requireNotNull(RadioNative.offer(pub,true))
            assertTrue(readOffer.isNotEmpty())
            assertFalse(driverOffer.contentEquals(readOffer))
            assertNull(RadioNative.offer(ByteArray(0),true))
            val p=Plan(id=22,local=false,lat=1.0,lon=2.0,location="Abfahrt 🌟")
            val prepared=k.handle(id,vin,Job("addPrecondition",plan=p))
            RadioNative.close(prepared,false)
            for(mode in 0..2) {
                val h=k.handle(id,vin,if(mode==0)null else Job("heat"),mode==1)
                try{
                    val data=ByteArray(if(mode==2)100000 else 16384)
                    if(mode==0)assertEquals(1,RadioNative.begin(h,0))
                    val limit=SystemClock.elapsedRealtime()+5000L
                    var length=0
                    while(length==0 && SystemClock.elapsedRealtime()<limit) {
                        length=RadioNative.pump(mode,h,data,0)
                        if(length==0)Thread.sleep(12)
                    }
                    assertTrue("mode $mode, reply $length",length in 1..data.size)
                    assertTrue(data.take(length).any{it.toInt()!=0})
                }finally{RadioNative.close(h,mode==0)}
            }
        }finally{app.vault.remove(id)}
    }
    @Test fun imageProcessingAndPrivateSync(){
        val bitmap=Bitmap.createBitmap(900,900,Bitmap.Config.ARGB_8888)
        val canvas=Canvas(bitmap)
        val pen=Paint(Paint.ANTI_ALIAS_FLAG).apply{color=Color.LTGRAY; strokeWidth=60f}
        canvas.drawColor(Color.DKGRAY)
        repeat(5){
            canvas.drawLine(450f,450f,450f,115f,pen);canvas.rotate(72f,450f,450f)
        }
        pen.style=Paint.Style.STROKE;pen.strokeWidth=10f;canvas.drawCircle(450f,450f,342f,pen)
        val a=WheelLab.analyze(bitmap,Fit())
        assertEquals(5,a.n)
        val form=WheelLab.shape(a.n,a.phi,a.width,a.curve,19,45,true,true)
        assertTrue(WheelLab.valid(form))
        val time=System.currentTimeMillis()
        val wire=PreferenceWire(rims)
        for(compact in listOf(false,true)){
            val crop=makePlate(bitmap,compact,1.35f,.2f,.4f)
            assertTrue(validPlate(crop,compact))
            assertFalse(validPlate(crop,!compact))
            val look=Look(compact=compact,plateMode="picture",pixels=crop,wheel="photo",photoWheel=form)
            val data=wire.capture(Preferences(look),emptyMap(),true,time)
            val restored=wire.apply(wire.decode(wire.encode(data),time),Look()).look
            assertEquals(crop,restored.pixels)
            assertEquals("photo",restored.wheel)
            assertTrue(WheelLab.valid(restored.photoWheel))
            val pub=DesignCodec.export(look,rims).toString()
            assertFalse(pub.contains("pixels") || pub.contains("image") || pub.contains(crop))
        }
        bitmap.recycle()
    }
    @Test fun noSensitiveDataInDiagnosticReport(){
        val privateSlot="test-diagnostic"
        try{
            app.vault.put(privateSlot,"never-in-a-diagnostic $vin")
            Trace.enable(app,true)
            repeat(175){Trace.event(if(it%2==0)EventCode.RADIO_SCAN else EventCode.SCREEN_CAR)}
            val s=Trace.report(app,false)
            assertTrue(s.contains("hidden"))
            assertFalse(s.contains("never-in-a-diagnostic") || s.contains(vin) || s.contains("://"))
            val eventLines=s.lineSequence().filter{it.startsWith("-")}.toList()
            assertEquals(160,eventLines.size)
            assertTrue(eventLines.all{it.matches(Regex("""-\d+s  [A-Z_]+"""))})
            Trace.enable(app,false)
            Trace.event(EventCode.RADIO_LOST)
            assertTrue(Trace.report(app,false).lineSequence().none{it.startsWith("-")})
        }finally{Trace.enable(app,true);app.vault.remove(privateSlot)}
    }
    @Test fun localSecureSyncUnderAndroidRuntime(){
        val ip=InetAddress.getLoopbackAddress()
        val key=PeerSecret.from(ByteArray(32){(it*2).toByte()},"demo").key
        val executor=Executors.newSingleThreadExecutor()
        try{
            ServerSocket(0,1,ip).use{listener->
                listener.soTimeout=5000
                val result=executor.submit<String>{
                    listener.accept().use{s->PeerTls.open(s,key,true).use{server->
                        val m=server.receive().decodeToString()
                        server.send("ok".toByteArray())
                        m
                    }}
                }
                Socket(ip,listener.localPort).use{s->PeerTls.open(s,key,false).use{client->
                    client.send("hello".toByteArray())
                    assertEquals("ok",client.receive().decodeToString())
                }}
                assertEquals("hello",result.get(8,TimeUnit.SECONDS))
            }
        }finally{executor.shutdownNow()}
    }
}
