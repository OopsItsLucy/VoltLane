package io.github.oopsitslucy.voltlane

import android.net.*
import android.content.Context
import android.net.nsd.*
import androidx.compose.runtime.*
import java.io.IOException
import java.net.*
import kotlinx.coroutines.*
import kotlinx.coroutines.Job as Task
import kotlinx.coroutines.channels.Channel
import java.util.concurrent.atomic.AtomicBoolean

internal fun localPeer(local:InetAddress,prefix:Int,remote:InetAddress):Boolean {
    if(local !is Inet4Address || remote !is Inet4Address || !local.isSiteLocalAddress ||
        !remote.isSiteLocalAddress || local==remote || prefix !in 1..32)return false
    val a=local.address
    val b=remote.address
    for(i in 0..3){
        val mask=0xff shl (8-(prefix-i*8).coerceIn(0,8))
        if(((a[i].toInt() xor b[i].toInt()) and mask and 0xff)!=0)return false
    }
    return true
}

@Suppress("DEPRECATION")
private class PeerDiscovery(val c:Context,val name:String) {
    private val manager=c.getSystemService(NsdManager::class.java)
    private val cm=c.getSystemService(ConnectivityManager::class.java)
    private val serviceType="_voltlane._tcp."
    private val wifi=cm.activeNetwork?.takeIf{net->cm.getNetworkCapabilities(net)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)==true}?:throw IOException()
    private val addresses=cm.getLinkProperties(wifi)?.linkAddresses?.filter{it.address is Inet4Address && it.address.isSiteLocalAddress}?:throw IOException()
    private fun allowed(addr:InetAddress)=!addr.isAnyLocalAddress && !addr.isLoopbackAddress && !addr.isMulticastAddress &&
        addresses.any{localPeer(it.address,it.prefixLength,addr)}
    @Volatile private var server:ServerSocket?=null
    @Volatile private var sock:Socket?=null
    fun close(){
        runCatching{sock?.close()};runCatching{server?.close()}
    }
    suspend fun host():Socket {
        val listen=ServerSocket().also{server=it}
        listen.reuseAddress=true;listen.bind(InetSocketAddress(addresses.first().address,0),1);listen.soTimeout=45000
        val reg=CompletableDeferred<Unit>()
        val listener=object:NsdManager.RegistrationListener{
            override fun onRegistrationFailed(s:NsdServiceInfo,code:Int){reg.completeExceptionally(IOException())}
            override fun onUnregistrationFailed(s:NsdServiceInfo,code:Int){}
            override fun onServiceRegistered(s:NsdServiceInfo){if(s.serviceName==name)reg.complete(Unit)else reg.completeExceptionally(IOException())}
            override fun onServiceUnregistered(s:NsdServiceInfo){}
        }
        try{
            manager.registerService(NsdServiceInfo().apply{serviceName=name;serviceType=this@PeerDiscovery.serviceType;port=listen.localPort},
                NsdManager.PROTOCOL_DNS_SD,listener)
            withTimeout(12000){reg.await()}
            val remote=listen.accept().also{sock=it}
            if(!allowed(remote.inetAddress))throw IOException()
            return remote
        }finally{runCatching{manager.unregisterService(listener)};listen.close()}
    }
    suspend fun connect():Socket {
        val found=CompletableDeferred<NsdServiceInfo>()
        val resolve=object:NsdManager.ResolveListener{
            override fun onResolveFailed(s:NsdServiceInfo,code:Int){found.completeExceptionally(IOException())}
            override fun onServiceResolved(s:NsdServiceInfo){if(s.serviceName==name)found.complete(s)}
        }
        val resolving=AtomicBoolean(false)
        val listener=object:NsdManager.DiscoveryListener{
            override fun onDiscoveryStarted(t:String){}
            override fun onServiceFound(s:NsdServiceInfo){
                if(s.serviceName==name && resolving.compareAndSet(false,true))runCatching{manager.resolveService(s,resolve)}.onFailure{found.completeExceptionally(IOException())}
            }
            override fun onServiceLost(s:NsdServiceInfo){}
            override fun onDiscoveryStopped(t:String){}
            override fun onStartDiscoveryFailed(t:String,code:Int){found.completeExceptionally(IOException())}
            override fun onStopDiscoveryFailed(t:String,code:Int){}
        }
        try{
            manager.discoverServices(serviceType,NsdManager.PROTOCOL_DNS_SD,listener)
            val service=withTimeout(45000L){found.await()}
            val addr=service.host?:throw IOException()
            if(!allowed(addr)||service.port !in 1024..65535)throw IOException()
            val s=wifi.socketFactory.createSocket().also{sock=it}
            s.connect(InetSocketAddress(addr,service.port),9000)
            return s
        }finally{runCatching{manager.stopServiceDiscovery(listener)}}
    }
}

class LanPair(private val g:Garage){
    private val wire=PreferenceWire(g.wheels)
    private var running:Task?=null
    private var out:Channel<ByteArray>?=null
    private var discovery:PeerDiscovery?=null
    private var values=emptyMap<String,PreferenceWire.Value>()
    private var last:Preferences?=null
    private var encoded=ByteArray(0)
    private var rev=0L
    var connected by mutableStateOf(false)
        private set
    var joining by mutableStateOf(false)
        private set
    var lastSeen by mutableLongStateOf(0L)
        private set
    val profile get()=if(g.demo)"demo"else g.hub.vin
    val id get()="pair."+profile.slotID()
    val on get()=profile.isNotEmpty() && g.bool(id)
    val host get()=g.bool(id+".host")
    fun trusted():Boolean {g.settingsRev;return profile.isNotEmpty() && g.vault.has(id)}
    fun install(secret:ByteArray,asHost:Boolean){
        require(profile.isNotBlank()&&secret.size==32&&secret.any{it.toInt()!=0})
        stop()
        try{
            g.vault.putBytes(id,secret);g.vault.remove(id+".values");g.set(id+".host",asHost);g.set(id,true)
            resume()
        }finally{secret.fill(0)}
    }
    fun remove(){stop();g.set(id,false);g.vault.remove(id,id+".values",id+".last")}
    fun stop(){
        rev++;discovery?.close();discovery=null
        running?.cancel();running=null;out?.close();out=null
        values=emptyMap();last=null;encoded=ByteArray(0)
        connected=false;joining=false
    }
    private fun input()=Preferences(g.look,g.shelf())
    private fun store(next:Map<String,PreferenceWire.Value>){
        val bytes=wire.encode(next)
        if(!bytes.contentEquals(encoded)){
            g.vault.putBytes(id+".values",bytes)
            values=next;encoded=bytes
        }
    }
    fun changed(){
        if(!on || !g.foreground || running?.isActive!=true)return
        try{
            val p=input()
            val prior=encoded
            store(wire.capture(p,values,!host,timeMs(),last))
            last=p
            if(!prior.contentEquals(encoded))out?.trySend(encoded)
        }catch(_:Exception){Trace.event(EventCode.SYNC_ERROR)}
    }
    private fun merge(payload:ByteArray){
        val now=timeMs()
        val p=input()
        val local=wire.capture(p,values,!host,now,last)
        val remote=wire.decode(payload,now)
        val next=wire.merge(local,remote)
        val resolved=wire.apply(next,p.look)
        store(next)
        if(resolved.shelf.toString()!=p.shelf.toString()){g.vault.put(g.shelfKey(),resolved.shelf.toString());g.settingsRev++}
        if(resolved.look!=p.look)g.style(resolved.look)
        last=resolved
        if(next.any{(k,v)->val other=remote.getValue(k); v.raw!=other.raw || v.tick!=other.tick || v.phone!=other.phone})out?.trySend(encoded)
        if(!connected)Trace.event(EventCode.SYNC_CONNECTED)
        connected=true;lastSeen=now
        g.store.edit().putLong(id+".stamp",now).apply()
    }
    fun resume(){
        if(!g.foreground||!on||!trusted()||running?.isActive==true)return
        val label=id
        val token=rev
        lastSeen=g.store.getLong(label+".stamp",0)
        running=g.scope.launch{
            joining=true
            try {
                val buf=checkNotNull(g.vault.bytes(label))
                val session=try{PeerSecret.from(buf,profile)}finally{buf.fill(0)}
                try{
                    val previous=g.vault.bytes(label+".values")?.let{wire.decode(it,timeMs())}.orEmpty()
                    val p=input()
                    store(wire.capture(p,previous,!host,timeMs()))
                    last=p
                    while(isActive && g.foreground && id==label && token==rev) {
                        val asHost=host
                        val queue=Channel<ByteArray>(Channel.CONFLATED)
                        out=queue
                        try{
                            val d=PeerDiscovery(g.app,session.service)
                            discovery=d
                            withContext(Dispatchers.IO){
                                val socket=if(asHost)d.host()else d.connect()
                                socket.use {
                                    PeerTls.open(socket,session.key,asHost).use{tls->
                                        coroutineScope{
                                            val sender=launch(Dispatchers.IO){try{for(b in queue)tls.send(b)}finally{socket.close()}}
                                            try{
                                                withContext(Dispatchers.Main){if(token==rev)queue.trySend(encoded)}
                                                while(isActive){
                                                    val b=tls.receive()
                                                    withContext(Dispatchers.Main){if(token==rev && g.foreground && id==label)merge(b)}
                                                    socket.soTimeout=0
                                                }
                                            }finally{queue.close();sender.cancel()}
                                        }
                                    }
                                }
                            }
                        }catch(e:Exception){
                            if(e is CancellationException && e !is TimeoutCancellationException)throw e
                            if(connected)Trace.event(EventCode.SYNC_ERROR)
                        }finally{
                            queue.close()
                            if(token==rev){connected=false;out=null;discovery?.close();discovery=null}
                        }
                        delay(7500)
                    }
                }finally{session.key.fill(0)}
            }catch(e:Exception){if(e is CancellationException)throw e;Trace.event(EventCode.SYNC_ERROR)}
            finally{if(token==rev){joining=false;connected=false}}
        }
    }
}
