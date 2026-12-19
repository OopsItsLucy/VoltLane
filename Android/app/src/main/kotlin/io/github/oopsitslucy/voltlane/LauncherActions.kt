package io.github.oopsitslucy.voltlane

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Public launcher routes only navigate. The system never receives a VIN, trip data or keys. */
object LauncherActions {
    private const val PREFIX="io.github.oopsitslucy.voltlane.shortcut."
    private data class Entry(val id:String,val title:String,val image:Int)

    suspend fun publish(context:Context) {
        val c=context.applicationContext
        val entries=listOf(
            Entry("climate",Page.CLIMATE.label(),R.drawable.shortcut_air),
            Entry("departure",t("Abfahrt","Departure"),R.drawable.shortcut_depart),
            Entry("charging",t("Ladezeit","Charge time"),R.drawable.shortcut_charge),
            Entry("journeys",Page.TRAVEL.label(),R.drawable.shortcut_trips)
        )
        withContext(Dispatchers.IO){
            // Launchers can limit shortcuts or temporarily refuse updates.
            runCatching {
                val manager=c.getSystemService(ShortcutManager::class.java)?:return@runCatching
                val desired=entries.take(manager.maxShortcutCountPerActivity)
                val existing=manager.dynamicShortcuts
                if(existing.size==desired.size && desired.all{e->
                    existing.any{it.id==e.id && it.shortLabel.toString()==e.title && it.intent?.action==PREFIX+e.id}
                })return@runCatching
                if(!manager.isRateLimitingActive){
                    manager.setDynamicShortcuts(desired.mapIndexed{rank,e->
                        val i=Intent(c,MainActivity::class.java).setAction(PREFIX+e.id)
                            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                        ShortcutInfo.Builder(c,e.id).setIntent(i).setRank(rank).setShortLabel(e.title)
                            .setIcon(Icon.createWithResource(c,e.image)).build()
                    })
                }
            }
        }
    }

    fun open(g:Garage,action:String?){
        if(g.welcome || g.busy || g.reportSite || g.sheet!=Panel.NONE || g.verification!=null ||
           g.confirm!=null || g.review!=null || g.hub.signIn!=null)return
        when(action){
            PREFIX+"climate"->g.go(Page.CLIMATE)
            PREFIX+"journeys"->g.go(Page.TRAVEL)
            PREFIX+"departure", PREFIX+"charging"->{
                val local=!g.demo && g.route!=Route.FLEET
                val draft=if(action==PREFIX+"charging")Plan(charge=true,start=1320,end=360,local=local) else Plan(local=local)
                g.go(Page.PLANS)
                g.openPlan(draft)
            }
        }
    }
}
