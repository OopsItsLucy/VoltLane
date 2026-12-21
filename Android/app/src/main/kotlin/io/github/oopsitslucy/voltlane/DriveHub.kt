package io.github.oopsitslucy.voltlane

import android.net.Uri
import androidx.compose.runtime.*
import org.json.*
import kotlinx.coroutines.*
import kotlinx.coroutines.Job as Task
import kotlin.math.*

class DriveHub(val g:Garage){
    val keys=DeviceKeys(g.vault)
    val cloud=Fleet(g.vault,keys)
    val radio=LocalRadio(this)
    val pair=LanPair(g)
    var vin by mutableStateOf("")
        private set
    var vehicles by mutableStateOf(listOf<Vehicle>())
        private set
    var account by mutableStateOf<Access?>(null)
        private set
    var enrolling by mutableStateOf(false)
        private set
    var signIn by mutableStateOf<SignIn?>(null)
        private set
    var keyExists by mutableStateOf(false)
        private set
    val driver get()=vin.isNotBlank()&&g.bool("driver."+vin.slotID())
    val fleet get()=g.route==Route.FLEET && account!=null && vehicles.any{it.vin==vin}
    val commands get()=fleet && account?.commands==true && VehicleCodec.keyCapable(vin)
    private var work:Task?=null
    private var lastPoll=0L
    private var lastCache=0L
    private var cooldown=0L
    private var lastPublished=0L
    private var lastSync=0L
    private var lastWake=0L
    private var uncertainSince=0L
    private var generation=0L
    private var ownerProof=""
    private fun readCars()=runCatching{JSONArray(g.read("cars")?:"[]").list(VehicleCodec::fleetCar)}.getOrDefault(emptyList())
    fun restore(){
        keyExists=keys.present(DeviceKeys.PARTNER)
        account=runCatching{Access.read(g.vault)}.getOrNull()
        vehicles=if(account!=null)readCars() else emptyList()
        modeChanged()
    }
    fun modeChanged(){
        g.shortcutMemory.clear()
        if(g.route==Route.FLEET && account==null){g.select(Route.LOCAL);return}
        vin=when(g.route){
            Route.FLEET->g.read("selected").orEmpty().takeIf{v->vehicles.any{it.vin==v}}.orEmpty()
            Route.LOCAL->g.read("localVin").orEmpty().takeIf(VehicleCodec::validVin).orEmpty()
            else->""
        }
        ownerProof=if(fleet)account!!.identity else nonce()
        lastPoll=0;lastCache=0;cooldown=0;uncertainSince=0
        if(vin.isNotEmpty()){
            val v=vehicles.find{it.vin==vin}
            val fallback=Reading(name=v?.name.orEmpty(),model=modelOf(VehicleCodec.vinBody(vin)).family)
            val snapshot=json(g.read("snapshot."+vin.slotID()))
            g.car=runCatching{
                if(snapshot.length()==0)fallback else VehicleCodec.read(snapshot,Source.CACHE,vin,fallback)
            }.getOrDefault(fallback)
            g.shortcutMemory.record(g.car)
        }
        if(!g.demo)g.report=Reports.restore(g)
        if(g.route==Route.REPORT)g.car=Reading(source=Source.REPORT,timestamp=g.report.observed,odometer=g.report.odometer,version=g.report.firmware)
        g.useSlot(vin)
        if(g.foreground)resume()
        publish()
    }
    fun appearanceChanged(){
        pair.changed()
        publish()
    }
    fun useAppearance(x:AutoLook){
        val l=g.look
        val m=models.find{it.id==x.series}?:l.model
        val c=if(m.id!=l.series || (x.edition.isNotEmpty()&&l.edition!=x.edition)) l.choose(m,x.edition) else l
        val w=g.wheels.find{it.id==x.wheel}
        g.style(c.copy(paint=x.paint.ifEmpty{l.paint},wheel=w?.id?:c.wheel,rims=w?.tint?.removePrefix("#")?.takeIf{paintRE.matches(it)}?:c.rims,
            seats=x.seats.ifEmpty{l.seats},spoiler=x.spoiler?:c.spoiler,trim=x.trim?:c.trim,follow=l.follow))
    }
    fun accept(c:Reading){
        val old=g.car
        g.car=c
        g.chargingStarted(old)
        if(c.appearance!=null && g.look.follow && c.appearance!=old.appearance)useAppearance(c.appearance)
        if(c.active && c.timestamp>uncertainSince && c.bodyAt>uncertainSince && c.movementAt>uncertainSince)uncertainSince=0
        if(c.active && c.timestamp>0 && timeMs()-c.timestamp<35000L)g.info=""
        if(c.chargeAt!=old.chargeAt || c.climateAt!=old.climateAt || c.bodyAt!=old.bodyAt || c.update!=old.update || c.moving!=old.moving || c.source!=old.source)publish()
    }
    fun lostLocal(){
        if(g.car.source==Source.BLUETOOTH){
            g.car=g.car.copy(source=Source.CACHE,verified=0,status=if(g.link==Link.SLEEP)"asleep" else "")
            publish()
        }
    }
    fun publish(){
        if(g.welcome)return
        lastPublished=timeMs()
        Signals.publish(g,vin)
    }
    fun resume(){
        pair.resume()
        DriveService.stopAction={enableRadio(false)}
        if(radio.enabled && !radio.active && vin.isNotEmpty() && g.link !in listOf(Link.REJECTED,Link.NOKEY))radio.begin()
        if(g.bool("bleBackground") && radio.enabled && radio.active)DriveService.start(g.app)
        publish()
    }
    fun pause(){
        pair.stop()
        g.reportQuiet=false
        if(!radio.pairing && (!g.bool("bleBackground") || !DriveService.online))radio.stop()
        g.activeWindow=0L
        publish()
    }
    // Closing the activity releases transports. Only a profile change or sign-out
    // invalidates the last widget and notification state.
    fun release(){cancelPending(clearPublished=false);DriveService.stopAction=null}
    fun cancelPending(clearPublished:Boolean=true){
        g.shortcutMemory.clear()
        g.cabinInput.cancel()
        generation++;work?.cancel();work=null
        pair.stop()
        radio.stop()
        DriveService.stop(g.app)
        g.busy=false;g.confirm=null;g.review=null;g.verification=null;g.activeWindow=0;g.info="";g.pendingUri=null
        signIn=null;enrolling=false
        if(clearPublished)Signals.clear(g.app)
    }
    fun tick(now:Long){
        if(signIn?.expired()==true){signIn=null;Trace.event(EventCode.AUTH_CANCEL);g.toast(t("Anmeldung abgelaufen","Sign-in expired"))}
        if(g.review?.let{now-it.created>90000L}==true)g.review=null
        if(now-lastPublished>=30000L)publish()
        if(!g.demo && !g.welcome && !g.busy && g.bool("reportAuto") && g.foreground && !g.reportSite && !g.reportQuiet &&
            now-max(g.reportCheck,g.report.observed)>=300000L){g.reportCheck=now;Reports.profile(g)?.let{g.checkReport(it,true)}}
        if(!fleet || g.busy || g.verification!=null || g.review!=null || radio.usable || now<cooldown || g.reportSite || !g.foreground)return
        if(g.activeWindow>now && now-lastPoll>=30000L && g.car.status=="online")retrieve(true,false,false)
        else if(g.activeWindow<=now && g.bool("cacheAuto",true) && now-lastCache>=300000L)retrieve(false,false,false)
    }
    fun enableRadio(on:Boolean,offer:Boolean=false) {
        g.set("ble",on)
        if(!on){radio.stop();DriveService.stop(g.app);return}
        radio.begin(offer)
        if(g.bool("bleBackground") && radio.active)DriveService.start(g.app)
    }
    fun setRole(driver:Boolean){
        if(vin.isEmpty())return
        if(driver!=this.driver){enableRadio(false);g.set("driver."+vin.slotID(),driver);g.set("bleControl",false)}
    }
    fun choose(v:String,local:Boolean=false) {
        if(!VehicleCodec.validVin(v) || (!local && vehicles.none{it.vin==v}))return fail(Problem.NO_CAR)
        if(g.busy)return
        val next=if(local)Route.LOCAL else Route.FLEET
        if(vin!=v){g.set("ble",false);g.set("bleControl",false)}
        try{g.vault.put(if(local)"localVin" else "selected",v)}catch(_:Exception){return fail(Problem.FORMAT)}
        if(next!=g.route)g.select(next) else {cancelPending();g.car=Reading();modeChanged();g.go(Page.CAR)}
        if(local)g.go(Page.RADIO)
    }
    fun signOut(){
        if(g.busy)return
        cancelPending()
        vehicles.forEach{g.vault.remove("snapshot."+it.vin.slotID())}
        cloud.clear();account=null;vehicles=emptyList()
        g.set("ble",false)
        if(g.route==Route.FLEET)g.select(Route.PREVIEW)else modeChanged()
    }
    fun forgetLocal(){
        enableRadio(false)
        if(vin.isEmpty())return
        g.vault.remove(DeviceKeys.local(vin,driver))
        g.set("bleControl",false)
        g.link=Link.NOKEY
    }
    private fun fail(p:Problem,manual:Boolean=true) {
        p.record()
        if(p==Problem.RATE)cooldown=timeMs()+900000L
        if(p==Problem.UNKNOWN || p==Problem.PARTIAL)uncertainSince=timeMs()
        if(p==Problem.ASLEEP){g.activeWindow=0;if(!radio.usable)g.car=g.car.copy(status="offline",source=Source.CACHE,verified=0)}
        if(g.car.source!=Source.BLUETOOTH)g.info=p.label()
        if(manual)g.toast(p.label())
    }
    private fun run(manual:Boolean=true,task:suspend ()->Unit){
        if(g.busy)return
        val token=generation
        g.busy=true
        work=g.scope.launch{
            try{task()}
            catch(e:Exception){if(e is CancellationException && e !is TimeoutCancellationException)throw e
                if(generation==token)fail(e.problem(),manual)}
            finally{if(token==generation)g.busy=false}
        }
    }
    fun createKey()=run{
        withContext(Dispatchers.IO){keys.create(DeviceKeys.PARTNER)}
        keyExists=true
        g.toast(t("Öffentlicher Schlüssel bereit","Public key ready"))
    }
    fun register(s:SignIn)=run{
        enrolling=true
        try{
            withContext(Dispatchers.IO){cloud.register(s)}
            g.info=t("Domain bei Tesla registriert","Domain registered with Tesla")
            g.toast(g.info)
        }finally{enrolling=false}
    }
    fun login(s:SignIn){
        if(!s.valid())return fail(Problem.AUTH)
        signIn=s
        Trace.event(EventCode.AUTH_START)
        g.pendingUri=s.uri()
    }
    fun abort(){signIn=null;Trace.event(EventCode.AUTH_CANCEL)}
    fun oauthResult(u:Uri){
        val s=signIn?:return
        if(!runCatching{s.accepts(u)}.getOrDefault(false))return
        signIn=null
        val code=u.getQueryParameters("code").singleOrNull()
        if(code.isNullOrBlank() || u.getQueryParameters("error").isNotEmpty()){abort();return fail(Problem.AUTH)}
        if(g.busy)return fail(Problem.AUTH)
        run {
            val a=withContext(Dispatchers.IO){cloud.exchange(s,code)}
            val list=withContext(Dispatchers.IO){cloud.list(a)}
            if(list.isEmpty())throw Failure(Problem.NO_CAR)
            cloud.save(a);account=a
            storeList(list)
            Trace.event(EventCode.AUTH_OK)
            g.set("ble",false);g.set("bleControl",false)
            g.busy=false
            if(list.size==1)choose(list.first().vin)
            else {g.go(Page.CONNECTIONS);g.sheet=Panel.VEHICLES}
        }
    }
    private fun storeList(list:List<Vehicle>){
        g.vault.put("cars",JSONArray(list.map{mapJson("vin" to it.vin,"display_name" to it.name,"state" to it.state)}).toString())
        vehicles=list
    }
    fun reloadList()=run{
        val id=account?.identity?:throw Failure(Problem.AUTH)
        val list=withContext(Dispatchers.IO){cloud.list(cloud.session(id))}
        if(list.isEmpty())throw Failure(Problem.NO_CAR)
        storeList(list)
        g.sheet=Panel.VEHICLES
    }
    private suspend fun session():Access {
        if(!fleet)throw Failure(Problem.AUTH)
        val id=ownerProof
        return withContext(Dispatchers.IO){cloud.session(id)}
    }
    fun requestDetails(page:Page) {
        if(!g.foreground)return
        if(radio.usable && page==Page.SOFTWARE)radio.refresh(9)
        if(radio.usable && page==Page.MEDIA)radio.refresh(8)
    }
    fun refreshLocation(){ if(fleet && account?.location==true)retrieve(true,false,true) }
    fun refresh(live:Boolean,plans:Boolean) {
        if(g.demo){g.car=g.car.copy(timestamp=timeMs());return}
        if(live && !plans && radio.usable){radio.refresh();return}
        if(!fleet){
            if(radio.enabled && vin.isNotBlank()){radio.begin();g.toast(t("Suche gestartet","Search started"))}
            else g.go(Page.CONNECTIONS)
            return
        }
        if(plans && account?.location!=true)return fail(Problem.DENIED)
        retrieve(live,plans,true)
    }
    private fun retrieve(live:Boolean,plans:Boolean,manual:Boolean)=run(manual) {
        val v=vin
        val now=timeMs()
        lastCache=now
        if(live)lastPoll=now
        val a=session()
        if(live){
            val status=withContext(Dispatchers.IO){cloud.status(a,v)}
            if(status!="online"){
                g.activeWindow=0
                if(!radio.usable)g.car=g.car.copy(status=status,source=Source.CACHE,verified=0)
                if(manual && commands)g.review=Review(Job(if(plans)"fetchPlans" else "fetchLive"),timeMs(),v,g.route,true,ownerProof)
                else if(manual)fail(Problem.ASLEEP)
                return@run
            }
        }
        load(a,v,!live,plans)
        if(live&&manual && g.bool("liveAuto",true))g.activeWindow=timeMs()+60000
    }
    private suspend fun load(a:Access,v:String,cache:Boolean,plans:Boolean=false,control:Boolean=false):Reading {
        val row=withContext(Dispatchers.IO){cloud.data(a,v,cache,plans,control)}
        val source=if(cache)Source.CACHE else Source.CLOUD
        val snap=VehicleCodec.read(row,source,v,Reading(),location=a.location&&!cache)
        if(snap.timestamp<=0L)throw Failure(Problem.EMPTY)
        // Persist only whitelisted telemetry sections. Routes, position, media and raw responses stay out of the snapshot.
        val subset=VehicleCodec.snapshot(row)
        withContext(Dispatchers.IO){g.vault.put("snapshot."+v.slotID(),subset.toString())}
        if(!cache){lastPoll=timeMs();lastCache=timeMs()}
        g.shortcutMemory.record(snap)
        if(!radio.usable){
            val next=VehicleCodec.read(row,source,v,g.car,location=a.location&&!cache)
            if(!cache && timeMs()-snap.timestamp>40000)throw Failure(Problem.STALE)
            g.info=""
            accept(next)
        }else if(!cache){
            val c=g.car
            accept(c.copy(plans=if(plans)snap.plans else c.plans,planAt=if(plans)snap.planAt else c.planAt,
                planKinds=if(plans)snap.planKinds else c.planKinds,planLimits=if(plans)snap.planLimits else c.planLimits,
                update=if(snap.update.stamp>c.update.stamp)snap.update else c.update,version=snap.version.ifEmpty{c.version},
                latitude=snap.latitude?:c.latitude,longitude=snap.longitude?:c.longitude,locationAt=max(c.locationAt,snap.locationAt)))
        }
        return snap
    }
    fun request(j:Job){
        if(vin.isEmpty() || !g.foreground){g.go(Page.CONNECTIONS);return}
        if(j.op!="wake" && uncertainSince>0)return fail(Problem.STALE)
        val useRadio=radio.canSend && j.supportsRadio
        if(!useRadio && !commands){g.go(if(g.route==Route.LOCAL)Page.RADIO else Page.CONNECTIONS);return fail(Problem.DENIED)}
        if(!useRadio && j.op!="wake" && !keyExists){g.go(Page.SETUP);return fail(Problem.KEY)}
        val job=if(j.op=="off" && g.car.keeper!=0)j.copy(cause="keeperOff")else j
        val original=j.plan?.let{plan->g.car.plans.find{it.charge==plan.charge && it.id==plan.id}}
        val r=Review(job,timeMs(),vin,g.route,j.op=="wake",ownerProof,useRadio,original)
        if(useRadio || j.op=="wake" || g.car.readyToAct(timeMs()))reviewOrSend(r)
        else run {
            val a=session()
            val status=withContext(Dispatchers.IO){cloud.status(a,r.vin)}
            g.busy=false
            if(!g.foreground)throw Failure(Problem.STALE)
            reviewOrSend(r.copy(wake=status!="online"))
        }
    }
    private fun reviewOrSend(r:Review){
        if(r.wake||r.job.priority==Priority.WARNING || r.job.op in setOf("scheduleFirmware","garage","drive","keeper","overheat") ||
            r.job.cause=="keeperOff"||r.job.plan!=null)g.review=r else confirm(r)
    }
    fun reviewText(r:Review):String{
        val j=r.job
        val warning=when(j.op){
            "scheduleFirmware"->t("Während der Installation kannst du nicht fahren. Fahrzeug sicher abstellen und Insassen prüfen. VoltLane prüft Parkstellung und Klimamodus vor dem Start erneut.","You cannot drive during installation. Park safely and check occupants. VoltLane rechecks Park and climate mode before starting.")+"  "+j.version
            "trunk","frunk"->t("Der Deckel kann sich öffnen und muss je nach Fahrzeug von Hand geschlossen werden. Halte den Bereich frei.","The lid may open and require manual closing. Keep the area clear.")
            "closeTrunk","windows"->t("Prüfe, dass der Bereich frei ist.","Check that the area is clear.")
            "drive"->t("Damit kann das Auto vorübergehend ohne Fahrzeugschlüssel gefahren werden.","This temporarily allows driving without the vehicle key.")
            "garage"->t("HomeLink kann ein Garagentor bewegen. Nur bei freier Sicht bestätigen.","HomeLink can move a garage door. Only confirm with a clear view.")
            "keeper","overheat","off"->t("Klimamodus am Fahrzeug prüfen. Die Anzeige kann verzögert sein.","Check climate mode in the car. The display can be delayed.")
            "addPrecondition","addChargePlan"->t("Diesen Zeitplan im Fahrzeug speichern?","Save this schedule to the car?")+
                (j.plan?.temperature?.let{"\n"+t("Ändert jetzt auch die allgemeine Klimatemperatur.","Also changes the overall cabin temperature now.")+"  "+g.temp(it)}?:"")
            "removeChargePlan","removePrecondition"->t("Diesen Zeitplan aus dem Fahrzeug entfernen?","Remove this schedule from the car?")
            else->""
        }
        val action=when(j.op){"wake"->"";"fetchLive"->t("Live aktualisieren","Refresh live");"fetchPlans"->Page.PLANS.label();else->actionName(j.op)}
        return listOf(g.title,if(r.wake)t("Ein Weckversuch. Die Aktion folgt erst nach bestätigter Verbindung.","One wake attempt. The action follows only once the car is online.") else "",action,warning,if(r.radio)"Bluetooth" else "Tesla Fleet").filter{it.isNotBlank()}.joinToString("\n\n")
    }
    fun confirm(r:Review){
        if(g.busy || !approved(r))return fail(Problem.STALE)
        if(r.job.priority==Priority.AUTH||r.job.op in setOf("keeper","overheat")||r.job.cause=="keeperOff")g.auth(actionName(r.job.op)){execute(r)}
        else execute(r)
    }
    private fun approved(r:Review)=g.foreground && ControlGate.validReview(r,vin,g.route,timeMs(),ownerProof) &&
        (r.job.op!="scheduleFirmware" || g.page==Page.SOFTWARE) && (if(r.radio)radio.canSend else commands)
    private fun execute(r:Review)=run{
        if(!approved(r))throw Failure(Problem.STALE)
        val v=r.vin
        val j=r.job
        val before=g.car
        Trace.event(EventCode.ACTION_START)
        if(r.radio){
            ControlGate.issue(before,j,timeMs(),true)?.let{throw Failure(it)}
            radio.send(j){approved(r) && ControlGate.issue(g.car,j,timeMs(),true)==null}
            g.feedback(j,before);g.actionStamp=timeMs()
            Trace.event(EventCode.ACTION_ACK)
            radio.refresh()
        }else{
            val a=session()
            if(!approved(r))throw Failure(Problem.STALE)
            if(r.wake){
                if(timeMs()-lastWake<45000L)throw Failure(Problem.STALE)
                lastWake=timeMs()
                var state=withContext(Dispatchers.IO){cloud.status(a,v,true)}
                var attempts=0
                while(state!="online" && attempts++<10){
                    delay(2400)
                    if(!approved(r))throw Failure(Problem.STALE)
                    state=withContext(Dispatchers.IO){cloud.status(a,v)}
                }
                if(state!="online")throw Failure(Problem.ASLEEP)
            }
            val inspect=j.op in listOf("wake","fetchLive","fetchPlans")
            val plans=j.plan!=null || j.op=="fetchPlans"
            val observed=load(a,v,false,plans,!plans&&!inspect&&j.op!="garage")
            if(!approved(r))throw Failure(Problem.STALE)
            if(!inspect){
                ControlGate.issue(observed,j,timeMs(),false)?.let{throw Failure(it)}
                if(j.op=="scheduleFirmware"){
                    val lock="install."+v.slotID()+j.version
                    if(timeMs()-g.store.getLong(lock,0L)<120000L || g.car.moving)throw Failure(Problem.STALE)
                    if(!g.store.edit().putLong(lock,timeMs()).commit())throw Failure(Problem.STALE)
                }
                if(!ControlGate.verifyPlan(observed,r,timeMs()))throw Failure(Problem.STALE)
                withContext(Dispatchers.IO){cloud.send(a,v,j,observed){approved(r) && ControlGate.issue(observed,j,timeMs(),false)==null}}
                Trace.event(EventCode.ACTION_ACK)
                g.feedback(j,before)
                if(j.plan?.temperature!=null && j.op=="addPrecondition"){
                    try {
                        val temp=Job("temp",j.plan.temperature)
                        withContext(Dispatchers.IO){cloud.send(a,v,temp,observed){approved(r) && ControlGate.issue(observed,temp,timeMs(),false)==null}}
                    }catch(e:Exception){if(e is CancellationException)throw e;throw Failure(Problem.PARTIAL)}
                }
                g.actionStamp=timeMs()
                if(g.foreground){
                    delay(800)
                    try{
                        val after=load(a,v,false,plans)
                        val p=j.plan
                        if(p!=null){
                            val result=after.plans.firstOrNull{it.charge==p.charge && it.id==p.id}
                            val confirmed=p.charge in after.planKinds &&
                                (if(j.op.startsWith("remove"))result==null else result!=null && p.matches(result))
                            if(!confirmed)throw Failure(Problem.STALE)
                            g.toast(t("Zeitplan vom Fahrzeug bestätigt","Schedule confirmed by vehicle"))
                        }
                    }catch(e:Exception){
                        if(e is CancellationException)throw e
                        g.info=t("Befehl angenommen. Der neue Status fehlt noch.","Command acknowledged. Waiting for fresh status.")
                        g.toast(g.info)
                    }
                }
            }
            if(g.bool("liveAuto",true) && g.foreground)g.activeWindow=timeMs()+60000
        }
    }
}
