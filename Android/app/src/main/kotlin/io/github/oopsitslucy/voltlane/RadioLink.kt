package io.github.oopsitslucy.voltlane

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.os.Build
import android.os.ParcelUuid
import android.content.pm.PackageManager
import android.Manifest.permission.*
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import java.util.UUID
import java.security.MessageDigest
import java.io.Closeable
import java.io.IOException
import java.util.Locale
import java.nio.ByteBuffer

object Discovery {
    val permissions get()=if(Build.VERSION.SDK_INT>=31)arrayOf(BLUETOOTH_SCAN,BLUETOOTH_CONNECT) else arrayOf(ACCESS_FINE_LOCATION)
    fun allowed(c:Context)=permissions.all{c.checkSelfPermission(it)==PackageManager.PERMISSION_GRANTED}
    val service:UUID=UUID.fromString("00000211-b2d1-43f0-9b88-960cebf8b91e")
    val tx:UUID=UUID.fromString("00000212-b2d1-43f0-9b88-960cebf8b91e")
    val rx:UUID=UUID.fromString("00000213-b2d1-43f0-9b88-960cebf8b91e")
    val ccc:UUID=UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    /** Tesla's discovery label only narrows scanning. Authorisation requires a separate authenticated SDK session. */
    fun beacon(vin:String):String {
        require(VehicleCodec.keyCapable(vin))
        val digest=MessageDigest.getInstance("SHA-1").digest(vin.toByteArray(Charsets.US_ASCII))
        return "S"+digest.take(8).joinToString(""){String.format(Locale.ROOT,"%02x",it.toInt() and 255)}+"C"
    }
    fun matches(expected:String,observed:String?)=expected.length==18 && observed!=null && observed.equals(expected,true)
    @SuppressLint("MissingPermission")
    suspend fun find(c:Context,vin:String,high:Boolean):BluetoothDevice {
        val expected=beacon(vin)
        if(!allowed(c))throw SecurityException()
        val manager=c.getSystemService(BluetoothManager::class.java)?:throw Failure(Problem.UNSUPPORTED)
        val adapter=manager.adapter?.takeIf{it.isEnabled}?:throw Failure(Problem.UNSUPPORTED)
        manager.getConnectedDevices(BluetoothProfile.GATT).firstOrNull{matches(expected,it.name)}?.let{return it}
        val scanner=adapter.bluetoothLeScanner?:throw Failure(Problem.UNSUPPORTED)
        val found=CompletableDeferred<BluetoothDevice>()
        val callback=object:ScanCallback(){
            override fun onScanResult(type:Int,result:ScanResult){
                if(matches(expected,result.scanRecord?.deviceName))found.complete(result.device)
            }
            override fun onBatchScanResults(results:MutableList<ScanResult>){results.forEach{onScanResult(0,it)}}
            override fun onScanFailed(errorCode:Int){found.completeExceptionally(IOException())}
        }
        val filters=listOf(ScanFilter.Builder().setDeviceName(expected).build(),ScanFilter.Builder().setDeviceName(expected.uppercase(Locale.ROOT)).build(),
            ScanFilter.Builder().setServiceUuid(ParcelUuid(service)).build())
        val settings=ScanSettings.Builder().setScanMode(if(high)ScanSettings.SCAN_MODE_LOW_LATENCY else ScanSettings.SCAN_MODE_BALANCED).build()
        try {
            scanner.startScan(filters,settings,callback)
            return withTimeout(if(high)18000L else 60000L){found.await()}
        }finally{runCatching{scanner.stopScan(callback)}}
    }
}
class Framing {
    private val raw=ByteArray(16386)
    private var count=0
    @Synchronized fun receive(bytes:ByteArray,submit:(ByteArray)->Unit) {
        for(b in bytes){
            raw[count++]=b
            if(count>=2){
                val size=(raw[0].toInt() and 255)*256+(raw[1].toInt() and 255)
                if(size !in 1..16384){count=0;throw IOException()}
                if(count==size+2){
                    count=0
                    submit(raw.copyOfRange(2,size+2))
                }
            }
        }
    }
    companion object{
        fun chunks(bytes:ByteArray,mtu:Int):List<ByteArray> {
            require(bytes.size in 1..16384 && mtu in 20..512)
            val src=ByteBuffer.allocate(bytes.size+2).putShort(bytes.size.toShort()).put(bytes).array()
            return (src.indices step mtu).map{src.copyOfRange(it,minOf(it+mtu,src.size))}
        }
    }
}

/** Android GATT operations must be serial. There is one outstanding write at a time.
 * Callbacks only acknowledge it or assemble inbound frames for the dedicated SDK pump. */
@Suppress("DEPRECATION")
@SuppressLint("MissingPermission")
class RadioLink:BluetoothGattCallback(),Closeable {
    private var gatt:BluetoothGatt?=null
    private var tx:BluetoothGattCharacteristic?=null
    private val frames=Framing()
    private val incoming=Channel<ByteArray>(64)
    private val connected=CompletableDeferred<Unit>()
    private val services=CompletableDeferred<Unit>()
    private val subscribed=CompletableDeferred<Unit>()
    private val negotiated=CompletableDeferred<Int>()
    private val ack=Channel<Unit>(1)
    private var mtu=20
    @Volatile private var closed=false
    val live get()=!closed && subscribed.isCompleted && !subscribed.isCancelled
    private fun fail(){
        closed=true
        val error=IOException()
        listOf(connected,services,subscribed,negotiated).forEach{it.completeExceptionally(error)}
        ack.close(error);incoming.close(error)
    }
    override fun onConnectionStateChange(g:BluetoothGatt,status:Int,newState:Int) {
        if(status!=BluetoothGatt.GATT_SUCCESS||newState==BluetoothProfile.STATE_DISCONNECTED)fail()
        else if(newState==BluetoothProfile.STATE_CONNECTED)connected.complete(Unit)
    }
    override fun onMtuChanged(g:BluetoothGatt,mtu:Int,status:Int){
        negotiated.complete(if(status==0)(mtu-3).coerceIn(20,512) else 20)
    }
    override fun onServicesDiscovered(g:BluetoothGatt,status:Int){if(status==0)services.complete(Unit)else fail()}
    override fun onDescriptorWrite(g:BluetoothGatt,d:BluetoothGattDescriptor,status:Int){
        if(status==0 && d.uuid==Discovery.ccc && d.characteristic.uuid==Discovery.rx)subscribed.complete(Unit) else fail()
    }
    override fun onCharacteristicWrite(g:BluetoothGatt,c:BluetoothGattCharacteristic,status:Int) {
        if(status!=0 || c.uuid!=Discovery.tx || !ack.trySend(Unit).isSuccess)fail()
    }
    private fun inbound(c:BluetoothGattCharacteristic,b:ByteArray){
        if(!closed && c.uuid==Discovery.rx)try{frames.receive(b){if(!incoming.trySend(it).isSuccess)fail()}}catch(_:IOException){fail()}
    }
    override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic,value:ByteArray)=inbound(c,value)
    override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic){if(Build.VERSION.SDK_INT<33)c.value?.let{inbound(c,it)}}
    suspend fun connect(context:Context,peer:BluetoothDevice){
        if(!Discovery.allowed(context))throw SecurityException()
        val g=peer.connectGatt(context,false,this,BluetoothDevice.TRANSPORT_LE)?:throw IOException()
        gatt=g
        withTimeout(13000){connected.await()}
        Trace.event(EventCode.RADIO_LINK)
        if(g.requestMtu(247))mtu=withTimeoutOrNull(2600){negotiated.await()}?:20
        if(!g.discoverServices())throw IOException()
        withTimeout(9000){services.await()}
        val svc=g.getService(Discovery.service)?:throw IOException()
        val write=svc.getCharacteristic(Discovery.tx)?:throw IOException()
        if(write.properties and BluetoothGattCharacteristic.PROPERTY_WRITE==0)throw IOException()
        val receive=svc.getCharacteristic(Discovery.rx)?:throw IOException()
        val d=receive.getDescriptor(Discovery.ccc)?:throw IOException()
        val mode=if(receive.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY!=0)BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE else BluetoothGattDescriptor.ENABLE_INDICATION_VALUE
        Trace.event(EventCode.RADIO_GATT)
        if(!g.setCharacteristicNotification(receive,true))throw IOException()
        val ok=if(Build.VERSION.SDK_INT>=33)g.writeDescriptor(d,mode)==BluetoothStatusCodes.SUCCESS else{d.value=mode;g.writeDescriptor(d)}
        if(!ok)throw IOException()
        withTimeout(5100){subscribed.await()}
        tx=write
        Trace.event(EventCode.RADIO_WATCH)
    }
    suspend fun send(frame:ByteArray,approved:()->Boolean={true}){
        val g=gatt?:throw IOException()
        val w=tx?:throw IOException()
        for(chunk in Framing.chunks(frame,mtu)){
            currentCoroutineContext().ensureActive()
            if(!live||!approved())throw IOException()
            val type=BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            val ok=if(Build.VERSION.SDK_INT>=33)g.writeCharacteristic(w,chunk,type)==BluetoothStatusCodes.SUCCESS else{
                w.writeType=type;w.value=chunk;g.writeCharacteristic(w)
            }
            if(!ok)throw IOException()
            withTimeout(3100){ack.receive()}
        }
    }
    suspend fun poll():ByteArray? {
        if(closed)throw IOException()
        return withTimeoutOrNull(18L){incoming.receive()}
    }
    override fun close(){
        fail()
        gatt?.let{runCatching{it.disconnect()};runCatching{it.close()}}
        gatt=null;tx=null
    }
}
