@file:Suppress("DEPRECATION")
package ai.twolab.teum

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.graphics.Canvas
import android.graphics.Paint
import android.media.MediaRecorder
import android.os.*
import android.service.quicksettings.TileService
import android.view.Gravity
import android.view.View
import android.widget.Chronometer
import android.widget.LinearLayout
import android.widget.TextView
import java.lang.ref.WeakReference

class RecordTile : TileService() {
    override fun onClick() {
        val target = voiceIntent()
        if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(
            PendingIntent.getActivity(this, 6100, target, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        ) else startActivityAndCollapse(target)
    }
}

private class RecordingWaveform(context: android.content.Context) : View(context) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    private val levels = FloatArray(28)
    init { paint.color = 0xff101010.toInt(); paint.strokeCap = Paint.Cap.ROUND }
    fun push(value: Float) {
        System.arraycopy(levels, 1, levels, 0, levels.size - 1)
        levels[levels.lastIndex] = ((value + 2f) / 12f).coerceIn(0.08f, 1f)
        postInvalidate()
    }
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val step = width / levels.size.toFloat()
        paint.strokeWidth = (step * .34f).coerceAtLeast(2f)
        levels.forEachIndexed { i, value ->
            val x = step * (i + .5f)
            val half = (height * (.12f + value * .38f)).coerceAtLeast(2f)
            canvas.drawLine(x, height / 2f - half, x, height / 2f + half, paint)
        }
    }
}

internal fun MainActivity.addRecordTile() {
    if (Build.VERSION.SDK_INT >= 33) {
        getSystemService(StatusBarManager::class.java)?.requestAddTileService(
            ComponentName(this, RecordTile::class.java), t("Teum 녹음", "Record in Teum"),
            Icon.createWithResource(this, R.drawable.ic_mic), mainExecutor
        ) { status ->
            if (status == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED)
                toast(t("이미 추가된 버튼이에요.", "Already added."))
        }
    } else toast(t("빠른 설정의 편집에서 Teum 녹음을 추가하세요.", "Edit Quick Settings and add Record in Teum."))
}

/** Only this service owns the microphone. Leaving the Activity never discards a take. */
class VoiceService : Service() {
    companion object {
        private const val CHANNEL = "recording"
        private const val ID = 6101
        private var active: VoiceService? = null
        private var foreground = WeakReference<MainActivity>(null)
        private var editor: ((Attachment) -> Unit)? = null
        private var launching = false

        fun resume(a: MainActivity) {
            foreground = WeakReference(a)
            active?.show(a)
        }

        fun detach(a: MainActivity) {
            if (foreground.get() == a) {
                foreground.clear()
                editor = null
                active?.dismiss()
            }
        }

        fun begin(a: MainActivity, done: ((Attachment) -> Unit)?) {
            resume(a)
            if (active != null || launching) return
            editor = done
            launching = true
            runCatching { a.startForegroundService(Intent(a, VoiceService::class.java)) }.onFailure {
                launching = false
                editor = null
                a.ioToast(a.local("녹음을 시작할 수 없어요.", "Unable to start recording."))
            }
        }
    }

    private var recorder: MediaRecorder? = null
    private var take: Attachment? = null
    private var dialog: AlertDialog? = null
    private var transcript: TextView? = null
    private var waveform: RecordingWaveform? = null
    private var started = 0L
    private var transcribing = 0
    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        launching = false
        if (intent?.action == "save") {
            finish(true)
            return START_NOT_STICKY
        }
        if (active != null) return START_NOT_STICKY
        val id = uuid()
        val file = Attachment(id, "audio", "recording_$id.m4a", mime = "audio/mp4")
        try {
            val manager = getSystemService(NotificationManager::class.java)!!
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                local("음성 녹음", "Voice recording"), NotificationManager.IMPORTANCE_LOW))
            startForeground(ID, notification(true))
            val mic = if (Build.VERSION.SDK_INT >= 31) MediaRecorder(this) else MediaRecorder()
            recorder = mic
            mic.setAudioSource(MediaRecorder.AudioSource.MIC)
            mic.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            mic.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            mic.setAudioChannels(1)
            mic.setAudioSamplingRate(16000)
            mic.setAudioEncodingBitRate(48000)
            mic.setOutputFile(Media.file(this, file).path)
            mic.setOnErrorListener { source, _, _ -> if (source == recorder) finish(true) }
            mic.prepare()
            mic.start()
            started = SystemClock.elapsedRealtime()
            take = file
            active = this
            foreground.get()?.let { show(it) }
            if (OfflineSpeech.available(this)) {
                OfflineSpeech.listen(this, partial = { text ->
                    foreground.get()?.runOnUiThread { transcript?.text = text }
                }, rms = { level ->
                    foreground.get()?.runOnUiThread { waveform?.push(level) }
                }) { }
            }
        } catch (_: Exception) {
            recorder?.release()
            recorder = null
            editor = null
            take = null
            active = null
            Media.delete(this, file)
            ioToast(local("마이크를 시작할 수 없어요.", "Microphone unavailable."))
            idle()
        }
        return START_NOT_STICKY
    }

    private fun notification(recording: Boolean): Notification {
        val tap = PendingIntent.getActivity(this, ID, Intent(this, MainActivity::class.java)
            .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), PendingIntent.FLAG_IMMUTABLE)
        val builder = Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_mic)
            .setContentIntent(tap).setOngoing(true).setOnlyAlertOnce(true).setUsesChronometer(recording)
            .setContentTitle(if (recording) local("Teum 녹음 중", "Teum recording")
                else local("저장 완료 · 기기에서 전사 중", "Saved · Transcribing on device"))
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (recording) {
            val save = PendingIntent.getService(this, ID, Intent(this, VoiceService::class.java).setAction("save"),
                PendingIntent.FLAG_IMMUTABLE)
            builder.addAction(Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_mic),
                local("중지하고 저장", "Stop and save"), save).build())
        }
        return builder.build()
    }

    private fun show(a: MainActivity) {
        if (dialog?.isShowing == true || a.isFinishing || a.isDestroyed) return
        val timer = Chronometer(a).apply { gravity = Gravity.CENTER; textSize = 36f; base = started; start() }
        waveform = RecordingWaveform(a).apply { minimumHeight = a.dp(42) }
        transcript = TextView(a).apply {
            text = local("말하면 여기에 전사문이 나타나요", "Speak to see live transcription here")
            textSize = 15f
            setTextColor(a.ink)
            setPadding(a.dp(4), a.dp(8), a.dp(4), a.dp(8))
        }
        val content = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(a.dp(22), a.dp(4), a.dp(22), a.dp(4))
            addView(timer)
            addView(waveform, LinearLayout.LayoutParams(-1, a.dp(52)))
            addView(transcript)
        }
        val d = a.alert().setTitle(local("녹음 중", "Recording")).setView(content)
            .setPositiveButton(local("중지하고 저장", "Stop and save")) { _, _ -> finish(true) }
            .setNegativeButton(local("버리기", "Discard"), null)
            .setCancelable(false).show()
        dialog = d
        d.getButton(AlertDialog.BUTTON_NEGATIVE).setOnClickListener {
            a.confirm(local("녹음을 버릴까요?", "Discard this recording?"), local("버리기", "Discard")) { finish(false) }
        }
    }

    private fun dismiss() {
        dialog?.dismiss()
        dialog = null
    }

    private fun finish(save: Boolean) {
        val file = take ?: return idle()
        val mic = recorder ?: return
        val duration = (SystemClock.elapsedRealtime() - started) / 1000.0
        OfflineSpeech.cancelLive()
        val success = runCatching { mic.stop() }.isSuccess
        mic.release()
        recorder = null
        active = null
        take = null
        dismiss()
        transcript = null
        waveform = null
        val attach = editor
        editor = null
        val audio = file.copy(duration = duration)
        if (!save || !success) {
            if (!save || Media.file(this, audio).length() == 0L) Media.delete(this, audio)
            if (save) ioToast(local("녹음을 완료하지 못했어요.", "Unable to finalize recording."))
        } else if (attach != null && foreground.get()?.isDestroyed == false) {
            attach(audio)
        } else {
            val store = Store(this)
            val note = Note(date = audio.createdAt, attachments = listOf(audio), transcriptionStatus = "pending")
            if (store.save(note)) {
                foreground.get()?.render()
                transcribing++
                OfflineSpeech.transcribe(this, audio) { text ->
                    val current = store.notes().firstOrNull { it.id == note.id }
                    if (current != null && current.deletedAt == null && current.attachments.any { it.id == audio.id }) {
                        val files = current.attachments.map { if (it.id == audio.id) it.copy(transcription = text) else it }
                        store.save(current.copy(text = current.text.ifBlank { text.orEmpty() }, attachments = files,
                            transcriptionStatus = if (text == null) "failed" else "completed"), expected = current)
                    }
                    if (text == null) ioToast(local("녹음은 저장했어요. 기기에서 전사할 수 없어요.", "Audio saved. On-device transcription unavailable."))
                    foreground.get()?.takeIf { it.editorBack == null }?.render(true)
                    transcribing--
                    idle()
                }
            } else foreground.get()?.let { it.photos += audio; it.render() }
        }
        idle()
    }

    private fun idle() {
        if (recorder != null) return
        if (transcribing > 0) startForeground(ID, notification(false))
        else { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
    }

    override fun onDestroy() {
        dismiss()
        OfflineSpeech.cancelLive()
        recorder?.let { mic ->
            val ok = runCatching { mic.stop() }.isSuccess
            mic.release()
            if (ok) take?.let { Store(this).save(Note(date = it.createdAt, attachments = listOf(it))) }
        }
        active = null
        launching = false
        editor = null
        super.onDestroy()
    }
}

// Android persists shortcut extras in a PersistableBundle. PendingIntent
// cannot be stored there, so only the explicit pinned target carries this key.
internal fun MainActivity.pinRecorder() {
    val manager = getSystemService(android.content.pm.ShortcutManager::class.java)
    if (manager?.isRequestPinShortcutSupported != true) {
        toast(t("이 홈 화면은 바로가기를 지원하지 않아요.", "Launcher does not support pinned shortcuts."))
        return
    }
    val key = prefs.getString("voiceShortcutKey", null) ?: uuid().also {
        prefs.edit().putString("voiceShortcutKey", it).apply()
    }
    val target = Intent(this, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
        .setData(android.net.Uri.parse("teum://voicenote"))
        .putExtra("voiceShortcutKey", key)
        .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
    val shortcut = android.content.pm.ShortcutInfo.Builder(this, "teum.direct.record")
        .setShortLabel(t("바로 녹음", "Record now"))
        .setIcon(Icon.createWithResource(this, R.drawable.ic_teum))
        .setIntent(target).build()
    if (!runCatching { manager.requestPinShortcut(shortcut, null) }.getOrDefault(false)) {
        toast(t("바로가기를 추가하지 못했어요.", "Could not add shortcut."))
    }
}

internal fun MainActivity.isPinnedVoice(intent: Intent): Boolean {
    val key = prefs.getString("voiceShortcutKey", null) ?: return false
    return intent.dataString == "teum://voicenote" && intent.getStringExtra("voiceShortcutKey") == key
}
