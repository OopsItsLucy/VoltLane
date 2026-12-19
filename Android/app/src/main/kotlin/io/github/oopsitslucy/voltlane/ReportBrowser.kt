package io.github.oopsitslucy.voltlane

import androidx.compose.runtime.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.gestures.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import kotlinx.coroutines.launch
import kotlinx.coroutines.delay
import kotlin.math.*

import android.net.Uri
import android.webkit.*
import android.annotation.SuppressLint
import android.graphics.Bitmap
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.SecureFlagPolicy
import java.time.*
import org.json.*

@Composable fun ReportSettings(g:Garage) {
    val profile=remember(g.report.observed,g.route,g.hub.vin){if(g.demo)null else Reports.profile(g)}
    var name by remember(profile){mutableStateOf(profile?.name?:g.car.name)}
    var slot by remember(profile){mutableStateOf((profile?.slot?:1).toString())}
    var edit by remember(profile){mutableStateOf(false)}
    BoxGroup{
        Item(I.Insights,"Not a Tesla App",if(profile==null)t("Verbinden","Connect")else dateText(g.report.observed),
            detail=if(profile==null)t("Kilometer, Prognose und Firmware","Mileage, forecast and firmware")else profile.name){edit=!edit}
        if(profile!=null && !g.demo) {
            Line();Toggle(g,t("Automatisch abrufen","Refresh automatically"),g.bool("reportAuto"),I.Sync,
                t("Alle fünf Minuten bei offener App.","Every five minutes while the app is open.")){
                g.set("reportAuto",it);if(!it)g.reportQuiet=false
            }
        }
        if(edit){
            Line();H()
            Hint(t("Inoffizielle Anbindung an deine Fahrzeugseiten. Gib den Namen genau wie in der Überschrift und die Nummer aus /vehicles/1/drives ein. Deine Anmeldung findet auf der Webseite statt.",
                "Unofficial connection to your vehicle pages. Enter the exact heading and the vehicle number in /vehicles/1/drives. Sign in on the website."))
            H()
            Field(name,t("Fahrzeugname im Bericht","Vehicle name in report"),limit=80){name=it}
            Field(slot,t("Fahrzeugnummer im Bericht","Vehicle number in report"),limit=4){slot=it.filter(Char::isDigit)}
            val p=ReportProfile(name.trim(),slot.toIntOrNull()?:0)
            H(9)
            MainButton(g,if(profile==null)t("Bericht verbinden","Connect report")else t("Fahrbericht aktualisieren","Refresh report"),I.OpenInNew,
                enabled=p.valid&&!g.busy&&!g.reportQuiet){
                g.checkReport(p)
            }
            if(profile!=null)Item(I.Logout,t("Fahrbericht trennen","Disconnect report"),color=Danger){
                g.ask(t("Verbindung trennen?","Disconnect?"),t("Gespeicherte Berichte dieses Fahrzeugs und die Website-Sitzung werden entfernt.",
                    "Removes saved reports for this vehicle and the website session."),t("Entfernen","Remove"),true){g.reportQuiet=false;Reports.forget(g)}
            }
            H()
        }
    }
    if(g.reportQuiet)LinearProgressIndicator(M.fillMaxWidth(),color=accent(g))
    if(g.reportError.isNotBlank()){H(8);Hint(g.reportError,color=Fire)}
}

/** Login and the report pages run in a plain same-origin browser, without
 * a JavaScript interface, app credentials or access to local files. */
@SuppressLint("SetJavaScriptEnabled")
@Composable fun ReportBrowser(g:Garage) {
    val p=g.reportTarget?:return
    val quiet=g.reportQuiet
    val context=LocalContext.current
    val parser=remember{context.assets.open("Report.js").bufferedReader().use{it.readText()}}
    var web by remember{mutableStateOf<WebView?>(null)}
    var location by remember{mutableStateOf("")}
    var epoch by remember{mutableIntStateOf(0)}
    var phase by remember{mutableIntStateOf(0)}
    var message by remember{mutableStateOf("")}
    var drives by remember{mutableStateOf<JSONObject?>(null)}
    var alive by remember{mutableStateOf(true)}
    var landing by remember{mutableStateOf(false)}
    fun close(){alive=false;g.reportSite=false;g.reportQuiet=false}
    fun fail(reason:String){
        Trace.event(EventCode.REPORT_INVALID)
        message=reason
        if(quiet){g.reportError=reason;close()}
    }
    fun complete(history:JSONObject?) {
        if(!alive || g.reportTarget!=p)return
        val d=drives?:return
        runCatching{
            val r=Reports.parse(d,history,timeMs())
            val restore=if(r.releases.isEmpty()&&!g.demo&&Reports.profile(g)==p)r.copy(firmware=g.report.firmware,fsd=g.report.fsd,releases=g.report.releases) else r
            Reports.save(g,p,restore)
        }.onSuccess{
            Trace.event(EventCode.REPORT_FOUND);CookieManager.getInstance().flush()
            close()
            if(!quiet){g.go(Page.TRAVEL);g.toast(if(history==null)t("Fahrten geladen. Softwareverlauf fehlt.","Trips loaded. Software history unavailable.")else t("Fahrbericht aktualisiert","Report updated"))}
        }.onFailure{fail(t("Bericht konnte nicht geprüft werden.","Could not verify report."))}
    }
    val pane:@Composable ()->Unit={
        AndroidView(factory={ctx->WebView(ctx).apply{
            setBackgroundColor(android.graphics.Color.WHITE)
            settings.apply{
                javaScriptEnabled=true;domStorageEnabled=true
                allowFileAccess=false;allowContentAccess=false
                javaScriptCanOpenWindowsAutomatically=false
                mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
                cacheMode=WebSettings.LOAD_NO_CACHE
                setSupportMultipleWindows(false)
                setGeolocationEnabled(false)
            }
            CookieManager.getInstance().setAcceptThirdPartyCookies(this,false)
            webViewClient=object:WebViewClient(){
                override fun shouldOverrideUrlLoading(v:WebView,r:WebResourceRequest):Boolean{
                    if(!r.isForMainFrame)return r.url.scheme!="https"
                    if(!Reports.allowed(r.url))return true
                    if(quiet && r.url.path?.trimEnd('/') !in setOf(p.path+"/drives",p.path+"/software-update-history")){
                        v.post{if(alive)fail(t("Bitte erneut beim Fahrbericht anmelden.","Please sign in to the report again."))}
                        return true
                    }
                    return false
                }
                override fun onPageStarted(v:WebView,url:String?,icon:Bitmap?){
                    if(!alive)return
                    location="";epoch++
                    if(!Reports.allowed(url?.let{Uri.parse(it)})){v.stopLoading();fail(t("Seite gesperrt","Page blocked"))}
                }
                override fun onPageFinished(v:WebView,url:String?){
                    if(!alive || url!=v.url || !Reports.allowed(v.url?.let{Uri.parse(it)}))return
                    location=Uri.parse(url).path?.trimEnd('/').orEmpty();epoch++
                }
                override fun onReceivedError(v:WebView,r:WebResourceRequest,e:WebResourceError){
                    if(alive && r.isForMainFrame){
                        if(phase==1 && drives!=null)complete(null) else fail(t("Fahrbericht nicht erreichbar","Report unavailable"))
                    }
                }
                override fun onRenderProcessGone(v:WebView,d:RenderProcessGoneDetail):Boolean{
                    if(alive){Trace.event(EventCode.RENDER_PROCESS_LOST);close();g.toast(t("Bitte erneut versuchen.","Please try again."))}
                    return true
                }
            }
            web=this
            Trace.event(EventCode.REPORT_SIGNIN)
            loadUrl(p.drives)
        }},modifier=M.fillMaxSize(),onRelease={v->alive=false;v.stopLoading();v.destroy()})
    }
    LaunchedEffect(epoch,phase){
        val view=web?:return@LaunchedEffect
        val route=location
        val key=epoch
        if(!alive||route.isBlank())return@LaunchedEffect
        val kind=if(phase==0)"drives" else "software-update-history"
        val expected=p.path+"/"+kind
        if(route!=expected){
            if(phase==1){complete(null);return@LaunchedEffect}
            if(quiet){fail(t("Bitte erneut anmelden","Sign in again"));return@LaunchedEffect}
            if((route==p.path||route=="/vehicles"||route=="/account")&&!landing){
                landing=true;delay(750);if(alive && epoch==key)view.loadUrl(p.drives)
            }else{
                message=t("Auf der Website anmelden und den Fahrbericht öffnen.","Sign in on the website and open the drives page.")
                while(alive && epoch==key){
                    delay(1350)
                    val current=view.url?.let{Uri.parse(it)}
                    if(Reports.allowed(current) && current?.path?.trimEnd('/') in listOf(expected,p.path,"/vehicles")){
                        view.loadUrl(p.drives);break
                    }
                }
            }
            return@LaunchedEffect
        }
        delay(440)
        if(!alive||key!=epoch)return@LaunchedEffect
        val script="(\n"+parser+"\n)("+JSONObject.quote(kind)+","+JSONObject.quote(LocalDate.now().toString())+","+JSONObject.quote(p.name)+","+p.slot+")"
        view.evaluateJavascript(script){s->
            if(!alive||key!=epoch||location!=expected)return@evaluateJavascript
            val obj=if(s!=null && s.length<=80000)json(s) else JSONObject()
            if(phase==1){complete(obj.takeUnless{it.has("error")||!it.has("releases")})}
            else if(obj.has("daily")){
                drives=obj;phase=1;message="";location=""
                view.loadUrl(p.history)
            } else {
                val reason=when(obj.str("error")){
                    "login"->t("Bitte beim Fahrbericht anmelden.","Please sign in to the report.")
                    "car"->t("Fahrzeugname oder Fahrzeugnummer prüfen.","Check vehicle name or number.")
                    else->t("Bericht nicht erkannt. Nach der Anmeldung erneut prüfen.","Report not recognized. Check again after signing in.")
                }
                fail(reason)
            }
        }
    }
    LaunchedEffect(quiet,phase){
        delay(if(quiet||phase==1)30000L else 600000L)
        if(alive){if(phase==1&&drives!=null)complete(null)else{g.reportError=t("Zeitüberschreitung","Timed out");close()}}
    }
    DisposableEffect(Unit){onDispose{alive=false}}
    if(quiet)Box(M.size(1.dp).alpha(0f)){pane()}else Dialog(onDismissRequest={close()},properties=DialogProperties(
        usePlatformDefaultWidth=false,securePolicy=SecureFlagPolicy.SecureOn,dismissOnClickOutside=false)){
        Column(M.fillMaxSize().background(Night).safeDrawingPadding()){
            Row(M.fillMaxWidth().padding(10.dp),verticalAlignment=Alignment.CenterVertically){
                Orb(g,I.Close,t("Schließen","Close")){close()};W()
                Column(M.weight(1f)){Ink("Not a Tesla App",17,weight=FontWeight.Bold);Ink("www.notateslaapp.com",13,Dim)}
                Orb(g,I.Refresh,t("Erneut prüfen","Check again")){phase=0;message="";web?.loadUrl(p.drives)}
            }
            if(message.isNotEmpty())Hint(message,M.padding(horizontal=16.dp,vertical=10.dp),Fire)
            Box(M.weight(1f)){pane()}
            TextButton(onClick={phase=0;web?.loadUrl(p.drives)},modifier=M.fillMaxWidth()){Text(t("Anmeldung prüfen","Check sign-in"))}
        }
    }
}
