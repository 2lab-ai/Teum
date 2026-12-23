@file:Suppress("DEPRECATION")
package ai.twolab.teum

import android.app.*
import android.content.*
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.TileService
import java.lang.ref.WeakReference
import kotlin.concurrent.thread

class RecordTile : TileService() {
    override fun onClick() {
        val target = voiceIntent()
        if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(
            PendingIntent.getActivity(this, 6100, target, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        ) else startActivityAndCollapse(target)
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

/** The foreground service, never the dialog, owns the recording. */
class VoiceService : Service() {
    companion object {
        private const val CHANNEL = "recording"
        private const val ID = 6101
        private const val SAVE = "ai.twolab.teum.SAVE."
        private var active: VoiceService? = null
        private var foreground = WeakReference<MainActivity>(null)
        private var editor: ((Attachment) -> Unit)? = null
        private var launching = false
        private var recovering = false
        private val pending = mutableSetOf<String>()

        fun transcribing(audio: Attachment) = audio.id in pending

        fun retry(a: MainActivity, note: Note, audio: Attachment) {
            if (!OfflineSpeech.available(a)) return a.media.settings()
            if (!pending.add(audio.id)) return
            a.render(true)
            val store = a.store
            OfflineSpeech.transcribe(a, audio) { result ->
                pending.remove(audio.id)
                val current = store.notes().firstOrNull { it.id == note.id }
                if (current != null && current.transcriptionStatus == note.transcriptionStatus) {
                    current.copy(transcriptionStatus = "pending").withRecognition(audio, result)?.let {
                        store.save(it, expected = current)
                    }
                }
                foreground.get()?.takeIf { it.editorBack == null }?.render(true)
            }
        }

        fun resume(a: MainActivity) {
            foreground = WeakReference(a)
            active?.show(a)
        }

        /** Puts the takes that a crash or an empty battery cut off into notes, at the time they were made. */
        fun recover(a: MainActivity) {
            // An open editor or an unsent draft may own a take whose note is not saved yet.
            if (active != null || launching || recovering || a.editorBack != null || a.photos.any { it.kind == "audio" }) return
            val app = a.applicationContext
            val journals = CaptureJournal.pending(app)
            if (journals.isEmpty()) return
            recovering = true
            thread(name = "teum-recovery") {
                val store = Store(app)
                val takes = runCatching { CaptureJournal.rebuild(app, journals) }.getOrDefault(journals.map { CaptureJournal.Companion.Rebuilt(null) })
                val results = takes.map { rebuilt ->
                    val take = rebuilt.take ?: return@map false
                    val known = store.notes().any { note -> note.attachments.any { it.fileName == take.audio.fileName } }
                    val kept = known || store.save(Note(date = take.audio.createdAt, transcriptionStatus = "failed",
                        attachments = listOf(take.audio.copy(duration = take.duration))))
                    if (kept) CaptureJournal.file(app, take.audio.id).delete()
                    if (known) null else kept
                }.filterNotNull()
                Handler(Looper.getMainLooper()).post {
                    recovering = false
                    val shown = foreground.get() ?: return@post
                    if (results.isEmpty() || shown.isDestroyed) return@post
                    if (true in results && shown.editorBack == null) shown.render(true)
                    val dialog = shown.alert().setPositiveButton(android.R.string.ok, null)
                    if (false in results) dialog.setTitle(shown.local("되살리지 못한 녹음이 있어요", "A recording could not be recovered yet"))
                        .setMessage(shown.local("녹음은 지우지 않았어요. 저장 공간을 확인하고 Teum을 다시 켜 주세요.",
                            "Nothing was deleted. Check the free storage and open Teum again."))
                    else dialog.setTitle(shown.local("녹음을 되살렸어요", "Recording recovered"))
                        .setMessage(shown.local("앱이 꺼지기 전까지 녹음한 소리를 노트에 저장했어요. 노트에서 전사할 수 있어요.",
                            "The sound recorded before the app was cut off is saved in a note. You can transcribe it there."))
                    dialog.show()
                }
            }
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

    private var session: Take? = null
    private var sheet: CaptureDialog? = null
    private var jobs = 0
    private var destroyed = false

    private inner class Take(val audio: Attachment) {
        var ready = false
        var save = true
        var quiet: CaptureIssue? = null
        var elapsed = 0L
        init { CaptureJournal.begin(audio.id) }
        val speech = CaptureSpeech(applicationContext) { if (session === this) preview() }
        val worker: CaptureAudio = CaptureAudio(Media.file(this@VoiceService, audio),
            CaptureJournal.file(this@VoiceService, audio.id), speech::offer,
            { level, millis, low ->
                if (session === this && !workerPaused()) {
                    elapsed = millis
                    if (!ready) {
                        ready = true
                        speech.start()
                        refreshControls()
                    }
                    if (low != quiet) { quiet = low; preview() }
                    sheet?.sample(level, millis)
                }
            },
            { seconds, issue, interrupted -> complete(this, seconds, issue, interrupted) })

        private fun workerPaused() = worker.paused || worker.closing

        fun preview() { sheet?.preview(speech.text, quiet, speech.issue) }

        fun refreshControls() {
            sheet?.phase(ready, worker.paused, worker.closing)
            if (!destroyed) updateNotification()
        }

        fun toggle() {
            if (!ready || session !== this || worker.closing) return
            worker.paused = !worker.paused
            if (worker.paused) speech.stop() else speech.start()
            refreshControls()
            preview()
        }

        fun finish(keep: Boolean) {
            if (session !== this || worker.closing) return
            save = keep
            worker.closing = true
            speech.stop()
            refreshControls()
        }
    }

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action?.startsWith(SAVE) == true) {
            // A queued tap from an old notification must never end a subsequent take.
            val current = session
            if (current != null && intent.action == SAVE + current.audio.id) current.finish(true)
            else idle()
            return START_NOT_STICKY
        }
        launching = false
        if (active != null || destroyed) return START_NOT_STICKY
        val id = uuid()
        val audio = Attachment(id, "audio", "recording_$id.m4a", mime = "audio/mp4")
        try {
            val manager = getSystemService(NotificationManager::class.java)!!
            manager.createNotificationChannel(NotificationChannel(CHANNEL,
                local("음성 녹음", "Voice recording"), NotificationManager.IMPORTANCE_LOW))
            val take = Take(audio)
            session = take
            active = this
            startForeground(ID, notification())
            take.speech.prepare()
            take.worker.start()
        } catch (_: Exception) {
            session?.speech?.stop()
            editor = null
            session = null
            active = null
            ioToast(local("마이크를 시작할 수 없어요.", "Microphone unavailable."))
            idle()
        }
        foreground.get()?.let { show(it) }
        return START_NOT_STICKY
    }

    private fun updateNotification() {
        runCatching { getSystemService(NotificationManager::class.java)?.notify(ID, notification()) }
    }

    private fun notification(): Notification {
        val current = session
        val title = when {
            current == null -> local("저장 완료 · 기기에서 전사 중", "Saved · Transcribing on device")
            current.worker.closing -> local("녹음을 마치는 중", "Finishing recording")
            !current.ready -> local("마이크 준비 중", "Preparing microphone")
            current.worker.paused -> local("Teum 녹음 일시정지", "Teum recording paused")
            else -> local("Teum 녹음 중", "Teum recording")
        }
        val tap = PendingIntent.getActivity(this, ID, Intent(this, MainActivity::class.java)
            .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP), PendingIntent.FLAG_IMMUTABLE)
        val builder = Notification.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_mic)
            .setContentIntent(tap).setOngoing(true).setOnlyAlertOnce(true).setContentTitle(title)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        if (current != null && !current.worker.closing) {
            builder.setWhen(System.currentTimeMillis() - current.elapsed)
                .setUsesChronometer(current.ready && !current.worker.paused)
            val save = PendingIntent.getService(this, ID,
                Intent(this, VoiceService::class.java).setAction(SAVE + current.audio.id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
            builder.addAction(Notification.Action.Builder(Icon.createWithResource(this, R.drawable.ic_mic),
                local("중지하고 저장", "Stop and save"), save).build())
        }
        return builder.build()
    }

    private fun show(a: MainActivity) {
        val take = session ?: return
        if (sheet != null || a.isFinishing || a.isDestroyed) return
        sheet = CaptureDialog(a, take::toggle, take::finish).apply {
            phase(take.ready, take.worker.paused, take.worker.closing)
            sample(0f, take.elapsed)
        }
        take.preview()
    }

    private fun dismiss() {
        sheet?.dismiss()
        sheet = null
    }

    private fun complete(take: Take, seconds: Double, input: CaptureIssue?, interrupted: Boolean) {
        if (take !== session) return
        take.speech.stop()
        session = null
        dismiss()
        val audio = take.audio.copy(duration = seconds, transcription = take.speech.text.takeIf { it.isNotBlank() })
        val attach = if (active === this) editor else null
        if (active === this) {
            active = null
            editor = null
        }
        if (!take.save || seconds <= 0) {
            if (!take.save || Media.file(this, audio).length() == 0L) Media.delete(this, audio)
            if (take.save) ioToast(local("녹음을 저장할 수 없어요. 마이크와 저장 공간을 확인하세요.",
                "Check microphone access and free storage. The recording could not be saved."))
        } else {
            if (interrupted) ioToast(local("입력이 중단되어 여기까지 녹음했어요.", "Input interrupted. Recording stopped."))
            val issue = input ?: if (destroyed) CaptureIssue.INTERRUPTED else take.speech.issue
            markCapture(audio, issue)
            val activity = foreground.get()
            if (attach != null && activity != null && !activity.isDestroyed && activity.editorBack != null) {
                attach(audio)
                // The editor's note is saved later. Then the next look for cut-off takes removes the journal.
                CaptureJournal.leave(audio.id)
            } else if (saveNote(audio, issue)) CaptureJournal.remove(this, audio.id)
            else CaptureJournal.leave(audio.id)
        }
        idle()
    }

    private fun saveNote(audio: Attachment, issue: CaptureIssue?): Boolean {
        val store = Store(this)
        val canTranscribe = !destroyed && issue != CaptureIssue.SILENT && OfflineSpeech.available(this)
        val note = Note(date = audio.createdAt, attachments = listOf(audio),
            transcriptionStatus = if (canTranscribe) "pending" else "failed")
        if (!store.save(note)) {
            foreground.get()?.let { it.photos += audio; it.render() }
            return false
        }
        if (canTranscribe) {
            jobs++
            pending.add(audio.id)
            OfflineSpeech.transcribe(this, audio) { result ->
                pending.remove(audio.id)
                val current = store.notes().firstOrNull { it.id == note.id }
                current?.withRecognition(audio, result)?.let { updated ->
                    if (store.save(updated, expected = current) && updated.transcriptionStatus == "failed") {
                        ioToast(local("녹음은 저장했어요. 노트에서 다시 전사할 수 있어요.",
                            "Audio saved. Retry transcription from the note."))
                    }
                }
                foreground.get()?.takeIf { it.editorBack == null }?.render(true)
                jobs--
                idle()
            }
        } else if (!destroyed) {
            ioToast(issueText(issue ?: CaptureIssue.UNAVAILABLE) + local(" · 녹음 저장됨", " · Audio saved"))
        }
        foreground.get()?.takeIf { it.editorBack == null }?.render(true)
        return true
    }

    private fun idle() {
        if (session != null || destroyed) return
        if (jobs > 0) updateNotification()
        else { stopForeground(STOP_FOREGROUND_REMOVE); stopSelf() }
    }

    override fun onDestroy() {
        destroyed = true
        dismiss()
        session?.finish(true)
        if (active === this) {
            active = null
            editor = null
        }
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
