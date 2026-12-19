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

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import androidx.fragment.app.FragmentActivity
import androidx.activity.compose.*
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.compose.ui.input.nestedscroll.*
import androidx.compose.ui.unit.Velocity
import androidx.core.content.ContextCompat

class MainActivity:FragmentActivity(){
    private val vm:Garage by viewModels()
    override fun onCreate(savedInstanceState:Bundle?){
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT),
            androidx.activity.SystemBarStyle.dark(android.graphics.Color.TRANSPARENT))
        if(savedInstanceState==null)handle(intent)
        setContent{
            val g=vm
            LaunchedEffect(g.language){LauncherActions.publish(applicationContext)}
            val scheme=darkColorScheme(primary=accent(g),onPrimary=Night,background=Night,surface=Color(0xFF131A21),
                onSurface=Chalk,onSurfaceVariant=Dim,outline=Color(0xFF46515D),error=Danger)
            key(Lex.choice){MaterialTheme(colorScheme=scheme){Shell(g)}}
            val protect=g.reportSite || g.page in setOf(Page.SETUP,Page.SYNC,Page.RADIO) || g.verification!=null
            DisposableEffect(protect){
                if(protect)window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                onDispose{if(protect)window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)}
            }
            LaunchedEffect(g.verification){
                val task=g.verification?:return@LaunchedEffect
                val authenticators=if(android.os.Build.VERSION.SDK_INT>=30)
                    BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
                    else BiometricManager.Authenticators.BIOMETRIC_STRONG
                if(BiometricManager.from(this@MainActivity).canAuthenticate(authenticators)!=BiometricManager.BIOMETRIC_SUCCESS){
                    g.verification=null;g.toast(t("Bitte richte zuerst die Gerätesperre ein.","Please set up device authentication first."));return@LaunchedEffect
                }
                val dialog=BiometricPrompt(this@MainActivity,ContextCompat.getMainExecutor(this@MainActivity),object:BiometricPrompt.AuthenticationCallback(){
                    override fun onAuthenticationSucceeded(result:BiometricPrompt.AuthenticationResult){
                        if(g.verification!==task)return
                        g.verification=null
                        if(g.foreground)task.action() else g.toast(t("Erneut bestätigen","Please confirm again"))
                    }
                    override fun onAuthenticationError(code:Int,msg:CharSequence){
                        if(g.verification===task){g.verification=null;Trace.event(EventCode.ACTION_CANCEL)}
                    }
                })
                val b=BiometricPrompt.PromptInfo.Builder().setTitle(task.title).setAllowedAuthenticators(authenticators)
                if(android.os.Build.VERSION.SDK_INT<30)b.setNegativeButtonText(t("Abbrechen","Cancel"))
                dialog.authenticate(b.build())
            }
            LaunchedEffect(g.pendingUri){
                val target=g.pendingUri?:return@LaunchedEffect
                g.pendingUri=null
                runCatching{ startActivity(Intent(Intent.ACTION_VIEW,target).addCategory(Intent.CATEGORY_BROWSABLE)) }.onFailure{
                    g.toast(t("Kein passender Browser gefunden.","No compatible browser found."))
                }
            }
        }
    }
    private fun handle(i:Intent?){
        val url=i?.data
        if(i?.action==Intent.ACTION_VIEW && url!=null && url.scheme=="io.github.oopsitslucy.voltlane" && url.host=="tesla" && url.path=="/voltlane"){
            i.data=null
            vm.hub.oauthResult(url)
        }else if(i?.action==Intent.ACTION_MAIN || i?.action=="lane.view"){
            i.getStringExtra("page")?.let {name->Page.entries.find{it.name==name && it in listOf(Page.CAR,Page.CLIMATE,Page.ENERGY,Page.SOFTWARE,Page.PLANS,Page.RADIO,Page.DIAGNOSTICS)}?.let {if(!vm.welcome)vm.go(it)}}
        }else if(url==null)LauncherActions.open(vm,i?.action)
    }
    override fun onNewIntent(intent:Intent){super.onNewIntent(intent);setIntent(intent);handle(intent)}
    override fun onStart(){super.onStart();vm.visible(true)}
    override fun onStop(){vm.visible(false);super.onStop()}
}

@Composable fun Shell(g:Garage) {
    BackHandler(g.page!=Page.CAR || g.cinema || g.sheet!=Panel.NONE || g.reportSite || g.confirm!=null || g.review!=null){g.back()}
    val a=accent(g)
    Box(M.fillMaxSize().background(Night).imePadding()){
        val sky=when(g.look.studio){"aurora"->Color(0xFF1E8278);"midnight"->Color(0xFF23314D);"graphite"->Color(0xFF353B47);"dusk"->Color(0xFF855363);else->Color(0xFF477582)}
        val backdrop=if(g.isStage || g.page==Page.CLIMATE)sky else Color(0xFF14232D)
        Canvas(M.fillMaxSize()){
            drawRect(Brush.radialGradient(listOf(backdrop.copy(.84f),backdrop.copy(.28f),Night),
                center=Offset(size.width*.48f,size.height*.294f),radius=max(size.width*.83f,size.height*.35f)))
            drawRect(Brush.verticalGradient(0f to Night.copy(.68f),.28f to Color.Transparent,.60f to Night,.99f to Night))
        }
        BoxWithConstraints(M.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal+WindowInsetsSides.Top+WindowInsetsSides.Bottom))){
            val wide=maxWidth>maxHeight && maxWidth>510.dp
            val panel=g.page
            val drawStage=g.isStage && !g.reportSite
            val topPadding=if(g.cinema)0.dp else if(panel==Page.CAR)if(wide)80.dp else 107.dp else 74.dp
            val fraction=when(panel){Page.DOORS->.34f;Page.PLATE,Page.WHEEL->.42f;Page.STUDIO->.46f;Page.CLIMATE->.465f;Page.ENERGY->.43f;else->.505f}
            val hero=if(!drawStage && panel!=Page.CLIMATE)0.dp else (maxHeight*fraction).coerceIn(192.dp,maxHeight.coerceAtLeast(192.dp))
            val leftWidth=if(wide && !g.cinema && !g.welcome && (drawStage || panel==Page.CLIMATE))maxWidth*.515f else maxWidth
            val split=wide && leftWidth<maxWidth
            val density=LocalDensity.current
            var lift by remember(panel,maxHeight,maxWidth,g.cinema){mutableFloatStateOf(0f)}
            val maxLift=with(density){(hero-topPadding).toPx().coerceAtLeast(0f)}
            val nested=remember(panel,maxLift,split){
                object:NestedScrollConnection{
                    private fun absorb(d:Float):Offset{
                        if(split || maxLift<=0)return Offset.Zero
                        val old=lift;lift=(old-d).coerceIn(0f,maxLift);return Offset(0f,old-lift)
                    }
                    override fun onPreScroll(available:Offset,source:NestedScrollSource):Offset=if(available.y<0)absorb(available.y)else Offset.Zero
                    override fun onPostScroll(consumed:Offset,available:Offset,source:NestedScrollSource):Offset=if(available.y>0)absorb(available.y)else Offset.Zero
                }
            }
            val heroEnd=if(split)maxHeight-83.dp else hero
            val start=if(g.cinema)0.dp else if(g.welcome)if(wide)0.dp else 92.dp else (topPadding-9.dp).coerceAtLeast(0.dp)
            val h=if(g.cinema)maxHeight else if(g.welcome)if(wide)maxHeight else maxHeight*.48f else (heroEnd-start).coerceAtLeast(80.dp)
            val stageWidth=if(wide && g.welcome)maxWidth*.5f else leftWidth
            val fade=1f-(lift/maxLift.coerceAtLeast(1f)).coerceIn(0f,1f)
            val stageMod=M.width(stageWidth).padding(top=start).height(h).graphicsLayer{alpha=if(drawStage || panel==Page.CLIMATE || g.welcome)fade else 0f}
            GarageStage(g,if(drawStage||g.welcome)stageMod else M.size(1.dp).alpha(0f))
            if(panel==Page.CLIMATE && !g.welcome)Cabin(g,stageMod)
            if(g.welcome)Welcome(g,wide) else {
                if(!g.cinema)Header(g,M.width(leftWidth).align(Alignment.TopStart),wide)
                if(drawStage && panel !in listOf(Page.DOORS,Page.WHEEL,Page.PLATE)){
                    Box(M.width(leftWidth).padding(top=if(g.cinema)maxHeight-75.dp else (heroEnd-53.dp).coerceAtLeast(0.dp)).graphicsLayer{alpha=fade},contentAlignment=Alignment.Center){
                        StudioBar(g)
                    }
                }
                if(g.cinema){
                    Orb(g,I.Close,t("Schließen","Close"),solid=true){g.back()}
                } else {
                    val inset=if(split)0.dp else if(hero>0.dp)(hero-with(density){lift.toDp()}).coerceAtLeast(topPadding) else topPadding
                    val panelMod=M.fillMaxSize().padding(start=if(split)leftWidth else 0.dp,top=inset)
                    key(panel){
                        if(hero>0.dp){
                            val shape=if(split)RectangleShape else RoundedCornerShape(topStart=32.dp,topEnd=32.dp)
                            Column(panelMod.clip(shape).background(Night.copy(.98f)).border(.7.dp,Color.White.copy(.105f),shape)
                                .nestedScroll(nested).verticalScroll(rememberScrollState()).padding(start=21.dp,end=21.dp,bottom=if(split)30.dp else 116.dp)){
                                if(!split){Box(M.align(Alignment.CenterHorizontally).padding(vertical=9.dp).width(39.dp).height(3.5.dp).background(Color.White.copy(.21f),Pill))}else H(12)
                                when(panel){
                                    Page.CAR->Dashboard(g)
                                    Page.DOORS->DoorPanel(g)
                                    Page.ENERGY->EnergyPanel(g)
                                    Page.CLIMATE->ClimatePanel(g)
                                    Page.STUDIO->StudioPanel(g)
                                    Page.WHEEL->WheelsPanel(g)
                                    Page.PLATE->PlatePanel(g)
                                    else->{}
                                }
                            }
                        }else Box(panelMod){ PageContent(g) }
                    }
                    NavBar(g,M.width(leftWidth).align(if(split)Alignment.BottomStart else Alignment.BottomCenter),wide)
                }
            }
            if(g.busy)LinearProgressIndicator(M.align(Alignment.TopCenter).height(2.dp).fillMaxWidth(.65f),color=a)
            if(g.notice.isNotEmpty()){
                Box(M.align(Alignment.BottomCenter).padding(horizontal=22.dp,vertical=if(g.welcome)12.dp else 92.dp).glass(g,shape=RR,solid=true)
                    .tap{g.notice=""}.padding(16.dp)){Ink(g.notice,14,Chalk,lines=6,center=true)}
            }
        }
        Dialogs(g)
    }
}
@Composable fun Welcome(g:Garage,wide:Boolean){
    Box(M.fillMaxSize()){
        if(!wide){
            Row(M.align(Alignment.TopCenter).padding(top=23.dp),verticalAlignment=Alignment.CenterVertically){
                Icon(androidx.compose.ui.res.painterResource(R.drawable.lane),null,M.size(34.dp),tint=accent(g))
                W(8);Ink("VoltLane",29,weight=FontWeight.Bold)
            }
        }
        Column(M.align(if(wide)Alignment.CenterEnd else Alignment.BottomCenter).fillMaxWidth(if(wide).50f else 1f)
            .fillMaxHeight(if(wide)1f else .49f).verticalScroll(rememberScrollState()).padding(horizontal=24.dp,vertical=17.dp),
            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center){
            Ink("2.0    /    ANDROID ALPHA",12,accent(g),FontWeight.Bold)
            H(12)
            Ink(t("Deine 3D-Garage","Your 3D garage"),29,Chalk,FontWeight.Bold,lines=2,center=true)
            H(8)
            Ink(t("Erkunde VoltLane mit Beispieldaten oder verbinde dein eigenes Auto.","Explore VoltLane with sample data or connect your own car."),15,Dim,FontWeight.Normal,lines=4,center=true)
            H(25)
            MainButton(g,t("Demo starten","Start demo"),I.PlayArrow){g.select(Route.DEMO)}
            H(10)
            Chip(g,t("Fahrzeug verbinden","Connect a vehicle"),I.Link,mod=M.fillMaxWidth()){g.select(Route.LOCAL);g.go(Page.CONNECTIONS)}
            H(9)
            Row(verticalAlignment=Alignment.CenterVertically){
                TextButton(onClick={g.sheet=Panel.LANGUAGE}){Ink(LANGUAGES[g.language]?:"English",13,Dim)}
                TextButton(onClick={g.select(Route.LOCAL);g.go(Page.DIAGNOSTICS)}){Ink(Page.DIAGNOSTICS.label(),13,Dim)}
            }
        }
    }
}
