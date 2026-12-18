package ai.twolab.teum

import android.app.Activity
import android.content.Context
import android.content.SharedPreferences
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Handler
import android.os.Looper
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

// The OS owns background timing. While visible, check on resume, network recovery and every ten seconds, backing off after errors.
internal class TransferWatch(private val a: Activity, private val refresh: () -> Unit) {
    private val context = a.applicationContext
    private val prefs = context.getSharedPreferences("teum-sync", Context.MODE_PRIVATE)
    private val handler = Handler(Looper.getMainLooper())
    private val network = context.getSystemService(ConnectivityManager::class.java)
    private var active = false
    private var listening = false
    private var seen = prefs.getString("revision", null)

    private fun enabled() = active && prefs.contains("repo") && prefs.getBoolean("auto", true)
    private val callback = object : ConnectivityManager.NetworkCallback() {
        private var ready: Network? = null
        override fun onLost(net: Network) { if (ready == net) ready = null }
        override fun onCapabilitiesChanged(net: Network, caps: NetworkCapabilities) {
            if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                if (ready == net) ready = null
            } else if (ready != net) {
                ready = net
                handler.post { if (enabled()) enqueue(500) }
            }
        }
    }
    private val listener = SharedPreferences.OnSharedPreferenceChangeListener { _, key ->
        if (active) when (key) {
            "repo", "auto", null -> configure()
            "revision" -> redraw()
            "pending" -> if (enabled() && prefs.contains("pending")) enqueue(1300)
        }
        if (active && a is MainActivity && a.tab == 3 && a.editorBack == null &&
            key in listOf("repo", "auto", "pending", "error")) refresh()
    }

    private fun redraw() {
        val current = prefs.getString("revision", null)
        if (!active || seen == current || a.isDestroyed || a.isFinishing) return
        if (a is MainActivity && (a.editorBack != null || a.quick?.hasFocus() == true)) return
        seen = current
        refresh()
        val conflicts = prefs.getInt("conflicts", 0)
        if (conflicts > 0) a.ioToast(a.ioText("동시에 수정한 노트 ${conflicts}건의 사본을 저장했습니다.",
            "Saved $conflicts copies of notes edited on both devices."))
    }

    private val tick = Runnable {
        if (enabled()) {
            redraw()
            val caps = network?.getNetworkCapabilities(network.activeNetwork)
            if (caps?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true &&
                busy.compareAndSet(false, true)) {
                val app = context
                thread(name = "teum-foreground-sync") {
                    try { runCatching { GitBackup.upload(app, automatic = true) } }
                    finally { busy.set(false) }
                }
            }
            enqueue(if (prefs.contains("error")) 60000 else 10000)
        }
    }

    private fun enqueue(delay: Long) {
        handler.removeCallbacks(tick)
        handler.postDelayed(tick, delay)
    }

    private fun configure() {
        if (!enabled()) {
            handler.removeCallbacks(tick)
            if (listening) runCatching { network?.unregisterNetworkCallback(callback) }
            listening = false
            return
        }
        runCatching { Transfer.schedule(context) }
        if (!listening && network != null) listening = runCatching { network.registerDefaultNetworkCallback(callback) }.isSuccess
        enqueue(250)
    }

    fun start() {
        active = true
        prefs.registerOnSharedPreferenceChangeListener(listener)
        redraw()
        configure()
    }

    fun stop() {
        active = false
        prefs.unregisterOnSharedPreferenceChangeListener(listener)
        configure()
    }

    private companion object { val busy = AtomicBoolean(false) }
}
