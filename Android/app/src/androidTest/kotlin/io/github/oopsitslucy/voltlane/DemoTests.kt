package io.github.oopsitslucy.voltlane

import org.junit.*
import org.junit.Assert.*
import org.json.*

import android.view.View
import android.view.ViewGroup
import android.os.SystemClock
import android.graphics.BitmapFactory
import androidx.lifecycle.ViewModelProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.core.app.ActivityScenario
import org.junit.runner.RunWith
import java.util.concurrent.TimeUnit
import java.util.concurrent.ArrayBlockingQueue

/** This suite requires a fresh, disposable emulator with no accounts or vehicles. */
@RunWith(AndroidJUnit4::class)
class DemoTests {
    private lateinit var screen:ActivityScenario<MainActivity>
    private val app get()=InstrumentationRegistry.getInstrumentation().targetContext.app
    private fun ui(action:(Garage)->Unit) {
        screen.onActivity{activity->action(ViewModelProvider(activity)[Garage::class.java])}
    }
    private fun find(view:View):StageBrowser? {
        if(view is StageBrowser)return view
        if(view is ViewGroup)for(i in 0 until view.childCount)find(view.getChildAt(i))?.let{return it}
        return null
    }
    private fun js(code:String):String? {
        val result=ArrayBlockingQueue<String>(1)
        screen.onActivity{activity->
            val stage=find(activity.window.decorView)
            if(stage==null)result.offer("null")
            else stage.evaluateJavascript(code){result.offer(it?:"null")}
        }
        return result.poll(5,TimeUnit.SECONDS)
    }
    private fun await(what:String,ms:Long=15000,condition:()->Boolean) {
        val end=SystemClock.elapsedRealtime()+ms
        while(SystemClock.elapsedRealtime()<end){
            if(condition())return
            Thread.sleep(100)
        }
        fail(what)
    }
    @Before fun start(){
        val mode=app.settings.getString("mode","")
        check(mode in listOf("","DEMO","PREVIEW") && !app.vault.has("localVin") && !app.vault.has("selected"))
        Trace.enable(app,true)
        Trace.clear()
        screen=ActivityScenario.launch(MainActivity::class.java)
        ui{g->g.select(Route.DEMO);g.style(Look())}
        await("3D first paint",30000){Trace.report(app,false).contains("RENDER_SHOWN")}
    }
    @Test fun demoChargeStartsOnTheForegroundClock(){
        val wall=java.time.ZonedDateTime.now()
        val due=wall.plusMinutes(if(wall.second>45)2 else 1).withSecond(0).withNano(0)
        val minute=due.hour*60+due.minute
        val p=Plan(charge=true,mask=127,start=minute,end=(minute+2)%1440,local=false)
        var replay=0
        ui{g->
            g.go(Page.PLANS)
            g.openPlan(p)
            g.savePlan(p)
            assertFalse("plugged and waiting",g.car.charging!=false)
            assertEquals(due.toInstant().toEpochMilli(),g.car.demoClock?.nextStart)
            replay=g.replay
            g.go(Page.ENERGY)
        }
        await("wall clock did not start demo charging",90000){
            var ready=false
            ui{g->
                if(g.car.charging==true){
                    assertTrue(timeMs()>=due.toInstant().toEpochMilli())
                    assertEquals(replay+1,g.replay)
                    assertTrue(g.car.power!!>0)
                    assertTrue(g.car.eta!!>timeMs())
                    ready=true
                }
            }
            ready
        }
        ui{g->g.quick("charge");assertEquals(false,g.car.charging)}
    }
    @After fun finish(){
        if(::screen.isInitialized){
            ui{it.style(Look());it.go(Page.CAR)}
            screen.close()
        }
    }
    @Test fun portraitIsReadyBeforePinAndFollowsTheChosenCar(){
        val file=Signals.path(app)
        await("initial portrait",25000){file.isFile && file.length()>3000}
        val original=file.readBytes()
        ui{g->g.style(g.look.copy(paint="BF172A"))}
        await("new paint",25000){file.isFile && file.length()>3000 && !file.readBytes().contentEquals(original)}
        val painted=file.readBytes()
        val image=BitmapFactory.decodeByteArray(painted,0,painted.size)
        assertEquals(448,image.width)
        assertEquals(240,image.height)
        image.recycle()
        val expiredEpoch=Signals.portraitEpoch
        ui{g->g.select(Route.LOCAL)}
        assertFalse(file.exists())
        assertFalse(Signals.savePortrait(app,original,"changed-vehicle",expiredEpoch))
        ui{g->g.select(Route.DEMO)}
    }
    @Test fun launcherOpensDraftsOnlyAndNeverIssuesACommand(){
        val prefix="io.github.oopsitslucy.voltlane.shortcut."
        await("Android launcher entries",12000){
            val manager=app.getSystemService(android.content.pm.ShortcutManager::class.java)!!
            manager.dynamicShortcuts.size==minOf(manager.maxShortcutCountPerActivity,4)
        }
        ui{g->
            val before=g.car
            val templates=g.templates
            LauncherActions.open(g,prefix+"climate")
            assertEquals(Page.CLIMATE,g.page)
            LauncherActions.open(g,prefix+"journeys")
            assertEquals(Page.TRAVEL,g.page)
            LauncherActions.open(g,prefix+"departure")
            assertEquals(Page.PLANS,g.page)
            assertEquals(Panel.EDIT_PLAN,g.sheet)
            assertFalse(g.draft.charge)
            LauncherActions.open(g,prefix+"charging")
            assertFalse("open drafts are preserved",g.draft.charge)
            g.back()
            LauncherActions.open(g,prefix+"charging")
            assertTrue(g.draft.charge)
            assertEquals(1320,g.draft.start)
            g.back()
            LauncherActions.open(g,prefix+"unlock")
            assertEquals(Page.PLANS,g.page)
            assertEquals(templates,g.templates)
            assertEquals(before,g.car)
            assertNull(g.review)
            assertFalse(g.busy)
        }
    }
    @Test fun demoDoesNotUseVehicleOrFleet(){
        ui{g->
            assertTrue(g.demo)
            assertFalse(g.hub.fleet)
            assertFalse(g.hub.radio.active)
            g.act("heat");g.act(Job("temp",22.5))
            assertTrue(g.car.climate==true)
            assertEquals(22.5,g.car.left!!,0.0)
            g.act("unlock");g.act("trunk")
            assertEquals(true,g.car.trunk)
            g.act("stop")
            assertEquals(false,g.car.charging)
            g.savePlan(Plan(id=29,mask=2,local=false,end=450))
            assertTrue(g.car.plans.any{it.id==29L})
            g.go(Page.MORE);g.go(Page.DISPLAY);g.back();assertEquals(Page.MORE,g.page)
            g.back();assertEquals(Page.CAR,g.page)
            assertNull(g.review);assertNull(g.verification)
        }
        val trace=Trace.report(app,false)
        assertFalse(listOf("RADIO_SCAN","API_LIVE","API_CACHED","AUTH_START","ACTION_START").any{it in trace})
    }
    @Test fun everyPageOpensIncludingLocalizedDiagnostics(){
        for(page in Page.entries){
            ui{it.go(page)}
            Thread.sleep(240)
            ui{assertEquals(page,it.page)}
        }
        for(lang in listOf("de","en","es","fr","it","nl","pt")){
            ui{g->g.go(Page.DIAGNOSTICS);g.style(g.look.copy(language=lang))}
            Thread.sleep(250)
            ui{g->assertEquals(lang,g.language);assertTrue(g.diagText.contains("VoltLane"))}
        }
        ui{g->g.sheet=Panel.DIAG_PREVIEW}
        Thread.sleep(280)
        ui{g->g.back();assertEquals(Panel.NONE,g.sheet)}
    }
    @Test fun climateUsesTheCurrentBodyAndExitsWithoutCommands(){
        assertEquals("true",js("""(function(){
            const old=window.snowUpdate;
            window.snowUpdate=d=>{window.testData=d;old(d)};
            return true;
        })()"""))
        for(model in models){
            ui{g->
                g.style(g.look.choose(model,model.variants.last()).copy(paint="9B3541",seats="AF7B46",right=true,reduce=true))
                g.go(Page.CLIMATE)
                val normal=g.renderParams()
                val zoom=g.renderParams(true)
                assertFalse(normal.getBoolean("cabinZoom"))
                assertTrue(zoom.getBoolean("cabinZoom"))
                assertEquals(normal.getString("series"),zoom.getString("series"))
            }
            await("climate mesh "+model.id,30000){
                js("""(()=>{const d=window.testData;if(!d?.cabinMap||d.paused||d.series!=='${model.id}'||
                  d.paint!=='#9B3541'||d.seats!=='#AF7B46'||!d.rightHand)return false;
                  const c=document.querySelector('canvas');if(c.clientHeight<60)return false;
                  window.snowRedraw();return window.studioPortrait(d)!==null;})()""")=="true"
            }
        }
        ui{g->
            assertFalse(g.busy);assertNull(g.review);assertNull(g.verification)
            assertFalse(g.hub.fleet);assertFalse(g.hub.radio.active)
            g.go(Page.CAR)
        }
        await("return to studio"){js("window.testData?.cabinMap===false && !window.testData?.cabinZoom")=="true"}
        assertFalse(Trace.report(app,false).contains("RENDER_FAIL"))
    }

    @Test fun allBodiesAndWidgetPortrait(){
        assertEquals("true",js("""(function(){
            const old=window.snowUpdate;
            window.snowUpdate=d=>{window.testData=d;old(d)};
            return document.querySelectorAll('canvas').length>0;
        })()"""))
        val hashes=mutableSetOf<String>()
        for(model in models){
            ui{g->
                g.style(g.look.choose(model,model.variants.last()).copy(plate="TEST 42",reduce=true));g.view("side")
            }
            var b:ByteArray?=null
            await("portrait for "+model.id,30000){
                val data=js("window.testData?.series==='${model.id}' ? window.studioPortrait(window.testData) : null")
                if(data!=null && data.startsWith("\"") && data.length>2048){
                    b=(JSONTokener(data).nextValue() as String).b64decode()
                    true
                }else false
            }
            val bitmap=BitmapFactory.decodeByteArray(b!!,0,b!!.size)
            assertEquals(448,bitmap.width);assertEquals(240,bitmap.height)
            assertTrue(b!!.size>3000)
            hashes.add(b!!.sha256().b64())
            val colors=mutableSetOf<Int>()
            for(y in 6..229 step 5)for(x in 8..440 step 5)colors.add(bitmap.getPixel(x,y))
            assertTrue("rendered contents for "+model.id,colors.size>90)
            bitmap.recycle()
        }
        assertTrue("distinct geometry",hashes.size>=9)
        assertFalse(Trace.report(app,false).contains("RENDER_FAIL"))
    }
}
