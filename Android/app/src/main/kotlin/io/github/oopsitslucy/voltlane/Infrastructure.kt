package io.github.oopsitslucy.voltlane

import android.app.Application
import android.content.*
import android.content.pm.PackageManager
import android.os.*
import android.security.keystore.*
import android.util.Base64
import android.webkit.WebView
import androidx.core.content.FileProvider
import androidx.compose.runtime.*
import org.json.*
import java.io.File
import java.security.KeyStore
import java.util.Locale
import java.util.concurrent.Executors
import javax.crypto.*
import javax.crypto.spec.GCMParameterSpec

class VoltApp:Application(){
    lateinit var vault:Vault
    val settings by lazy {getSharedPreferences("settings",MODE_PRIVATE)}
    override fun onCreate(){
        super.onCreate()
        Trace.init(this)
        vault=Vault(this)
        Lex.setup(this,settings.getString("lang","").orEmpty())
        File(cacheDir,"outgoing").listFiles()?.filter{timeMs()-it.lastModified()>3600000L}?.forEach{it.delete()}
        Trace.event(EventCode.APP_START)
    }
}
val Context.app:VoltApp get()=applicationContext as VoltApp
fun ByteArray.b64()=Base64.encodeToString(this,Base64.NO_WRAP)
fun String.b64decode()=Base64.decode(this,Base64.DEFAULT)
fun ByteArray.url64()=Base64.encodeToString(this,Base64.NO_WRAP or Base64.NO_PADDING or Base64.URL_SAFE)
fun String.urlDecode()=Base64.decode(this,Base64.NO_WRAP or Base64.NO_PADDING or Base64.URL_SAFE)

// A record cannot be moved to another vehicle or slot. Nothing here is backed up.
class Vault(context:Context){
    private val data=context.getSharedPreferences("sealed-v1",Context.MODE_PRIVATE)
    private val aes by lazy {
        val store=KeyStore.getInstance("AndroidKeyStore").apply {load(null)}
        (store.getKey(ALIAS,null) as? SecretKey) ?: KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(ALIAS,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true).setKeySize(256).build())
        }.generateKey()
    }
    fun has(k:String)=data.contains(k)
    @Synchronized fun putBytes(k:String,plain:ByteArray){
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,aes)
        cipher.updateAAD(k.toByteArray())
        val box=cipher.iv+cipher.doFinal(plain)
        check(data.edit().putString(k,box.b64()).commit())
    }
    @Synchronized fun bytes(k:String):ByteArray? {
        val box=data.getString(k,null)?.b64decode()?:return null
        require(box.size>=28)
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE,aes,GCMParameterSpec(128,box,0,12))
        c.updateAAD(k.toByteArray())
        return c.doFinal(box,12,box.size-12)
    }
    fun put(k:String,text:String){val raw=text.toByteArray();try{putBytes(k,raw)}finally{raw.fill(0)}}
    fun read(k:String)=bytes(k)?.let{try{String(it,Charsets.UTF_8)}finally{it.fill(0)}}
    @Synchronized fun remove(vararg keys:String){ if(!data.edit().apply{keys.forEach{remove(it)}}.commit())Trace.event(EventCode.STORAGE_ERROR) }
    companion object {private const val ALIAS="voltlane.android.store.v1"}
}

object Lex {
    private lateinit var assets:android.content.res.AssetManager
    var choice by mutableStateOf("en")
    private var table=JSONObject()
    private var en=JSONObject()
    fun setup(c:Context,l:String){assets=c.applicationContext.assets;en=load("en");change(l)}
    private fun load(s:String):JSONObject {
        fun read(file:String)=assets.open(file).bufferedReader().use{JSONObject(it.readText())}
        val table=read("strings-$s.json")
        if(s!="de"){
            val android=read("android-$s.json")
            for(key in android.keys())table.put(key,android.getString(key))
        }
        return table
    }
    fun change(l:String) {
        val v=(l.ifBlank{Locale.getDefault().language}).takeIf{it in LANGUAGES}?:"en"
        table=load(v)
        choice=v
    }
    fun tr(key:String,other:String):String {
        val l=choice
        if(l=="de")return key
        val s=table.optString(key,"")
        if(s.isNotBlank() && !s.contains("%@") && !s.contains("%lld") && !s.contains("%1$"))return s
        return other.ifBlank{en.optString(key,key)}
    }
}
fun t(de:String,en:String="")=Lex.tr(de,en)
fun yesNo(v:Boolean?)=when(v){true->t("An","On");false->t("Aus","Off");else->"–"}
fun opening(v:Boolean?)=when(v){true->t("Offen","Open");false->t("Zu","Closed");else->"–"}
fun lockText(v:Boolean?)=when(v){true->t("Verriegelt","Locked");false->t("Entriegelt","Unlocked");else->"–"}

// No string-valued logging API. Never attach Throwables, requests, screen contents,
// user input, raw traces, keys, identifiers, trip data, network addresses or readings.
enum class EventCode { APP_START, RESUME, PAUSE, RENDER_START, RENDER_READY, RENDER_SHOWN, RENDER_FAIL, RENDER_PROCESS_LOST, GL_UNAVAILABLE, BRIDGE_READY, BRIDGE_FAIL, SCREEN_CAR, SCREEN_DOORS, SCREEN_CLIMATE, SCREEN_ENERGY, SCREEN_PLANS, SCREEN_MORE, SCREEN_STUDIO, SCREEN_SETTINGS, SCREEN_REPORT, SCREEN_OTHER, DEMO, RADIO_SCAN, RADIO_LINK, RADIO_GATT, RADIO_WATCH, RADIO_FRAME, RADIO_PROOF, RADIO_UNPAIRED, RADIO_REST, RADIO_LOST, RADIO_FAIL, RADIO_TIMEOUT, RADIO_DENIED, RADIO_OFFER, API_REFRESH, API_LIVE, API_CACHED, API_TIMEOUT, API_RATE, API_AUTH, API_NETWORK, API_DENIED, API_BAD_REPLY, API_ASLEEP, AUTH_START, AUTH_CANCEL, AUTH_FAILURE, AUTH_OK, ACTION_START, ACTION_ACK, ACTION_DENIED, ACTION_UNKNOWN, ACTION_CANCEL, REPORT_FOUND, REPORT_INVALID, REPORT_SIGNIN, SYNC_CONNECTED, SYNC_ERROR, PHOTO_INVALID, PHOTO_DONE, WORKER_START, WORKER_END, NOTICE_BLOCKED, WIDGET_RENDER, STORAGE_ERROR, PERMISSION_DENIED, CRASH_IO, CRASH_ILLEGAL_STATE, CRASH_ARGUMENT, CRASH_OOM, CRASH_OTHER, JPEG_FAIL, DB_RESTORED, FAILED_SHARE }
object Trace {
    private lateinit var target:File
    private val rows=ArrayDeque<Pair<Long,EventCode>>()
    private val writer=Executors.newSingleThreadExecutor()
    var enabled by mutableStateOf(true)
    private set
    private var revision=0
    @Synchronized fun init(ctx:Context){
        target=File(ctx.noBackupFilesDir,"events.v1")
        enabled=ctx.getSharedPreferences("settings",0).getBoolean("diagnostics",true)
        if(enabled && target.length() in 1..24576) runCatching {
            target.readLines().takeLast(160).forEach {
                val n=it.substringBefore(' ').toLongOrNull()?:return@forEach
                val code=EventCode.entries.find{e->e.name==it.substringAfter(' ')}?:return@forEach
                if(timeMs()-n in 0..172800000L)rows.add(n to code)
            }
        }
        val prev=Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, err ->
            runCatching{
                event(when(err){is java.io.IOException->EventCode.CRASH_IO;is IllegalArgumentException->EventCode.CRASH_ARGUMENT;is IllegalStateException->EventCode.CRASH_ILLEGAL_STATE;is OutOfMemoryError->EventCode.CRASH_OOM;else->EventCode.CRASH_OTHER},true)
            }
            prev?.uncaughtException(thread,err)
        }
    }
    @Synchronized fun event(e:EventCode,immediate:Boolean=false){
        if(!enabled || !::target.isInitialized)return
        val now=timeMs()
        if(rows.lastOrNull()?.let{it.second==e && now-it.first<1500}==true)return
        rows.add(now to e)
        while(rows.size>160 || rows.firstOrNull()?.let{now-it.first>172800000L}==true) rows.removeFirst()
        val r=++revision
        if(immediate)flush(r) else writer.execute{flush(r)}
    }
    @Synchronized private fun flush(r:Int){
        if(r!=revision || !enabled)return
        runCatching{target.writeText(rows.joinToString("\n"){"${it.first} ${it.second.name}"})}
    }
    @Synchronized fun clear(){revision++;rows.clear();target.delete()}
    fun enable(ctx:Context,on:Boolean){enabled=on;ctx.app.settings.edit().putBoolean("diagnostics",on).apply();if(!on)clear()}
    @Synchronized fun report(ctx:Context,withModel:Boolean=true):String{
        val now=timeMs()
        val web=runCatching{WebView.getCurrentWebViewPackage()?.versionName?.takeWhile{it in "0123456789."}?.take(24)}.getOrNull()
        val c=ctx.resources.configuration
        val model=if(withModel) "${Build.MANUFACTURER} ${Build.MODEL}".filter{it.isLetterOrDigit() || it in " ._-+"}.take(78) else "hidden"
        return buildString {
            appendLine("VoltLane / Android diagnostics · 1")
            appendLine("Build ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
            appendLine("Android API ${Build.VERSION.SDK_INT} · ${Build.SUPPORTED_ABIS.firstOrNull()} · $model")
            appendLine("WebView ${web?:"–"} · ${c.screenWidthDp}×${c.screenHeightDp}dp · font ${c.fontScale} · ${Lex.choice}")
            appendLine("Relative time · last 48 h · up to 160 events")
            appendLine()
            rows.filter{now-it.first in 0..172800000L}.forEach { (stamp,e)->appendLine("-${(now-stamp)/1000}s  ${e.name}") }
        }.trimEnd()+"\n"
    }
}

fun shareText(ctx:Context,fileName:String,content:String,media:String="text/plain"){
    require(fileName.matches(Regex("[A-Za-z0-9._-]{1,70}")) && !fileName.startsWith("."))
    val dir=File(ctx.cacheDir,"outgoing").apply{mkdirs()}
    val f=File(dir,fileName)
    f.writeText(content)
    val uri=FileProvider.getUriForFile(ctx,BuildConfig.APPLICATION_ID+".share",f)
    val i=Intent(Intent.ACTION_SEND).apply{
        type=media
        putExtra(Intent.EXTRA_STREAM,uri)
        clipData=ClipData.newUri(ctx.contentResolver,fileName,uri)
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
    ctx.startActivity(Intent.createChooser(i,t("Teilen","Share")))
}
