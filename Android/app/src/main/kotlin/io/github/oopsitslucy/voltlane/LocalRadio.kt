package io.github.oopsitslucy.voltlane

import android.os.SystemClock
import kotlinx.coroutines.*
import kotlinx.coroutines.Job as Task
import org.json.JSONObject
import java.io.IOException
import androidx.compose.runtime.*
import kotlin.math.*

private fun elapsed()=SystemClock.elapsedRealtime()
private class RadioResult(val code:Int,val payload:JSONObject?=null)
private class LocalAction(val job:Job,val vin:String,val allowed:()->Boolean) {
    val result=CompletableDeferred<Problem?>()
    var committed=false
    fun lost(){result.complete(if(committed)Problem.UNKNOWN else Problem.NETWORK)}
}

/** One owner serialises the Tesla SDK's typed read and one-use action sessions.
 * The registration offer is never repeated on reconnect. An unauthenticated
 * VCSEC response cannot mark a key as paired. */
class LocalRadio(private val h:DriveHub){
    private val g get()=h.g
    private var running:Task?=null
    private var write:LocalAction?=null
    private var epoch=0L
    private var pairingUntil=0L
    private var offerSent=false
    private var refreshAt=0L
    private var requested=mutableSetOf<Int>()
    private var peerVIN=""
    private var keyID=""
    private var driver=false
    var pairing by mutableStateOf(false)
        private set
    var detail by mutableStateOf("")
        private set
    val enabled get()=g.bool("ble")
    val active get()=running?.isActive==true
    val usable get()=g.link==Link.READY && active && h.vin==peerVIN && !pairing && g.car.source==Source.BLUETOOTH
    val canSend get()=usable && driver && g.bool("bleControl")
    fun stop(){
        epoch++
        running?.cancel();running=null
        write?.lost();write=null
        pairing=false;pairingUntil=0;offerSent=false;requested.clear();detail="";peerVIN=""
        g.link=Link.OFF
        if(g.car.source==Source.BLUETOOTH)h.lostLocal()
    }
    fun refresh(kind:Int?=null){if(kind!=null)requested.add(kind)else{refreshAt++;requested.addAll(listOf(1,4,2,3,6))}}
    fun begin(pair:Boolean=false){
        stop()
        if(!enabled || g.route !in listOf(Route.FLEET,Route.LOCAL))return
        if(!Discovery.allowed(g.app)){g.link=Link.PERMISSION;return}
        if(!VehicleCodec.keyCapable(h.vin)||!RadioNative.loaded){g.link=Link.UNSUPPORTED;return}
        val token=epoch
        peerVIN=h.vin
        driver=h.driver
        keyID=DeviceKeys.local(peerVIN,driver)
        if(pair){
            if(!g.foreground)return
            try{h.keys.create(keyID)}catch(_:Exception){g.link=Link.NOKEY;Trace.event(EventCode.STORAGE_ERROR);return}
            pairing=true
            pairingUntil=elapsed()+135000
        }
        if(!h.keys.present(keyID)){g.link=Link.NOKEY;return}
        running=g.scope.launch{
            var failures=0
            while(isActive && token==epoch && peerVIN==h.vin){
                if(pairing&&elapsed()>pairingUntil){endPair(t("Bestätigung abgelaufen. Schlüssel im Auto prüfen.","Confirmation timed out. Check the key in your car."));break}
                try {
                    g.link=if(pairing && offerSent)Link.APPROVE else Link.SEARCH
                    Trace.event(EventCode.RADIO_SCAN)
                    val d=Discovery.find(g.app,peerVIN,pairing||failures==0&&g.foreground)
                    g.link=Link.CONNECT
                    RadioLink().use{l->
                        l.connect(g.app,d)
                        g.link=Link.VERIFY
                        runPeer(l)
                    }
                    failures=0
                }catch(e:Exception) {
                    if(e is CancellationException && e !is TimeoutCancellationException)throw e
                    if(token!=epoch)break
                    val problem=e.problem()
                    when{
                        e is SecurityException->{g.link=Link.PERMISSION;Trace.event(EventCode.RADIO_DENIED);break}
                        problem==Problem.UNSUPPORTED->{g.link=Link.UNSUPPORTED;break}
                        problem==Problem.ASLEEP->{g.link=Link.SLEEP;Trace.event(EventCode.RADIO_REST)}
                        problem==Problem.KEY || problem==Problem.DENIED->{
                            Trace.event(EventCode.RADIO_UNPAIRED)
                            if(!pairing){g.link=Link.REJECTED;break}
                            g.link=Link.APPROVE
                        }
                        else->{
                            val searching=g.link==Link.SEARCH
                            if(!searching)g.link=if(pairing && offerSent)Link.APPROVE else Link.LOST
                            Trace.event(if(problem==Problem.TIMEOUT)EventCode.RADIO_TIMEOUT else EventCode.RADIO_LOST)
                            failures++
                        }
                    }
                }finally{
                    if(token==epoch){
                        write?.lost();write=null
                        if(g.car.source==Source.BLUETOOTH)h.lostLocal()
                    }
                }
                delay(when{pairing->3300L;g.link==Link.SLEEP->65000L;failures>4->33000L;else->8000L})
            }
            if(token==epoch){pairing=false;write?.lost();write=null}
        }
    }
    private fun endPair(message:String) {
        pairing=false;pairingUntil=0;g.link=Link.REJECTED;detail=message
        g.toast(message)
    }
    private suspend fun runPeer(l:RadioLink) {
        // Own the native reader for exactly this GATT connection. A cancelled
        // connection must never release the reader opened by its successor.
        var handle=h.keys.handle(keyID,peerVIN)
        try {
            var deadline=0L
            while(true){
                currentCoroutineContext().ensureActive()
                val status=read(l,handle,0)
                if(status.code==-2)throw Failure(Problem.ASLEEP)
                if(status.payload?.flag("awake")!=true)throw IOException()
                deadline=elapsed()+10000
                val proof=read(l,handle,7)
                if(proof.code==-11)break
                if(!pairing || elapsed()>=pairingUntil){
                    if(proof.code in listOf(-7,-8,-9))throw Failure(Problem.KEY)
                    throw IOException()
                }
                if(!offerSent){
                    if(!g.foreground || proof.code !in listOf(-7,-8,-9,-4))throw IOException()
                    val offer=RadioNative.offer(h.keys.public(keyID),driver)?:throw Failure(Problem.UNSUPPORTED)
                    offerSent=true
                    g.link=Link.APPROVE;Trace.event(EventCode.RADIO_OFFER)
                    l.send(offer){pairing && g.foreground && elapsed()<pairingUntil}
                }
                g.link=Link.APPROVE
                val pause=elapsed()+3650L
                while(elapsed()<pause){
                    val packet=l.poll()?:continue
                    when(RadioNative.pump(5,handle,packet,packet.size)){
                        1->{endPair(t("Die Schlüsselliste im Auto ist voll.","The key list in the car is full."));throw Failure(Problem.KEY)}
                        2->{endPair(t("Kartenbestätigung abgelaufen","Key card confirmation expired"));throw Failure(Problem.KEY)}
                        3->{endPair(t("Das Fahrzeug meldet ein Problem mit dem Schlüssel.","The car reported a key issue."));throw Failure(Problem.KEY)}
                    }
                }
                val next=h.keys.handle(keyID,peerVIN)
                RadioNative.close(handle,true)
                handle=next
            }
            Trace.event(EventCode.RADIO_PROOF)
            if(pairing){
                pairing=false
                detail=t("Schlüssel bestätigt","Key verified")
                g.toast(detail)
            }
            g.link=Link.ADDED
            val stamps=LongArray(10)
            var seen=refreshAt
            var idleAt=elapsed()
            var failures=0
            var lastSample=elapsed()
            while(l.live) {
                currentCoroutineContext().ensureActive()
                val ts=elapsed()
                val action=write
                if(action!=null) {
                    try {
                        val verdict=control(l,action)
                        action.result.complete(verdict)
                        if(verdict==null){stamps.fill(0);idleAt=elapsed();requested.addAll(listOf(4,2,3,1))}
                    }finally{action.lost();if(write===action)write=null}
                    continue
                }
                if(seen!=refreshAt){idleAt=ts;seen=refreshAt}
                if(ts>=deadline){
                    val status=read(l,handle,0)
                    if(status.code==-2)throw Failure(Problem.ASLEEP)
                    if(status.payload?.flag("awake")!=true)throw IOException()
                    deadline=elapsed()+10000
                }
                val c=g.car
                val moving=c.motionFresh(timeMs())&&c.moving
                val busy=moving || (c.occupied==true&&timeMs()-c.bodyAt<12500) || (c.charging==true&&timeMs()-c.chargeAt<20000) ||
                    (c.climate==true&&timeMs()-c.climateAt<20000)
                if(busy)idleAt=ts
                if(ts-idleAt>60000L){
                    g.link=Link.SLEEP;Trace.event(EventCode.RADIO_REST)
                    return
                }
                if(ts-lastSample>23500)throw IOException()
                val bg=!g.foreground
                val viewing=g.page
                val cycles=linkedMapOf(
                    1 to (if(moving && !bg)780L else if(bg)4800L else 2100L),
                    4 to (if(bg)7000L else if(viewing==Page.DOORS)1400L else 3800L),
                    2 to (if(viewing==Page.CLIMATE && !bg)2450L else 8400L),
                    3 to (if(c.charging==true && !bg)4450L else 10500L),
                    6 to 3600000L,5 to 120000L,9 to 300000L)
                if(viewing==Page.MEDIA && !bg)cycles[8]=2500L
                val kind=requested.firstOrNull()?.also{requested.remove(it)}?:
                    cycles.entries.firstOrNull{(i,_)->stamps[i]==0L}?.key?:
                    cycles.entries.filter{(i,rate)->ts-stamps[i]>=rate}.maxByOrNull{(i,rate)->(ts-stamps[i]).toDouble()/rate}?.key
                if(kind==null){delay(120);continue}
                val res=read(l,handle,kind)
                stamps[kind]=elapsed()
                when {
                    res.payload!=null->{
                        val result=VehicleCodec.read(res.payload,Source.BLUETOOTH,peerVIN,g.car)
                        val section=when(kind){1->"drive_state";4->"vehicle_state";2->"climate_state";3->"charge_state";else->""}
                        val now=timeMs()
                        val stamp=VehicleCodec.time(res.payload.optJSONObject(section)?.optLong("timestamp")?:0,now)
                        val accepted=when(kind){1->result.movementAt;4->result.bodyAt;2->result.climateAt;3->result.chargeAt;else->0L}
                        if(stamp>0 && stamp==accepted && now-stamp in 0..20000L) {
                            if(g.link!=Link.READY)Trace.event(EventCode.RADIO_FRAME)
                            g.link=Link.READY;lastSample=elapsed()
                        }
                        if(g.link==Link.READY)h.accept(result)
                        failures=0
                    }
                    res.code==-2->throw Failure(Problem.ASLEEP)
                    res.code==-3->{deadline=0L}
                    res.code in listOf(-8,-9)->throw Failure(Problem.KEY)
                    res.code in listOf(-6,-7,-10,-12)->{stamps[kind]=elapsed()+30000}
                    else->{failures++;if(failures>=3)throw IOException()}
                }
            }
            throw IOException()
        } finally {
            RadioNative.close(handle,true)
        }
    }
    private suspend fun read(l:RadioLink,handle:Long,kind:Int):RadioResult=withTimeout(8800){
        while(RadioNative.begin(handle,kind)!=1)delay(12)
        val data=ByteArray(16384)
        while(true){
            currentCoroutineContext().ensureActive()
            when(val n=RadioNative.pump(0,handle,data,0)){
                0->{val msg=l.poll()?:continue;RadioNative.pump(3,handle,msg,msg.size)}
                in 1..data.size->l.send(data.copyOf(n))
                in 65537..81920->return@withTimeout RadioResult(n,JSONObject(String(data,0,n-65536,Charsets.UTF_8)))
                else->return@withTimeout RadioResult(n)
            }
        }
        @Suppress("UNREACHABLE_CODE") throw IOException()
    }
    suspend fun send(job:Job,permitted:()->Boolean) {
        if(!canSend || !job.supportsRadio || write!=null || !permitted())throw Failure(Problem.STALE)
        val action=LocalAction(job,peerVIN,permitted)
        write=action
        try{
            val problem=withTimeout(22000){action.result.await()}
            if(problem!=null)throw Failure(problem)
        }catch(e:TimeoutCancellationException){throw Failure(if(action.committed)Problem.UNKNOWN else Problem.TIMEOUT)}
        finally{action.result.cancel();if(write===action)write=null}
    }
    private suspend fun control(l:RadioLink,action:LocalAction):Problem? {
        fun allowed()=action.result.isActive && action.allowed() && action.vin==peerVIN && canSend
        if(!allowed())return Problem.STALE
        val id=h.keys.handle(keyID,action.vin,action.job,true)
        val buf=ByteArray(16384)
        try{
            while(allowed()){
                val n=RadioNative.pump(1,id,buf,0)
                when(n){
                    0->{val msg=l.poll()?:continue;RadioNative.pump(4,id,msg,msg.size)}
                    65536->return if(action.committed)null else Problem.UNKNOWN
                    in 1..buf.size->l.send(buf.copyOf(n),::allowed)
                    in 131073..147456->{
                        if(action.committed)return Problem.UNKNOWN
                        action.committed=true
                        l.send(buf.copyOf(n-131072),::allowed)
                    }
                    -2->return Problem.KEY
                    -3->return Problem.REFUSED
                    else->return if(action.committed)Problem.UNKNOWN else Problem.NETWORK
                }
            }
            return if(action.committed)Problem.UNKNOWN else Problem.STALE
        }finally{buf.fill(0);RadioNative.close(id,false)}
    }
}
