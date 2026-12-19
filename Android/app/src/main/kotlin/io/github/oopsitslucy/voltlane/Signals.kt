package io.github.oopsitslucy.voltlane

import android.app.*
import android.appwidget.*
import android.content.*
import android.content.pm.ServiceInfo
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.graphics.Color
import android.os.Build
import android.os.IBinder
import android.util.AtomicFile
import android.widget.RemoteViews
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalContext
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.*
import org.json.JSONArray
import java.io.File
import java.time.*
import java.util.concurrent.TimeUnit
import kotlin.math.*

@Composable fun AllowNotices(b:Boolean) {
    val context=LocalContext.current
    val ask=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()){if(!it)Trace.event(EventCode.NOTICE_BLOCKED)}
    LaunchedEffect(b){if(b&&Build.VERSION.SDK_INT>=33 && !Signals.allowed(context))ask.launch(android.Manifest.permission.POST_NOTIFICATIONS)}
}
private const val LIVE=3227
private const val SYNC=3228
private const val UPDATES="firmware"
private const val ACTIVITY="activity"
private const val ALARM="plan"
private const val NEARBY="nearby"
private const val CACHE_WORK="status-cache"
private fun openApp(c:Context,page:Page)=PendingIntent.getActivity(c,page.ordinal,Intent(c,MainActivity::class.java).apply {
    action="lane.view";putExtra("page",page.name);flags=Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
},PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

data class ActivityCard(val title:String,val message:String,val page:Page,val stamp:Long,val ttl:Long)
object ActivityPolicy {
    fun hasClimate(car:Reading,now:Long):Boolean{
        val mode=car.keeper?:0
        val target=car.left
        val inside=car.inside
        val trip=car.moving && car.movementAt>=car.climateAt-30000
        val preparing=target!=null && inside!=null && abs(inside-target)>.55 && !trip && car.occupied!=true
        val ttl=when{car.source==Source.BLUETOOTH||car.localFields.isNotEmpty()->55000L;mode==0->100000L;else->1210000L}
        return car.climate==true && car.climateAt>0L && now-car.climateAt in 0 until ttl && (mode>0||preparing)
    }
    fun card(car:Reading,now:Long,charge:Boolean,climate:Boolean,guard:Boolean,fahrenheit:Boolean):ActivityCard? {
        if(car.demo || car.source in listOf(Source.EMPTY,Source.REPORT))return null
        fun recent(s:Long,period:Long)=s>0L && now-s in 0 until period
        val age=if(car.source==Source.BLUETOOTH || car.localFields.isNotEmpty())55000L else 1210000L
        val items=mutableListOf<ActivityCard>()
        if(charge && car.charging==true && recent(car.chargeAt,age)){
            val details=listOfNotNull(car.battery?.let{arc(it,0)+" %"},car.power?.let{arc(it)+" kW"},car.eta?.takeIf{it>now}?.let{clock(it)}).joinToString(" · ")
            items+=ActivityCard(t("Lädt","Charging"),details,Page.ENERGY,car.chargeAt,age)
        }
        val mode=car.keeper?:0
        val target=car.left
        val inside=car.inside
        val trip=car.moving && car.movementAt>=car.climateAt-30000
        val preparing=target!=null && inside!=null && abs(inside-target)>.55 && !trip && car.occupied!=true
        val ttl=if(mode==0)min(age,100000L) else age
        if(climate && hasClimate(car,now)){
            fun temp(x:Double?)=x?.let{if(fahrenheit)arc(it*1.8+32)+" °F" else arc(it)+" °C"}
            val label=when(mode){1->t("Klima halten","Keep climate");2->t("Hund","Dog");3->"Camp";else->Page.CLIMATE.label()}
            items+=ActivityCard(label,listOfNotNull(temp(inside),temp(target)).joinToString(" → "),Page.CLIMATE,car.climateAt,ttl)
        }
        if(guard && car.sentry==true && recent(car.bodyAt,age))
            items+=ActivityCard(t("Wächter aktiv","Sentry on"),"",Page.SECURITY,car.bodyAt,age)
        if(items.isEmpty())return null
        val end=items.minOf{it.stamp+it.ttl}
        val stamp=items.minOf{it.stamp}
        val headline=items.joinToString("  ·  "){it.title}
        val message=(items.map{it.message}.filter{it.isNotBlank()}+listOf(t("Stand","As of")+" "+clock(stamp))).joinToString("  ·  ")
        return ActivityCard(headline,message,items.first().page,stamp,end-now)
    }
}
object Signals {
    fun allowed(c:Context)= (Build.VERSION.SDK_INT<33 || c.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)==PackageManager.PERMISSION_GRANTED)
        && NotificationManagerCompat.from(c).areNotificationsEnabled()
    private fun manager(c:Context)=c.getSystemService(NotificationManager::class.java)
    fun build(c:Context,channel:String,title:String,text:String,page:Page):NotificationCompat.Builder{
        val label=when(channel){UPDATES->t("Fahrzeugupdates","Vehicle updates");ACTIVITY->t("Fahrzeugstatus","Vehicle status");ALARM->Page.PLANS.label();else->"Bluetooth"}
        val quiet=channel==ACTIVITY||channel==NEARBY
        manager(c).createNotificationChannel(NotificationChannel(channel,label,if(quiet)NotificationManager.IMPORTANCE_LOW else NotificationManager.IMPORTANCE_DEFAULT))
        return NotificationCompat.Builder(c,channel).setSmallIcon(R.drawable.lane).setColor(Color.rgb(99,229,205)).setContentTitle(title)
            .setContentText(text).setStyle(NotificationCompat.BigTextStyle().bigText(text)).setContentIntent(openApp(c,page))
            .setAutoCancel(!quiet).setOnlyAlertOnce(quiet).setSilent(quiet)
            .setVisibility(if(channel==ACTIVITY)NotificationCompat.VISIBILITY_PUBLIC else NotificationCompat.VISIBILITY_PRIVATE)
    }
    fun notify(c:Context,id:Int,b:NotificationCompat.Builder):Boolean {
        if(!allowed(c))return false
        return try{
            val notice=b.build()
            if(manager(c).getNotificationChannel(notice.channelId)?.importance==NotificationManager.IMPORTANCE_NONE)return false
            manager(c).notify(id,notice);true
        }catch(_:Exception){Trace.event(EventCode.NOTICE_BLOCKED);false}
    }
    fun hasWidget(c:Context)=AppWidgetManager.getInstance(c).getAppWidgetIds(ComponentName(c,VoltWidget::class.java)).isNotEmpty()
    internal fun path(c:Context)=File(c.noBackupFilesDir,"widget.png")
    private const val PORTRAIT_KEY="widgetDesign.v1"
    @Volatile var portraitEpoch=0L
        private set
    fun portraitMatches(c:Context,style:String)=
        c.app.settings.getString(PORTRAIT_KEY,null)==style && path(c).isFile
    @Synchronized fun savePortrait(c:Context,b:ByteArray,style:String,epoch:Long):Boolean {
        if(epoch!=portraitEpoch)return false
        val options=BitmapFactory.Options().apply{inJustDecodeBounds=true}
        BitmapFactory.decodeByteArray(b,0,b.size,options)
        if(options.outWidth!=448 || options.outHeight!=240 || options.outMimeType!="image/png")return false
        return runCatching{
            val f=AtomicFile(path(c));val stream=f.startWrite()
            try{stream.write(b);f.finishWrite(stream)}catch(e:Exception){f.failWrite(stream);throw e}
            c.app.settings.edit().putString(PORTRAIT_KEY,style).apply()
            if(hasWidget(c))VoltWidget.render(c)
            true
        }.getOrDefault(false)
    }
    private var widgetToken=""
    private var lastWidget=0L
    private var workerOn:Boolean?=null
    private var lastCard=""
    @Volatile var foreground=false
    fun publish(g:Garage,v:String) {
        val c=g.app
        foreground=g.foreground
        val car=g.car
        val top=if(car.battery!=null)arc(car.battery,0)+" %   "+g.distance(car.range) else "VoltLane"
        val bottom=if(car.demo)t("Demo","Demo") else if(car.chargeAt>0)t("Stand","As of")+" "+clock(car.chargeAt) else t("Öffnen","Open")
        val tag=top+bottom
        if(widgetToken!=tag || timeMs()-lastWidget>60000){
            lastWidget=timeMs();widgetToken=tag
            runCatching{c.app.vault.put("widget",mapJson("top" to top,"bottom" to bottom).toString())}
            if(hasWidget(c))VoltWidget.render(c)
        }
        if(v.isEmpty() || g.demo || g.route==Route.REPORT){
            stopCard(c)
            worker(c,false)
            return
        }
        val data=g.store
        if(data.getBoolean("statusF",false)!=g.look.fahrenheit)data.edit().putBoolean("statusF",g.look.fahrenheit).apply()
        val on=activity(c,v,car)
        worker(c,on && g.hub.fleet && data.getBoolean("noticeCache",false))
    }
    @Synchronized fun activity(c:Context,vin:String,car:Reading):Boolean {
        val prefs=c.app.settings
        val now=timeMs()
        if(!allowed(c)){stopCard(c);return false}
        val x=car.update
        if(prefs.getBoolean("updates",false)&&x.active && x.version.matches(Regex("""^[0-9]{4}(?:\.[0-9]{1,5}){1,5}$""")) &&
            now-x.stamp in 0..86400000L && (car.version.isEmpty() || ControlGate.newer(x.version,car.version))){
            val ref="update."+(vin+"_"+x.version).slotID()
            val old=prefs.getInt(ref,0)
            val level=if(x.ready)2 else 1
            if(level>old){
                val title=if(x.ready)t("Installation verfügbar","Ready to install") else t("Fahrzeugupdate erkannt","Vehicle update detected")
                val b=build(c,UPDATES,title,"Tesla  ·  "+x.version,Page.SOFTWARE)
                if(notify(c,4200+level,b))prefs.edit().putInt(ref,level).apply()
            }
        }
        val card=ActivityPolicy.card(car,now,prefs.getBoolean("noticeCharge",false),prefs.getBoolean("noticeClimate",false),
            prefs.getBoolean("noticeSentry",false),prefs.getBoolean("statusF",false))
        if(card==null){stopCard(c);return false}
        val fingerprint=card.title+card.message+card.stamp/10000
        if(lastCard!=fingerprint){
            val b=build(c,ACTIVITY,card.title,card.message,card.page).setTimeoutAfter(card.ttl.coerceAtLeast(1)).setWhen(card.stamp)
            if(car.charging==true && car.battery!=null)b.setProgress(100,car.battery.roundToInt().coerceIn(0,100),false)
            if(notify(c,LIVE,b))lastCard=fingerprint
        }
        return true
    }
    private fun stopCard(c:Context){manager(c).cancel(LIVE);lastCard=""}
    @Synchronized internal fun worker(c:Context,on:Boolean) {
        if(workerOn==on)return
        val m=WorkManager.getInstance(c)
        if(!on)m.cancelUniqueWork(CACHE_WORK)
        else m.enqueueUniquePeriodicWork(CACHE_WORK,ExistingPeriodicWorkPolicy.KEEP,
            PeriodicWorkRequestBuilder<ActivityWorker>(15,TimeUnit.MINUTES).setInitialDelay(15,TimeUnit.MINUTES)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build())
        workerOn=on
    }
    @Synchronized fun clear(c:Context){
        portraitEpoch++
        c.app.settings.edit().remove(PORTRAIT_KEY).apply()
        stopCard(c);worker(c,false)
        manager(c).cancel(4201);manager(c).cancel(4202)
        c.app.vault.remove("widget")
        widgetToken=""
        path(c).delete()
        if(hasWidget(c))VoltWidget.render(c)
    }
    fun reminder(c:Context,p:Plan,slot:String) {
        val name="reminder-"+slot+"-"+p.id
        val m=WorkManager.getInstance(c)
        val due=p.next()?.atZone(ZoneId.systemDefault())?.toInstant()?.toEpochMilli()
        if(!p.reminder || !p.enabled || !p.local || due==null){m.cancelUniqueWork(name);return}
        val job=OneTimeWorkRequestBuilder<ReminderWorker>().setInitialDelay(max(0,due-timeMs()),TimeUnit.MILLISECONDS)
            .setInputData(workDataOf("id" to p.id,"due" to due,"profile" to slot)).build()
        m.enqueueUniqueWork(name,ExistingWorkPolicy.REPLACE,job)
    }
}
class VoltWidget:AppWidgetProvider(){
    override fun onUpdate(c:Context,m:AppWidgetManager,ids:IntArray){render(c)}
    override fun onAppWidgetOptionsChanged(c:Context,m:AppWidgetManager,id:Int,opts:android.os.Bundle){render(c)}
    companion object{
        fun render(c:Context) {
            val m=AppWidgetManager.getInstance(c)
            val ids=m.getAppWidgetIds(ComponentName(c,VoltWidget::class.java))
            if(ids.isEmpty())return
            val data=runCatching{json(c.app.vault.read("widget"))}.getOrDefault(org.json.JSONObject())
            val f=Signals.path(c)
            val bitmap=if(f.isFile)BitmapFactory.decodeFile(f.path)else null
            for(id in ids)runCatching{
                val options=m.getAppWidgetOptions(id)
                val rv=RemoteViews(c.packageName,R.layout.widget)
                rv.setTextViewText(R.id.widget_top,data.str("top").ifBlank{"VoltLane"})
                rv.setTextViewText(R.id.widget_bottom,data.str("bottom"))
                val tall=options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT,200)>78
                if(tall && bitmap!=null)rv.setImageViewBitmap(R.id.widget_car,bitmap)
                else rv.setImageViewResource(R.id.widget_car,if(tall)R.drawable.widget_mark else 0)
                rv.setOnClickPendingIntent(R.id.tile,openApp(c,Page.CAR))
                m.updateAppWidget(id,rv)
            }
        }
    }
}
class ReminderWorker(private val c:Context,p:WorkerParameters):Worker(c,p){
    override fun doWork():Result {
        val id=inputData.getLong("id",0)
        val due=inputData.getLong("due",0)
        val slot=inputData.getString("profile")?:return Result.success()
        val item=runCatching{JSONArray(c.app.vault.read("plans."+slot)?:"[]").list(Plan::read).firstOrNull{it.local && it.reminder && it.enabled && it.id==id}}.getOrNull()?:return Result.success()
        if(timeMs()-due in 0..3600000L)Signals.notify(c,10000+(id%500000).toInt(),Signals.build(c,ALARM,t("Erinnerung","Reminder"),
            (if(item.charge)Page.ENERGY else Page.CLIMATE).label()+"  ·  "+clock(due),Page.PLANS))
        if(!item.once)Signals.reminder(c,item,slot)
        return Result.success()
    }
}
class ActivityWorker(private val c:Context,p:WorkerParameters):Worker(c,p) {
    override fun doWork():Result {
        val prefs=c.app.settings
        val vault=c.app.vault
        fun eligible()=!Signals.foreground && prefs.getString("mode","")==Route.FLEET.name && prefs.getBoolean("noticeCache",false)&&
            listOf("noticeClimate","noticeCharge","noticeSentry").any{prefs.getBoolean(it,false)} && Signals.allowed(c)
        if(!eligible() || timeMs()-prefs.getLong("recentWorker",0)<900000L)return Result.success()
        Trace.event(EventCode.WORKER_START)
        try{
            val v=vault.read("selected")?.takeIf(VehicleCodec::validVin)?:return Result.success()
            val api=Fleet(vault,DeviceKeys(vault))
            val a=Access.read(vault)?:return Result.success()
            if(!prefs.edit().putLong("recentWorker",timeMs()).commit())return Result.success()
            val data=api.data(api.session(a.identity),v,true)
            if(eligible() && vault.read("selected")==v && Access.read(vault)?.identity==a.identity){
                val snap=VehicleCodec.read(data,Source.CACHE,v)
                if(!Signals.activity(c,v,snap))Signals.worker(c,false)
            }
        }catch(e:Exception){e.problem().record();Signals.worker(c,false)}
        finally{Trace.event(EventCode.WORKER_END)}
        return Result.success()
    }
}

class DriveService:Service() {
    companion object {
        @Volatile var online=false
        var stopAction:(()->Unit)?=null
        fun start(c:Context){
            if(online || !Discovery.allowed(c) || !Signals.allowed(c))return
            runCatching{ContextCompat.startForegroundService(c,Intent(c,DriveService::class.java))}.onFailure{Trace.event(EventCode.NOTICE_BLOCKED)}
        }
        fun stop(c:Context){c.stopService(Intent(c,DriveService::class.java))}
    }
    override fun onBind(intent:Intent?):IBinder?=null
    override fun onStartCommand(i:Intent?,flags:Int,id:Int):Int{
        val pending=PendingIntent.getBroadcast(this,91,Intent(this,StopReceiver::class.java),PendingIntent.FLAG_IMMUTABLE)
        val n=Signals.build(this,NEARBY,"VoltLane  ·  Bluetooth",t("Suche in der Nähe ist aktiv","Nearby monitoring is active"),Page.RADIO)
            .setOngoing(true).addAction(0,t("Beenden","Stop"),pending).build()
        try{
            if(Build.VERSION.SDK_INT>=29)startForeground(SYNC,n,ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            else startForeground(SYNC,n)
            online=true
        }catch(_:Exception){Trace.event(EventCode.NOTICE_BLOCKED);stopAction?.invoke();stopSelf()}
        return START_NOT_STICKY
    }
    override fun onDestroy(){online=false;super.onDestroy()}
}
class StopReceiver:BroadcastReceiver(){
    override fun onReceive(c:Context,i:Intent){DriveService.stopAction?.invoke();DriveService.stop(c)}
}
