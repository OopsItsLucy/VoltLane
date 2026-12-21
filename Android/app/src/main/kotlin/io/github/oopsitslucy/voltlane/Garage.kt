package io.github.oopsitslucy.voltlane

import android.app.Application
import android.net.Uri
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.time.*
import kotlin.math.*

class Garage(val app:Application):AndroidViewModel(app){
    val store=app.app.settings
    val vault=app.app.vault
    val scope get()=viewModelScope
    val wheels=JSONArray(app.assets.open("wheels.json").bufferedReader().use{it.readText()}).list{Rim(it.str("id"),it.str("title"),it.str("tint"),it.str("form"))}
    var lockedStore by mutableStateOf(false)
    fun read(k:String)=runCatching{vault.read(k)}.getOrElse{lockedStore=true;Trace.event(EventCode.STORAGE_ERROR);null}
    var look by mutableStateOf(Look(language=store.getString("lang","").orEmpty()))
        private set
    var route by mutableStateOf(Route.entries.find{it.name==store.getString("mode","")}?:Route.PREVIEW)
        private set
    var car by mutableStateOf(if(route==Route.DEMO||route==Route.PREVIEW)demoCar() else Reading())
    var report by mutableStateOf(if(route==Route.DEMO) demoReport() else Report())
    var templates by mutableStateOf(emptyList<Plan>())
        private set
    var styleSlot="demo"
        private set
    private val savedStyles=mutableMapOf<String,Look>()
    var page by mutableStateOf(Page.CAR)
    val stack=mutableStateListOf<Page>()
    var sheet by mutableStateOf(Panel.NONE)
    var draft by mutableStateOf(Plan())
    var menu by mutableStateOf("")
    var shot by mutableStateOf(look.preferred)
    var rev by mutableIntStateOf(1)
    var flash by mutableIntStateOf(0)
    var unlocking = false
        private set
    var lockEvent by mutableIntStateOf(0)
    // A replay belongs to a single view change. A camera visit must never
    // inherit an old playback request from charging or from a demo session.
    private var replayShot by mutableIntStateOf(0)
    val replay get() = rev == replayShot && shot == "port" && !look.reduce
    val canReplayDemoCable get() = demo && car.demo && !look.reduce &&
        (car.plugged == true || car.port == true || car.charging == true)
    fun replayDemoCable() {
        if (!canReplayDemoCable) return
        view("port")
        replayShot = rev
        sheet = Panel.NONE
    }
    fun chargingStarted(old: Reading) {
        if (car.charging != true || car.plugged == false || old.charging == true ||
            look.reduce || !foreground || car.moving || cinema || page != Page.ENERGY ||
            shot != "port" || sheet != Panel.NONE) return
        if (!demo && (!car.active || car.status != "online" || timeMs() - car.chargeAt !in -5000L..90000L)) return
        if (demo != car.demo) return
        view("port")
        replayShot = rev
    }
    var retry by mutableIntStateOf(0)
    var cinema by mutableStateOf(false)
    var tour by mutableStateOf(false)
    var linked by mutableStateOf(true)
    var full by mutableStateOf(false)
    var now by mutableLongStateOf(timeMs())
    var foreground by mutableStateOf(false)
    var busy by mutableStateOf(false)
    var review by mutableStateOf<Review?>(null)
    var confirm by mutableStateOf<Ask?>(null)
    var verification by mutableStateOf<Verify?>(null)
    var notice by mutableStateOf("")
    var info by mutableStateOf("")
    var noticeSeq by mutableIntStateOf(0)
    var diagText by mutableStateOf("")
    var showModel by mutableStateOf(true)
    var reportSite by mutableStateOf(false)
    var reportTarget by mutableStateOf<ReportProfile?>(null)
    var reportQuiet by mutableStateOf(false)
    var reportCheck=0L
    var reportError by mutableStateOf("")
    fun checkReport(profile:ReportProfile,quiet:Boolean=false){
        if(!profile.valid || reportSite || reportQuiet)return
        reportTarget=profile;reportCheck=timeMs();reportError="";reportSite=!quiet;reportQuiet=quiet
    }
    var link by mutableStateOf(Link.OFF)
    var activeWindow by mutableLongStateOf(0)
    var actionStamp by mutableLongStateOf(0)
    var settingsRev by mutableIntStateOf(0)
    var previewRide by mutableStateOf(false)
    var pinOverride by mutableStateOf(false)
    var pendingUri by mutableStateOf<Uri?>(null)
    internal val shortcutMemory = ShortcutMemory()
    val cabinInput = CabinInput(this)
    val hub=DriveHub(this)
    val demo get()=route==Route.DEMO
    val welcome get()=route==Route.PREVIEW
    val title get()=look.nick.ifBlank{if(demo||welcome)look.model.family else car.name.ifBlank{car.model.ifBlank{look.model.family}}}
    val isStage get()=page in setOf(Page.CAR,Page.DOORS,Page.ENERGY,Page.CLIMATE,Page.STUDIO,Page.PLATE,Page.WHEEL)
    val language get()=Lex.choice
    fun wheelForm()=if(look.wheel=="photo")look.photoWheel else wheels.find{it.id==look.displayedWheel}?.form.orEmpty()
    fun distance(km:Double?,digits:Int=0)=if(km==null)"–" else arc(if(look.miles)km/1.609344 else km,digits)+if(look.miles)" mi" else " km"
    fun temp(c:Double?,unit:Boolean=true)=if(c==null)"–" else arc(if(look.fahrenheit)c*1.8+32 else c)+"°"+if(unit) {if(look.fahrenheit)"F" else "C"} else ""
    fun speed(k:Double?)=if(k==null)"–" else distance(k)+if(look.miles)"ph" else "/h"
    fun bool(k:String,initial:Boolean=false):Boolean {settingsRev;return store.getBoolean(k,initial)}
    fun set(k:String,v:Boolean){store.edit().putBoolean(k,v).apply();settingsRev++}
    fun toast(message:String){
        notice=message
        val s=++noticeSeq
        scope.launch{delay(if(message.length>60)6000 else 3100);if(s==noticeSeq)notice=""}
    }
    fun ask(title:String,message:String,positive:String=t("Weiter","Continue"),danger:Boolean=false,then:()->Unit){
        confirm=Ask(title,message,positive,danger,then)
    }
    fun auth(title:String,then:()->Unit){verification=Verify(title,then)}
    init {
        hub.restore()
        scope.launch {
            while(isActive) {
                if(foreground){
                    now=timeMs()
                    if(demo)tickDemo()
                    hub.tick(now)
                }
                delay(1000)
            }
        }
    }
    private fun tickDemo(){
        val old=car
        val next=old.advanceDemo(now)
        if(next!==old){
            car=next
            chargingStarted(old)
            if(old.charging!=next.charging)hub.publish()
        }
        if(previewRide)car=car.copy(movementAt=now)
    }
    fun visible(on:Boolean){
        if (!on) cabinInput.cancel()
        foreground=on
        Trace.event(if(on)EventCode.RESUME else EventCode.PAUSE)
        if(on){now=timeMs();if(demo)tickDemo();hub.resume()} else { previewRide=false;hub.pause() }
    }
    override fun onCleared(){hub.release();super.onCleared()}
    fun refreshDiag(){
        diagText=Trace.report(app,showModel)
    }
    private var saveTask:kotlinx.coroutines.Job?=null
    internal fun useSlot(vin:String){
        val next=when{vin.isNotBlank()->vin.slotID();demo||welcome->"demo";else->"other"}
        if (styleSlot != next) cabinInput.cancel()
        if(styleSlot!=next || styleSlot !in savedStyles) {
            saveTask?.cancel()
            savedStyles[styleSlot]?.let{previous->
                runCatching{vault.put("custom."+styleSlot,previous.asJson().toString())}.onFailure{Trace.event(EventCode.STORAGE_ERROR)}
            }
            styleSlot=next
            val l=savedStyles[next]?:read("custom."+next)?.let{Look.read(json(it))}?:run{
                val body=VehicleCodec.inferred(vin)
                if(body==null)Look() else Look().choose(modelOf(body.first),body.second).copy(follow=true)
            }
            look=l.copy(language=look.language,miles=look.miles.takeIf{styleSlot in savedStyles}?:l.miles,
                fahrenheit=look.fahrenheit.takeIf{styleSlot in savedStyles}?:l.fahrenheit)
            savedStyles[next]=look
            templates=runCatching{JSONArray(read("plans."+next)?:"[]").list(Plan::read)}.getOrDefault(emptyList())
            shot=look.preferred;rev++
        }
    }
    fun style(l:Look){
        if(l==look)return
        if(look.language!=l.language){Lex.change(l.language);store.edit().putString("lang",l.language).apply()}
        look=l
        val slot=styleSlot
        savedStyles[slot]=l
        saveTask?.cancel()
        saveTask=scope.launch{
            delay(85)
            withContext(Dispatchers.IO){
                runCatching{vault.put("custom."+slot,l.asJson().toString())}.onFailure{ Trace.event(EventCode.STORAGE_ERROR) }
            }
            if(slot==styleSlot)hub.appearanceChanged()
        }
    }
    fun select(route:Route){
        val old=this.route
        if(old!=route){
            hub.cancelPending()
            this.route=route
            store.edit().putString("mode",route.name).apply()
            info="";review=null;previewRide=false;activeWindow=0;reportSite=false;reportQuiet=false;reportError="";verification=null
            car=if(route in listOf(Route.PREVIEW,Route.DEMO))demoCar() else Reading()
            report=if(route==Route.DEMO)demoReport() else Report()
            if(route==Route.DEMO)Trace.event(EventCode.DEMO)
            hub.modeChanged()
        }
        go(Page.CAR)
    }
    fun view(camera:String=if(page==Page.CAR)look.preferred else "studio"){
        if(camera!="studio")tour=false
        shot=camera;rev++
    }
    fun go(dest:Page,remember:Boolean=true){
        if (dest != Page.CLIMATE) cabinInput.cancel()
        sheet=Panel.NONE;cinema=false;tour=false;menu="";full=false;pinOverride=false
        if(dest==Page.CAR)stack.clear() else if(remember && dest!=page){
            if(dest.ordinal<=Page.MORE.ordinal){stack.clear();stack.add(Page.CAR)}
            else if(stack.lastOrNull()!=page){ stack.add(page);if(stack.size>14)stack.removeAt(0) }
        }
        page=dest
        view(when(dest){Page.DOORS->"top";Page.ENERGY->"port";Page.WHEEL->"rim";Page.PLATE->"plate";Page.CAR->look.preferred;else->"studio"})
        Trace.event(when(dest){
            Page.CAR->EventCode.SCREEN_CAR;Page.DOORS->EventCode.SCREEN_DOORS;Page.CLIMATE->EventCode.SCREEN_CLIMATE;Page.ENERGY->EventCode.SCREEN_ENERGY
            Page.PLANS->EventCode.SCREEN_PLANS;Page.MORE->EventCode.SCREEN_MORE;Page.STUDIO,Page.WHEEL,Page.PLATE->EventCode.SCREEN_STUDIO
            Page.DISPLAY->EventCode.SCREEN_SETTINGS;Page.TRAVEL->EventCode.SCREEN_REPORT;else->EventCode.SCREEN_OTHER
        })
        if(dest==Page.DIAGNOSTICS)refreshDiag()
        if(dest in setOf(Page.PLANS,Page.SOFTWARE,Page.MEDIA))hub.requestDetails(dest)
    }
    fun back(){
        when{
            confirm!=null->confirm=null
            review!=null->review=null
            reportSite->reportSite=false
            sheet!=Panel.NONE->sheet=Panel.NONE
            cinema->{cinema=false;tour=false;view()}
            else->go(if(stack.isEmpty())Page.CAR else stack.removeAt(stack.lastIndex),false)
        }
    }
    fun openPlan(p:Plan){
        draft=p
        sheet=Panel.EDIT_PLAN
    }
    fun savePlan(p:Plan,remove:Boolean=false){
        val plan=if(p.id==0L){
            var id=timeMs()/1000 + if(demo)0 else templates.size+car.plans.size
            while((templates+car.plans).any{it.id==id})id++
            p.copy(id=id)
        }else p
        if(!plan.valid)return toast(t("Zeitplan prüfen","Check the schedule"))
        if(plan.local){
            val next=templates.filterNot{it.id==plan.id}+if(remove)emptyList() else listOf(plan)
            if(next.size>80)return toast(t("Zu viele Vorlagen","Too many templates"))
            runCatching{vault.put("plans."+styleSlot,JSONArray(next.map{it.asJson()}).toString())}.onFailure{return toast(t("Speichern fehlgeschlagen","Could not save"))}
            templates=next
            Signals.reminder(app,if(remove)plan.copy(enabled=false) else plan,styleSlot)
            sheet=Panel.NONE
            toast(if(remove)t("Gelöscht","Deleted") else t("Vorlage gespeichert","Template saved"))
        }else{
            val op=if(plan.charge){if(remove)"removeChargePlan" else "addChargePlan"}else if(remove)"removePrecondition" else "addPrecondition"
            if(!demo && !remove && !plan.hasPoint)return toast(t("Standort fehlt","Location required"))
            sheet=Panel.NONE
            act(Job(op,plan=plan))
        }
    }
    fun act(j:Job){
        if(busy || review!=null || verification!=null || confirm!=null)return
        if(demo){
            val old=car
            car=car.simulate(j)
            feedback(j,old)
            if(j.op in listOf("horn","garage","drive","flash"))toast(t("In der Demo simuliert","Simulated in the demo"))
            hub.publish()
        }else if(!welcome)hub.request(j)
    }
    fun act(op:String,value:Number=0,other:Number=0)=act(Job(op,value.toDouble(),other.toDouble()))
    fun feedback(j:Job,old:Reading){
        cabinInput.acknowledge(j)
        if(j.op=="flash")flash++
        if(j.op=="unlock"||j.op=="lock"){
            unlocking=j.op=="unlock"
            lockEvent++
        }
        if(j.op in listOf("chargeOpen","chargeClose","start","stop")&&page==Page.ENERGY)view("port")
        if(demo)chargingStarted(old)
        if(j.op=="frunk" || j.op=="trunk" || j.op=="closeTrunk")view(if(j.op=="frunk")"front" else "rear")
    }
    fun quick(k:String){
        val c=car
        when(k){
            "lock"->act(if(c.locked==true)"unlock" else "lock")
            "climate"->act(if(c.climate==true)"off" else "heat")
            "charge"->if(c.plugged==false)go(Page.ENERGY) else act(if(c.charging==true)"stop" else "start")
            "trunk"->act(if(c.trunk==true)"closeTrunk" else "trunk")
            "frunk","flash"->act(k)
            "windows"->act(if(c.anyWindow==true)"windows" else "vent")
            "sentry"->act(k,if(c.sentry==true)0 else 1)
            "defrost"->act(k,if(c.defrost==true)0 else 1)
            "media"->go(Page.MEDIA)
            "journeys"->go(Page.TRAVEL)
            "planner"->go(Page.PLANS)
            "tires"->{view("tires");cinema=true}
        }
    }
    fun radioLabel()=when(link){
        Link.OFF->t("Aus","Off"); Link.PERMISSION->t("Berechtigung fehlt","Permission required")
        Link.SEARCH->t("Suche","Searching");Link.CONNECT->t("Verbinden","Connecting");Link.VERIFY->t("Prüfen","Verifying")
        Link.APPROVE->t("Im Auto bestätigen","Approve in the car");Link.READY->t("Verbunden","Connected")
        Link.SLEEP->t("Schläft","Asleep");Link.LOST->t("Unterbrochen","Disconnected");Link.REJECTED->t("Abgelehnt","Rejected")
        Link.NOKEY->t("Schlüssel fehlt","Key required");Link.ADDED->t("Gekoppelt","Paired");Link.UNSUPPORTED->t("Nicht verfügbar","Unavailable")
    }
}
data class Ask(val title:String,val msg:String,val ok:String,val danger:Boolean,val action:()->Unit)
data class Verify(val title:String,val action:()->Unit)
