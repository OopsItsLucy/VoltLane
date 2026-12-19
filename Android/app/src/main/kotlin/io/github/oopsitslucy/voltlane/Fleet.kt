package io.github.oopsitslucy.voltlane

import android.net.Uri
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.*
import java.io.IOException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import java.util.concurrent.TimeUnit
import java.util.Locale
import java.util.UUID
import java.security.MessageDigest
import kotlinx.coroutines.*

enum class Problem { AUTH,DENIED,ASLEEP,RATE,EMPTY,FORMAT,TIMEOUT,NETWORK,KEY,UNSUPPORTED,REFUSED,UNKNOWN,STALE,NO_CAR,HOLD,PARTIAL }
class Failure(val why:Problem):Exception(why.name)
fun Throwable.problem():Problem=when(this){
    is Failure->why
    is SocketTimeoutException, is kotlinx.coroutines.TimeoutCancellationException->Problem.TIMEOUT
    is IOException->Problem.NETWORK
    else->Problem.FORMAT
}
fun Problem.label()=when(this){
    Problem.AUTH->t("Tesla-Anmeldung prüfen","Check your Tesla sign-in")
    Problem.DENIED->t("Freigaben oder Region prüfen","Check permissions or region")
    Problem.ASLEEP->t("Das Auto ist nicht online.","The car is not online.")
    Problem.RATE->t("Abruflimit erreicht. Bitte später erneut versuchen.","Rate limited. Please try again later.")
    Problem.FORMAT->t("Die Antwort war unvollständig.","Incomplete response.")
    Problem.EMPTY->t("Keine gespeicherten Fahrzeugdaten verfügbar.","No saved vehicle data available.")
    Problem.TIMEOUT->t("Zeitüberschreitung","Timed out")
    Problem.NETWORK->t("Keine Verbindung. Letzter Stand bleibt sichtbar.","No connection. Showing last known data.")
    Problem.KEY->t("Schlüssel prüfen und im Fahrzeug bestätigen.","Check the key and confirm in your car.")
    Problem.UNSUPPORTED->t("Für diese Funktion fehlt die Unterstützung oder Freigabe.","This feature requires compatible hardware and permission.")
    Problem.REFUSED->t("Das Fahrzeug hat die Aktion abgelehnt.","The vehicle rejected the command.")
    Problem.UNKNOWN->t("Übertragung unklar. Vor einem neuen Befehl den Fahrzeugstatus prüfen.","Delivery unclear. Check vehicle status before trying again.")
    Problem.STALE->t("Der aktuelle Fahrzeugzustand ist nicht bestätigt. Bitte aktualisieren.","Current status unconfirmed. Please refresh.")
    Problem.NO_CAR->t("Kein passendes Fahrzeug gefunden.","No compatible vehicle found.")
    Problem.HOLD->t("Nur im geparkten Fahrzeug möglich.","Only available when parked.")
    Problem.PARTIAL->t("Zeitplan angenommen. Die Temperatur wurde nicht bestätigt.","Schedule accepted. Temperature change not confirmed.")
}
fun Problem.record()=Trace.event(when(this){
    Problem.AUTH->EventCode.API_AUTH;Problem.DENIED->EventCode.API_DENIED;Problem.RATE->EventCode.API_RATE
    Problem.TIMEOUT->EventCode.API_TIMEOUT;Problem.NETWORK->EventCode.API_NETWORK;Problem.ASLEEP->EventCode.API_ASLEEP
    Problem.REFUSED->EventCode.ACTION_DENIED;Problem.UNKNOWN,Problem.PARTIAL->EventCode.ACTION_UNKNOWN
    else->EventCode.API_BAD_REPLY
})
class Access(val client:String,val us:Boolean,val commands:Boolean,val location:Boolean,val domain:String,val token:String,val refresh:String,val expires:Long,val identity:String=UUID.randomUUID().toString()) {
    val server get()=Fleet.base(us)
    fun asJson()=mapJson("client" to client,"us" to us,"commands" to commands,"location" to location,"domain" to domain,"token" to token,"refresh" to refresh,"expires" to expires,"identity" to identity)
    fun tokens(obj:JSONObject):Access {
        val next=obj.str("access_token")
        val life=obj.optLong("expires_in")
        val update=obj.str("refresh_token").ifEmpty{refresh}
        if(life !in 15L..31536000 || next.length !in 10..50000 || update.length !in 5..50000)throw Failure(Problem.AUTH)
        val granted=obj.str("scope").split(" ")
        return Access(client,us,commands && (granted==listOf("") || granted.containsAll(listOf("vehicle_cmds","vehicle_charging_cmds"))),
            location && (granted==listOf("") || "vehicle_location" in granted),domain,next,update,timeMs()+life*1000,identity)
    }
    companion object {
        fun read(v:Vault):Access?=v.read("fleet")?.let{json(it)}?.let {j->
            Access(j.str("client"),j.optBoolean("us"),j.optBoolean("commands"),j.optBoolean("location"),j.str("domain"),
                j.str("token"),j.str("refresh"),j.optLong("expires"),j.str("identity"))
        }?.takeIf{it.token.isNotBlank() && it.refresh.isNotBlank() && it.identity.isNotBlank()}
    }
}
class SignIn(val client:String,val secret:String,val domain:String,val us:Boolean,val commands:Boolean,val location:Boolean) {
    val verifier=nonce()
    private val state=nonce()
    val started=android.os.SystemClock.elapsedRealtime()
    val region=Fleet.base(us)
    val scopes="vehicle_device_data"+(if(location)" vehicle_location" else "")+(if(commands)" vehicle_cmds vehicle_charging_cmds" else "")
    fun valid()=client.matches(Regex("^[a-zA-Z0-9._-]{5,256}$"))&&secret.length in 6..512&& (domain.isBlank()||Fleet.validDomain(domain))
    fun uri():Uri {
        require(valid())
        return Uri.parse("https://auth.tesla.com/oauth2/v3/authorize").buildUpon()
            .appendQueryParameter("client_id",client).appendQueryParameter("redirect_uri",Fleet.CALLBACK)
            .appendQueryParameter("response_type","code").appendQueryParameter("scope","openid offline_access $scopes")
            .appendQueryParameter("state",state).appendQueryParameter("nonce",nonce()).appendQueryParameter("prompt","login")
            .appendQueryParameter("locale",Lex.choice).appendQueryParameter("require_requested_scopes","true")
            .appendQueryParameter("code_challenge",verifier.toByteArray().sha256().url64())
            .appendQueryParameter("code_challenge_method","S256").build()
    }
    fun expired()=android.os.SystemClock.elapsedRealtime()-started !in 0L..600000L
    fun accepts(u:Uri)=u.isHierarchical && u.toString().length<=10000 && !expired() && u.fragment==null && u.toString().substringBefore('?')==Fleet.CALLBACK &&
        u.getQueryParameters("state").singleOrNull()?.let{MessageDigest.isEqual(it.toByteArray(),state.toByteArray())}==true
}
class Fleet(private val vault:Vault,private val keys:DeviceKeys) {
    companion object {
        const val CALLBACK="io.github.oopsitslucy.voltlane://tesla/voltlane"
        const val FILE="com.tesla.3p.public-key.pem"
        private const val TOKEN="https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token"
        fun base(us:Boolean)=if(us)"https://fleet-api.prd.na.vn.cloud.tesla.com" else "https://fleet-api.prd.eu.vn.cloud.tesla.com"
        private val client=OkHttpClient.Builder().connectTimeout(12,TimeUnit.SECONDS).callTimeout(21,TimeUnit.SECONDS)
            .retryOnConnectionFailure(false).followRedirects(false).followSslRedirects(false).build()
        private val guard=Any()
        fun validDomain(h:String)=h.length<=253 && h.matches(Regex("""^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$""")) &&
            h.substringAfterLast('.') !in setOf("local","internal","localhost","lan","test","invalid","example","home","arpa")
        private fun bounded(r:Response,n:Long):String {
            val b=r.body?:throw Failure(Problem.FORMAT)
            if(b.contentLength()>n || b.source().request(n+1))throw Failure(Problem.FORMAT)
            return b.string()
        }
        private fun fetch(req:Request.Builder):JSONObject {
            val request=req.header("Accept","application/json").build()
            require(request.url.isHttps && request.url.host in listOf(TOKEN,base(false),base(true)).map{it.toHttpUrl().host})
            client.newCall(request).execute().use{r->
                if(!r.isSuccessful)throw Failure(when(r.code){
                    401->Problem.AUTH;403,421->Problem.DENIED;429->Problem.RATE;408->Problem.ASLEEP
                    404,412->Problem.EMPTY;400->if(request.url.toString()==TOKEN)Problem.AUTH else Problem.FORMAT
                    else->Problem.NETWORK
                })
                val data=JSONObject(bounded(r,1_500_000L))
                if(!data.isNull("error"))throw Failure(Problem.FORMAT)
                return data
            }
        }
        private fun form(vararg fields:Pair<String,String>)=fetch(Request.Builder().url(TOKEN)
            .post(FormBody.Builder().apply{fields.forEach{(n,v)->add(n,v)}}.build()))
        private fun call(url:HttpUrl,token:String,body:JSONObject?=null):JSONObject {
            val req=Request.Builder().url(url).header("Authorization","Bearer $token")
            if(body!=null)req.post(body.toString().toRequestBody("application/json".toMediaType()))
            return fetch(req)
        }
    }
    fun clear()=synchronized(guard){vault.remove("fleet","cars","selected")}
    fun save(a:Access)=synchronized(guard){vault.put("fleet",a.asJson().toString())}
    fun exchange(s:SignIn,code:String):Access {
        require(s.valid() && code.length in 1..8192)
        val reply=form("grant_type" to "authorization_code","audience" to s.region,"client_id" to s.client,"client_secret" to s.secret,
            "code" to code,"redirect_uri" to CALLBACK,"code_verifier" to s.verifier)
        return Access(s.client,s.us,s.commands,s.location,s.domain,"","",0).tokens(reply)
    }
    fun register(s:SignIn) {
        require(s.valid() && validDomain(s.domain))
        val strict=client.newBuilder().dns(object:Dns {
            override fun lookup(hostname:String)=Dns.SYSTEM.lookup(hostname).filter{a->
                !a.isAnyLocalAddress && !a.isLoopbackAddress && !a.isLinkLocalAddress && !a.isSiteLocalAddress && !a.isMulticastAddress &&
                    (a.address.size!=16 || (a.address[0].toInt() and 254)!=252)
            }.ifEmpty{throw UnknownHostException()}
        }).build()
        val key=keys.pem().trim()
        val host=s.domain
        val req=Request.Builder().url("https://$host/.well-known/appspecific/$FILE").build()
        strict.newCall(req).execute().use{
            if(!it.isSuccessful || bounded(it,2048L).replace("\r","").trim()!=key)throw Failure(Problem.KEY)
        }
        val tok=form("grant_type" to "client_credentials","client_id" to s.client,"client_secret" to s.secret,
            "audience" to s.region,"scope" to s.scopes).str("access_token")
        if(tok.isBlank())throw Failure(Problem.AUTH)
        val data=call((s.region+"/api/1/partner_accounts").toHttpUrl(),tok,mapJson("domain" to host))
        val result=data.optJSONObject("response")
        if(data.flag("response")!=true && (result==null || !result.isNull("error") || result.flag("result")==false || result.flag("success")==false ||
            (result.has("domain") && result.str("domain")!=host) || !listOf("domain","account_id","id","result","success").any(result::has)))throw Failure(Problem.FORMAT)
    }
    fun session(identity:String):Access = synchronized(guard){
        val s=Access.read(vault)?.takeIf{it.identity==identity}?:throw Failure(Problem.AUTH)
        if(s.expires>timeMs()+90000)return@synchronized s
        Trace.event(EventCode.API_REFRESH)
        val fresh=s.tokens(form("grant_type" to "refresh_token","client_id" to s.client,"refresh_token" to s.refresh))
        save(fresh)
        fresh
    }
    fun list(s:Access):List<Vehicle> {
        val root=call((s.server+"/api/1/vehicles").toHttpUrl(),s.token)
        return root.optJSONArray("response")?.list(VehicleCodec::fleetCar)?.distinctBy{it.vin}?.take(100)?:throw Failure(Problem.FORMAT)
    }
    private fun car(s:Access,v:String):String {require(VehicleCodec.validVin(v));return s.server+"/api/1/vehicles/"+v}
    fun status(s:Access,v:String,wake:Boolean=false):String {
        if(wake && (!s.commands || !VehicleCodec.keyCapable(v)))throw Failure(Problem.DENIED)
        val d=call((car(s,v)+if(wake)"/wake_up" else "").toHttpUrl(),s.token,if(wake)JSONObject() else null).optJSONObject("response")
        if(d==null || d.str("vin")!=v || d.str("state") !in listOf("online","offline","asleep","waking"))throw Failure(Problem.FORMAT)
        return d.str("state")
    }
    fun data(s:Access,v:String,cache:Boolean,plans:Boolean=false,control:Boolean=false):JSONObject {
        if(plans&&(cache||!s.location))throw Failure(Problem.DENIED)
        val uri=(car(s,v)+if(cache)"/vehicle_data_cached" else "/vehicle_data").toHttpUrl().newBuilder()
        if(!cache){
            val q="charge_state;climate_state;vehicle_state;drive_state"+(if(!plans&&!control)";vehicle_config" else "")+
                (if(s.location&&!control)";location_data" else "")+(if(plans)";preconditioning_schedule_data;charge_schedule_data" else "")
            uri.addQueryParameter("endpoints",q)
        }
        Trace.event(if(cache)EventCode.API_CACHED else EventCode.API_LIVE)
        val row=call(uri.build(),s.token).optJSONObject("response")?:throw Failure(Problem.FORMAT)
        if(row.str("vin").let{it!=""&&it!=v} || listOf("charge_state","climate_state","vehicle_state").none{row.optJSONObject(it)!=null})throw Failure(Problem.FORMAT)
        return row
    }
    suspend fun send(s:Access,v:String,j:Job,position:Reading,approved:()->Boolean) {
        if(!s.commands || !VehicleCodec.keyCapable(v))throw Failure(Problem.DENIED)
        val url=(car(s,v)+"/signed_command").toHttpUrl()
        val h=keys.handle(DeviceKeys.PARTNER,v,j,position=position)
        val packet=ByteArray(100000)
        var used=0
        var attempted=false
        try {
            repeat(8){
                currentCoroutineContext().ensureActive()
                val n=RadioNative.pump(2,h,packet,used)
                if(n==0){if(!attempted)throw Failure(Problem.FORMAT);return}
                if(n !in 1..packet.size)throw Failure(when(n){-2->Problem.KEY;-3->Problem.REFUSED;else->Problem.UNKNOWN})
                currentCoroutineContext().ensureActive()
                if(!approved())throw Failure(if(attempted)Problem.UNKNOWN else Problem.STALE)
                attempted=true
                val out=call(url,s.token,mapJson("routable_message" to packet.copyOf(n).b64())).str("response")
                val reply=out.takeIf{it.length in 1..133336}?.b64decode()?.takeIf{it.size in 1..packet.size}?:throw Failure(Problem.UNKNOWN)
                used=reply.size
                reply.copyInto(packet)
            }
            throw Failure(Problem.UNKNOWN)
        }catch(e:Exception){
            if(e is CancellationException)throw e
            if(attempted && e.problem() !in setOf(Problem.KEY,Problem.REFUSED))throw Failure(Problem.UNKNOWN)
            throw e
        }finally{packet.fill(0);RadioNative.close(h,false)}
    }
}
