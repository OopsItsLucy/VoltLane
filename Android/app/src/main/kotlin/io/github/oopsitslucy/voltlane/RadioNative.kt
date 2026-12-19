package io.github.oopsitslucy.voltlane

import java.security.*
import java.security.interfaces.ECPrivateKey
import java.security.spec.ECGenParameterSpec
import java.util.concurrent.atomic.AtomicBoolean

object RadioNative {
    val loaded=runCatching{System.loadLibrary("lane");true}.getOrDefault(false)
    private external fun open(mode:Int,vin:String,op:String,a:Double,b:Double,lat:Double,lon:Double,id:Long,mask:Int,
                              first:Int,last:Int,once:Boolean,enabled:Boolean,title:ByteArray,key:ByteArray):Long
    external fun begin(handle:Long,kind:Int):Int
    external fun pump(mode:Int,h:Long,buf:ByteArray,used:Int):Int
    external fun offer(pub:ByteArray,driver:Boolean):ByteArray?
    external fun close(h:Long,reader:Boolean)
    fun start(vin:String,key:ByteArray,j:Job?=null,local:Boolean=false,location:Reading?=null):Long {
        if(!loaded||!VehicleCodec.keyCapable(vin)||key.size!=32)return 0
        val p=j?.plan
        val drop=j?.op?.startsWith("remove")==true
        val mode=when{j==null->0;local->1;p!=null->4;j.op=="dualTemp"->3;else->2}
        if(local && j!=null && !j.supportsRadio)return 0
        if(p!=null && (!p.valid||p.local||(!drop&&!p.hasPoint)))return 0
        val q=p?.takeUnless{drop}
        val point=location?.takeIf{j?.op=="garage" && it.latitude!=null && it.longitude!=null}
        return open(mode,vin,j?.op.orEmpty(),j?.a?:0.0,j?.b?:0.0,point?.latitude?:q?.lat?:0.0,point?.longitude?:q?.lon?:0.0,
            p?.id?:0L,q?.mask?:0,q?.let{if(it.charge)it.start else it.end}?:-1,q?.takeIf{it.charge}?.end?:-1,
            q?.once?:false,q?.enabled?:false,q?.location.orEmpty().toByteArray(Charsets.UTF_8),key)
    }
}
fun ByteArray.sha256()=MessageDigest.getInstance("SHA-256").digest(this)
fun String.slotID()=toByteArray().sha256().url64().take(24)
fun nonce()=ByteArray(32).also{SecureRandom().nextBytes(it)}.url64()
class DeviceKeys(val vault:Vault){
    companion object{
        const val PARTNER="partner-v1"
        fun local(vin:String,driver:Boolean)="radio-"+vin.slotID()+if(driver)"-driver" else "-reader"
    }
    fun present(id:String)=vault.has(id)
    @Synchronized fun create(id:String) {
        if(present(id))return
        val kp=KeyPairGenerator.getInstance("EC").apply{initialize(ECGenParameterSpec("secp256r1"))}.generateKeyPair()
        val scalar=(kp.private as ECPrivateKey).s.toByteArray()
        val box=ByteArray(32+kp.public.encoded.size)
        try{
            scalar.copyInto(box,maxOf(0,32-scalar.size),maxOf(0,scalar.size-32))
            kp.public.encoded.copyInto(box,32)
            vault.putBytes(id,box)
        }finally{scalar.fill(0);box.fill(0)}
    }
    private fun <T> material(id:String,f:(ByteArray)->T):T {
        val box=vault.bytes(id)?:throw Failure(Problem.KEY)
        try{check(box.size>97 && box[box.size-65].toInt()==4);return f(box)}finally{box.fill(0)}
    }
    fun der(id:String)=material(id){it.copyOfRange(32,it.size)}
    fun public(id:String)=material(id){it.copyOfRange(it.size-65,it.size)}
    fun pem(id:String=PARTNER)="-----BEGIN PUBLIC KEY-----\n"+der(id).b64().chunked(64).joinToString("\n")+"\n-----END PUBLIC KEY-----\n"
    fun handle(id:String,vin:String,job:Job?=null,local:Boolean=false,position:Reading?=null):Long=material(id){box->
        val raw=box.copyOfRange(0,32)
        try{RadioNative.start(vin,raw,job,local,position).takeIf{it!=0L}?:throw Failure(Problem.UNSUPPORTED)}
        finally{raw.fill(0)}
    }
}
