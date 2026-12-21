package io.github.oopsitslucy.voltlane

import android.os.SystemClock
import androidx.compose.runtime.mutableStateMapOf
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.Job as Worker

/** Transient targets for the climate screen only. Reading, widgets and
 * the command gate always see the last actual vehicle report. */
class CabinInput(private val garage: Garage) {
    private class Draft(val job: Job, val at: Long = SystemClock.elapsedRealtime())

    private val drafts = mutableStateMapOf<String, Draft>()
    private val order = ArrayDeque<String>()
    private var worker: Worker? = null
    private var issued: Job? = null
    private var accepted = false
    val pending get() = drafts.isNotEmpty()
    val editable get() = (!garage.busy || pending) && garage.review == null &&
        garage.confirm == null && garage.verification == null

    val preview: Reading get() = drafts.values.fold(garage.car) { c, d ->
        val j = d.job
        when (j.op) {
            "temp" -> c.copy(left=j.a, right=j.a)
            "dualTemp" -> c.copy(left=j.a, right=j.b)
            "wheel" -> c.copy(wheel=j.a == 1.0)
            else -> c.copy(heat=c.heat.replacing(seatOps.indexOf(j.op), j.a.toInt()))
        }
    }

    private fun matches(c: Reading, j: Job) = when (j.op) {
        "temp" -> c.left == j.a && (c.right == null || c.right == j.a)
        "dualTemp" -> c.left == j.a && c.right == j.b
        "wheel" -> c.wheel == (j.a == 1.0)
        else -> c.heat.getOrNull(seatOps.indexOf(j.op)) == j.a.toInt()
    }

    fun acknowledge(j: Job) {
        if (issued === j) accepted = true
    }

    private fun clear() {
        order.clear()
        drafts.clear()
        issued = null
        accepted = false
        worker = null
    }

    fun cancel() {
        worker?.cancel()
        clear()
    }

    fun edit(op: String, a: Number, b: Number = 0) {
        val g = garage
        if (!editable || g.page != Page.CLIMATE || !g.foreground || g.welcome) return
        val j = Job(op, a.toDouble(), b.toDouble())
        fun degree(v: Double) = v in 15.0..28.0 && (v*2)%1 == 0.0
        val key = when {
            op == "temp" && degree(j.a) -> "temp"
            op == "dualTemp" && degree(j.a) && degree(j.b) -> "temp"
            op == "wheel" && j.a in listOf(0.0, 1.0) -> op
            op in seatOps && j.a in 0.0..3.0 && j.a%1 == 0.0 -> op
            else -> return
        }
        if (key !in drafts) order.addLast(key)
        drafts[key] = Draft(j)
        if (worker != null) return
        val slot = g.styleSlot
        val route = g.route
        val task = g.scope.launch(start=CoroutineStart.LAZY) {
            fun valid() = g.foreground && g.page == Page.CLIMATE && !g.welcome &&
                g.styleSlot == slot && route == g.route && g.review == null &&
                g.confirm == null && g.verification == null
            try {
                while (valid() && order.isNotEmpty()) {
                    val target = order.first()
                    val draft = drafts[target] ?: return@launch
                    val age = SystemClock.elapsedRealtime() - draft.at
                    if (age > 15_000) {
                        g.toast(t("Status oder Verbindung geändert. Bitte nochmals prüfen.","Status or connection changed. Please check again."))
                        return@launch
                    }
                    if (age < 420) { delay(420 - age); continue }
                    if (g.busy) { delay(50); continue }
                    if (!matches(g.car, draft.job)) {
                        val before = g.car.climateAt
                        issued = draft.job
                        accepted = false
                        g.act(draft.job)
                        while (valid() && g.busy) delay(45)
                        if (!valid() || !accepted) return@launch
                        // A radio ACK can precede the corresponding measurement.
                        // Never re-send or advance to a second target on uncertainty.
                        val until = SystemClock.elapsedRealtime() + 4_000
                        while (valid() && (!matches(g.car, draft.job) ||
                                    !g.demo && g.car.climateAt <= before)) {
                            if (SystemClock.elapsedRealtime() >= until) {
                                g.toast(t("Befehl bestätigt. Prüfe Fahrzeugstand …","Command acknowledged. Checking vehicle status …"))
                                return@launch
                            }
                            delay(80)
                        }
                        if (!valid()) return@launch
                        issued = null
                    }
                    order.removeFirst()
                    if (drafts[target]?.job == draft.job) drafts.remove(target)
                    else order.addLast(target)
                }
            } finally {
                if (worker === coroutineContext[Worker]) clear()
            }
        }
        worker = task
        task.start()
    }
}
