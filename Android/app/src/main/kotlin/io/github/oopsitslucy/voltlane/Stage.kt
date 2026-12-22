package io.github.oopsitslucy.voltlane

import android.annotation.SuppressLint
import android.content.Context
import android.net.Uri
import android.view.MotionEvent
import android.webkit.*
import android.graphics.Color as AndroidColor
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import androidx.compose.runtime.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.draw.*
import androidx.compose.material3.*
import org.json.*
import java.io.ByteArrayInputStream
import kotlinx.coroutines.delay
import kotlin.math.*

private const val HOST="appassets.androidplatform.net"
private const val ORIGIN="https://appassets.androidplatform.net"
private val allowed=Regex("/studio/(Studio[.]html|android[.]js|Studio[.]js|Body-(CT|HL|J|SA|SP|X2|XF|Y)[.]js)")
private fun blocked()=WebResourceResponse("text/plain","utf-8",403,"Denied",emptyMap(),ByteArrayInputStream(ByteArray(0)))

internal fun Garage.renderParams(zoom:Boolean=false):JSONObject{
    val c=car
    val l=look
    val show=!welcome
    val cabin=show && page==Page.CLIMATE && !cinema
    val fresh=if(c.gear in listOf("R","D","N") || (c.speed?:0.0)>0)c.motionFresh(now) else false
    val run=(c.demo || (c.active && c.status=="online" && now-c.chargeAt in -5000..95000)) && c.charging==true && !c.moving
    val winter=(l.winter=="on" || (l.winter=="auto" && c.santa)) && page !in listOf(Page.WHEEL,Page.PLATE,Page.DOORS)
    val d=mapJson(
        "earlyConsole" to VehicleCodec.earlyConsole(l,hub.vin),"cabinMap" to cabin,"cabinZoom" to (cabin&&zoom),"rightHand" to l.right,"accent" to "#${l.accent}",
        "series" to l.series,"edition" to l.edition,"paint" to "#${l.paint}","rims" to "#${l.displayedRims}","calipers" to l.calipers.let{if(it.isEmpty())"" else "#$it"},"seats" to "#${l.seats}",
        "wheel" to wheelForm(),"studio" to (if(l.night && java.time.LocalTime.now().hour !in 7..18)"midnight" else l.studio),"satin" to l.satin,"trim" to l.trim,"tinted" to l.tinted,
        "spoiler" to l.lip,"plateArt" to l.plateData(l.hiddenPlate),"plate" to if(l.hiddenPlate)"VOLTLANE" else l.plate,
        "shot" to rev,"angle" to shot,"tour" to (cinema && tour && !l.reduce),"inDrawer" to (!cinema && !welcome),
        "paused" to (!foreground || !isStage || reportSite),"flash" to flash,"lockEvent" to lockEvent,"unlocking" to unlocking,
        "reduce" to l.reduce,"replay" to replay,"markers" to (show && (l.markers || pinOverride) && page!=Page.DOORS && !winter),
        "locked" to c.locked,"inGear" to (fresh || c.moving),"frunk" to (c.frunk==true),"trunk" to (c.trunk==true),"chargePort" to (show && c.port==true),
        "charging" to (show && run),"plugged" to (show && (c.plugged==true||run) && !c.moving),
        "winter" to winter,"runningLights" to l.lights,"effects" to l.fx,"language" to language,"decimal" to if(language=="en")"." else ",",
        "wheelNames" to JSONArray(listOf(t("VL","FL"),t("VR","FR"),t("HL","RL"),t("HR","RR"))),
        "pinLabels" to mapJson("pin-frunk" to t("Frunk","Frunk"),"pin-trunk" to t("Kofferraum","Trunk"),"pin-charge" to t("Laden","Charge"),
            "pin-guard" to t("Türen","Doors"),"pin-climate" to t("Klima","Climate")),
        "climate" to (c.climate==true && (c.active||c.demo)),"heating" to ((c.left?:0.0)>(c.inside?:50.0)),
        "pressure" to if(shot=="tires") JSONArray(c.pressures.mapIndexed{i,p->mapJson("bar" to (p?:-1.0),"warn" to c.warn[i])}) else JSONArray(),
        "defrost" to (c.defrost==true),"heatLevels" to JSONArray((if (cabin) cabinInput.preview else c).heat.map{it?:0}))
    doorKeys.forEachIndexed{i,k->d.put(k,c.doors.getOrNull(i)==true);d.put(k.replace("door","win"),c.windows.getOrNull(i)==true)}
    if(fresh && (page==Page.CAR || cinema)){
        d.put("metres",abs(c.speed?:0.0)/3.6*(if(c.gear=="R")-1 else 1))
        d.put("until",c.movementAt+(if(c.source==Source.BLUETOOTH)4300 else 33500))
    }
    return d
}
@SuppressLint("SetJavaScriptEnabled","ViewConstructor")
class StageBrowser(context:Context,val g:Garage,val state:(String)->Unit):WebView(context){
    private var ready=false
    private var alive=true
    private var last=""
    private var sent=0
    private var portraitRetries=0
    private var scheduled=false
    private var firstPaint=false
    private var stopped=false
    private val flush=Runnable{
        scheduled=false
        if(ready && alive && last.isNotEmpty()){
            val revision=++sent
            // JSON is always serialized as data. The renderer cannot execute any vehicle command.
            evaluateJavascript("(function(){try{window.snowUpdate(Object.assign($last,{drawID:$revision}));return true}catch(e){return false}})()"){result->
                if(alive && result=="false"){ Trace.event(EventCode.RENDER_FAIL);state("error") }
            }
        }
    }
    init{
        Trace.event(EventCode.RENDER_START)
        setBackgroundColor(AndroidColor.TRANSPARENT)
        isHorizontalScrollBarEnabled=false
        isVerticalScrollBarEnabled=false
        overScrollMode=OVER_SCROLL_NEVER
        settings.apply{
            javaScriptEnabled=true
            allowContentAccess=false;allowFileAccess=false
            domStorageEnabled=false;setGeolocationEnabled(false)
            mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
            cacheMode=WebSettings.LOAD_NO_CACHE
            mediaPlaybackRequiresUserGesture=true
            javaScriptCanOpenWindowsAutomatically=false
            setSupportMultipleWindows(false)
        }
        webViewClient=object:WebViewClient(){
            override fun shouldOverrideUrlLoading(v:WebView,r:WebResourceRequest)=true
            override fun shouldInterceptRequest(v:WebView,r:WebResourceRequest):WebResourceResponse{
                val u=r.url
                val path=u.encodedPath ?:return blocked()
                if(u.scheme!="https" || u.encodedAuthority!=HOST || r.method!="GET" || !allowed.matches(path))return blocked()
                return runCatching { WebResourceResponse(if(path.endsWith(".js"))"application/javascript" else "text/html","utf-8",context.assets.open(path.drop(1))) }.getOrElse{blocked()}
            }
            override fun onPageFinished(v:WebView,url:String){if(!ready&&alive) deliver()}
            override fun onRenderProcessGone(v:WebView,detail:RenderProcessGoneDetail):Boolean{
                alive=false;Trace.event(EventCode.RENDER_PROCESS_LOST);state("error");return true
            }
        }
        if(WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER)){
            WebViewCompat.addWebMessageListener(this,"LaneRenderer",setOf(ORIGIN)){_,message,origin,main,_->
                if(alive && main && origin.host==HOST && origin.scheme=="https"){
                    val raw=runCatching{message.data}.getOrNull()
                    if(raw!=null && raw.length<=48)onEvent(raw)
                }
            }
            loadUrl("$ORIGIN/studio/Studio.html")
        }else post{Trace.event(EventCode.GL_UNAVAILABLE);state("error")}
    }
    private fun onEvent(e:String){
        when(e){
            "ready"->{ready=true;Trace.event(EventCode.RENDER_READY);deliver()}
            "present"->{if(!firstPaint){firstPaint=true;state("ok");Trace.event(EventCode.RENDER_SHOWN)}}
            "error"->{Trace.event(EventCode.RENDER_FAIL);state("error")}
            "reset-view"->g.view()
            "manual"->g.tour=false
            "pin-frunk","pin-trunk","pin-guard"->g.go(Page.DOORS)
            "pin-charge"->g.go(Page.ENERGY)
            "pin-climate"->g.go(Page.CLIMATE)
            else->when{
                e.startsWith("painted:")->{
                    if(!firstPaint){state("ok");firstPaint=true;Trace.event(EventCode.RENDER_SHOWN)}
                    requestPortrait()
                }
                e=="idle-view:${g.rev}" && g.look.motionHome && !g.tour && g.page==Page.CAR && !g.cinema ->g.view()
            }
        }
    }
    // Prepare one plate-free thumbnail while the renderer is already running,
    // so the very first widget can use it without launching a WebView in the background.
    private val portraitFields=listOf("series","edition","paint","rims","calipers","wheel","seats","studio","trim","satin","tinted","spoiler")
    private fun portraitStyle(d:JSONObject)=
        (BuildConfig.VERSION_CODE.toString()+"|"+portraitFields.joinToString("|"){d.optString(it)}).slotID()
    private val portrait=Runnable{capturePortrait()}
    private fun capturePortrait(){
        if(!alive || !ready || !firstPaint || !g.foreground || !g.isStage || g.welcome || stopped || last.isEmpty())return
        if(g.page==Page.WHEEL || g.page==Page.PLATE || g.car.moving)return
        val epoch=Signals.portraitEpoch
        val data=json(last)
        val key=portraitStyle(data)
        if(Signals.portraitMatches(context,key))return
        val style=JSONObject().apply{for(field in portraitFields)put(field,data.opt(field))}
        evaluateJavascript("window.studioPortrait?.($style)"){value->
            if(!alive || !g.foreground || g.welcome || epoch!=Signals.portraitEpoch || key!=portraitStyle(json(last)))return@evaluateJavascript
            if(value.isNullOrEmpty() || value.length !in 512..600000){
                if(portraitRetries++<2)postDelayed(portrait,850)
                return@evaluateJavascript
            }
            val pixels=runCatching{(JSONTokener(value).nextValue() as String).b64decode()}.getOrNull()?:return@evaluateJavascript
            if(Signals.savePortrait(context,pixels,key,epoch))Trace.event(EventCode.WIDGET_RENDER)
        }
    }
    fun requestPortrait(){
        removeCallbacks(portrait)
        portraitRetries=0
        postDelayed(portrait,750)
    }
    private fun deliver(){if(!scheduled && ready && alive){scheduled=true;post(flush)}}
    fun params(text:String,visible:Boolean){
        if(!alive)return
        if(stopped==visible){
            stopped=!visible
            if(visible){onResume();evaluateJavascript("window.snowRedraw?.()",null);requestPortrait()}else{evaluateJavascript("window.snowDetach?.()",null);onPause()}
        }
        if(last!=text){last=text;deliver()}
    }
    override fun performClick()=super.performClick()
    override fun onTouchEvent(event:MotionEvent):Boolean{
        if(g.page==Page.CLIMATE && !g.cinema && !g.welcome)return false
        parent?.requestDisallowInterceptTouchEvent(event.actionMasked!=MotionEvent.ACTION_UP && event.actionMasked!=MotionEvent.ACTION_CANCEL)
        return super.onTouchEvent(event)
    }
    fun finish(){
        if(alive)stopLoading()
        alive=false
        removeCallbacks(portrait);removeCallbacks(flush)
        destroy()
    }
}
@Composable fun GarageStage(g:Garage,mod:Modifier=Modifier){
    val retry=g.retry
    key(retry) {
        var phase by remember{mutableStateOf("loading")}
        val map=g.page==Page.CLIMATE && !g.cinema && !g.welcome && !g.reportSite
        var zoom by remember(map){mutableStateOf(false)}
        val param=g.renderParams(zoom).toString()
        val on=g.foreground && g.isStage && !g.reportSite
        LaunchedEffect(phase,on){
            if(on && phase=="loading"){delay(22000);if(phase=="loading")phase="slow"}
        }
        Box(mod,contentAlignment=Alignment.Center){
            if(phase!="error"){
                AndroidView(factory={StageBrowser(it,g){s->phase=s}},modifier=Modifier.fillMaxSize(),
                    onRelease={it.finish()},update={it.params(param,on)})
            }
            if(map && phase=="ok" && on)Cabin(g,zoom){zoom=!zoom}
            if(phase!="ok" && on){
                Column(horizontalAlignment=Alignment.CenterHorizontally){
                    if(phase!="error"){
                        Box(contentAlignment=Alignment.Center){
                            CircularProgressIndicator(modifier=Modifier.size(70.dp),strokeWidth=1.6.dp,color=accent(g),trackColor=Color.White.copy(.07f))
                            Icon(androidx.compose.ui.res.painterResource(R.drawable.lane),"VoltLane",tint=accent(g),modifier=Modifier.size(35.dp))
                        }
                    }
                    if(phase=="slow" || phase=="error"){
                        Text(if(phase=="slow")t("3D wird geladen …","Loading 3D…") else t("3D konnte nicht starten","3D could not start"),color=Color.White)
                        TextButton(onClick={g.retry++}){Text(t("Erneut versuchen","Try again"))}
                    }
                }
            }
        }
    }
}
