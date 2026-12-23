package ai.twolab.teum

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.Dialog
import android.content.res.ColorStateList
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.ExifInterface
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.text.InputType
import android.view.View
import android.webkit.MimeTypeMap
import android.widget.*
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.util.Locale
import kotlin.concurrent.thread

internal fun Context.ioText(ko: String, en: String): String {
    val lang = getSharedPreferences("teum", Context.MODE_PRIVATE).getString("language", "ko")
    return if ((lang ?: Locale.getDefault().language) == "ko") ko else en
}

internal fun Context.ioToast(message: String) = Toast.makeText(this, message, Toast.LENGTH_LONG).show()

internal fun <T> Activity.ioWork(message: String, task: () -> T, done: (T) -> Unit) {
    val progress = AlertDialog.Builder(this).setMessage(message).setView(ProgressBar(this))
        .setCancelable(false).show()
    thread(name = "teum-transfer") {
        val result = runCatching(task)
        runOnUiThread {
            if (!isDestroyed && !isFinishing) {
                progress.dismiss()
                result.onSuccess(done).onFailure {
                    ioToast(it.message?.take(140) ?: ioText("처리하지 못했습니다.", "Operation failed."))
                }
            }
        }
    }
}

internal fun InputStream.copyLimited(output: OutputStream, limit: Long): Long {
    var total = 0L
    val bytes = ByteArray(65536)
    while (true) {
        val n = read(bytes)
        if (n < 0) return total
        total += n
        require(total <= limit) { "File too large" }
        output.write(bytes, 0, n)
    }
}

internal fun secretField(a: Activity, title: String) = EditText(a).apply {
    inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
    isSingleLine = true
    isSaveEnabled = false
    importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
    hint = title
}

class Media(private val a: MainActivity) {
    companion object {
        private const val PHOTOS = 7701
        private const val AUDIO = 7702
        private const val SPEECH = 7703
        private const val RECORD = 7704
        internal fun leaf(name: String): String {
            require(name.isNotBlank() && name != "." && name != ".." && name.length <= 240 &&
                name.none { it == '/' || it == '\\' || it.isISOControl() }) { "Invalid attachment name" }
            return name
        }
        fun file(context: Context, attachment: Attachment): File {
            val dir = File(context.filesDir, "attachments").apply { mkdirs() }
            return File(dir, leaf(attachment.fileName)).also { require(it.canonicalFile.parentFile == dir.canonicalFile) }
        }
        fun delete(context: Context, attachment: Attachment) {
            // The user threw it away, so it must not come back after a crash either.
            if (attachment.kind == "audio") CaptureJournal.remove(context, attachment.id)
            runCatching {
                if (file(context, attachment).delete() && attachment.kind == "audio") context.markCapture(attachment, null)
            }
        }
    }

    private var onPhotos: ((List<Attachment>) -> Unit)? = null
    private var onAudio: ((Attachment) -> Unit)? = null
    private var onRecord: ((Attachment) -> Unit)? = null
    private var onSpeech: ((String) -> Unit)? = null
    private var cancelDictation: (() -> Unit)? = null

    private var playback: Dialog? = null
    private val audioLengths = android.util.LruCache<String, Long>(120)
    private fun t(ko: String, en: String) = a.ioText(ko, en)

    private fun open(intent: Intent, code: Int) {
        runCatching { a.startActivityForResult(intent, code) }.onFailure {
            a.ioToast(t("이 기능을 지원하는 앱을 찾지 못했습니다.", "No compatible app available."))
        }
    }

    fun photos(done: (List<Attachment>) -> Unit) {
        onPhotos = done
        open(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*").putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("image/*", "video/*"))
            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true), PHOTOS)
    }

    fun audio(done: (Attachment) -> Unit) {
        onAudio = done
        open(Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE)
            .setType("audio/*"), AUDIO)
    }

    fun paste(done: (List<Attachment>) -> Unit, silent: Boolean = false): Boolean {
        val clip = runCatching { a.getSystemService(ClipboardManager::class.java)?.primaryClip }.getOrNull()
        if (clip != null && receive(clip, done)) return true
        if (!silent) a.ioToast(t("복사한 이미지가 없습니다.", "No copied image."))
        return false
    }

    fun receive(clip: ClipData, done: (List<Attachment>) -> Unit, release: () -> Unit = {}): Boolean {
        val uris = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri?.takeIf { u -> u.scheme == "content" } }
        if (uris.isEmpty()) return false
        val metadata = clip.description
        val hint = (0 until metadata.mimeTypeCount).map { metadata.getMimeType(it) }
            .firstOrNull { it.startsWith("image/") && it != "image/*" }
        if (!metadata.hasMimeType("image/*") && !metadata.hasMimeType("text/uri-list") &&
            !metadata.hasMimeType("application/octet-stream")) return false
        importUris(uris, false, imageHint = hint.orEmpty(), release = release, done = done)
        return true
    }

    fun dictate(done: (String) -> Unit) {
        if (a.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            onSpeech = done
            a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), SPEECH)
            return
        }
        a.ioToast(t("지금 말하세요.", "Speak now."))
        cancelDictation?.invoke()
        cancelDictation = OfflineSpeech.listen(a) { text ->
            cancelDictation = null
            if (!a.isDestroyed && !a.isFinishing) {
                if (text.isNullOrBlank()) settings() else done(text)
            }
        }
    }

    fun result(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode !in PHOTOS..AUDIO || resultCode != Activity.RESULT_OK || data == null) return
        val uris = data.clipData?.let { clip ->
            (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
        } ?: listOfNotNull(data.data)
        if (uris.isEmpty()) return
        if (requestCode == PHOTOS) {
            onPhotos?.let { importUris(uris, false, done = it) }
            onPhotos = null
        } else {
            onAudio?.let { cb -> importUris(uris.take(1), true) { cb(it.first()) } }
            onAudio = null
        }
    }

    private fun importUris(uris: List<Uri>, audio: Boolean, imageHint: String? = null,
                           release: () -> Unit = {}, done: (List<Attachment>) -> Unit) {
        if (uris.size > 10) a.ioToast(t("처음 10개만 첨부합니다.", "Attaching the first 10 items."))
        a.ioWork(t("첨부 파일 준비 중", "Preparing attachments"), {
            val copied = mutableListOf<Attachment>()
            try {
                uris.distinct().take(10).forEach { uri ->
                    require(uri.scheme == "content")
                    val declared = a.contentResolver.getType(uri).orEmpty()
                        .substringBefore(';').trim().lowercase(Locale.ROOT)
                    val mime = if (declared in listOf("", "application/octet-stream", "image/*") &&
                        imageHint != null) imageHint.ifBlank { "image/*" } else declared
                    if (imageHint != null) require(mime.startsWith("image/")) {
                        t("복사한 이미지를 읽을 수 없어요.", "Unable to read the copied image.")
                    }
                    val kind = mime.substringBefore('/')
                    require(if (audio) kind == "audio" else kind in listOf("video", "image")) { "Unsupported media" }
                    val ext = MimeTypeMap.getSingleton().getExtensionFromMimeType(mime)
                        ?.takeIf { it.matches(Regex("[a-zA-Z0-9]{1,8}")) } ?: "bin"
                    val id = uuid()
                    val attachment = Attachment(id, kind, if (audio) "recording_$id.$ext" else "${id}_original.$ext", mime = mime)
                    copied.add(attachment)
                    val target = file(a, attachment)
                    a.contentResolver.openInputStream(uri)!!.use { input ->
                        target.outputStream().use { require(input.copyLimited(it, 100_000_000) > 0) }
                    }
                    if (kind == "image") {
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeFile(target.path, bounds)
                        require(bounds.outWidth > 0 && bounds.outHeight > 0) { "Invalid image" }
                        val detected = bounds.outMimeType?.takeIf { it.startsWith("image/") }
                        if (detected != null && detected != mime) {
                            val suffix = MimeTypeMap.getSingleton().getExtensionFromMimeType(detected)
                                ?.takeIf { it.matches(Regex("[a-zA-Z0-9]{1,8}")) } ?: "bin"
                            val verified = attachment.copy(fileName = "${id}_original.$suffix", mime = detected)
                            if (verified.fileName != attachment.fileName) check(target.renameTo(file(a, verified)))
                            copied[copied.lastIndex] = verified
                        }
                    } else {
                        val meta = MediaMetadataRetriever()
                        try {
                            meta.setDataSource(target.path)
                            val millis = meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLong() ?: 0L
                            copied[copied.lastIndex] = attachment.copy(duration = millis / 1000.0)
                        } finally { meta.release() }
                    }
                }
                copied
            } catch (e: Throwable) {
                copied.forEach { delete(a, it) }
                throw e
            } finally {
                release()
            }
        }, done)
    }

    fun record(done: ((Attachment) -> Unit)? = null) {
        if (a.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            onRecord = done
            val permissions = if (Build.VERSION.SDK_INT >= 33)
                arrayOf(Manifest.permission.RECORD_AUDIO, Manifest.permission.POST_NOTIFICATIONS)
            else arrayOf(Manifest.permission.RECORD_AUDIO)
            a.requestPermissions(permissions, RECORD)
            return
        }
        stop()
        VoiceService.begin(a, done)
    }

    fun permission(requestCode: Int, grantResults: IntArray) {
        if (requestCode != RECORD && requestCode != SPEECH) return
        // A declined notification request does not prevent recording or saving from Teum.
        val granted = grantResults.isNotEmpty() &&
            a.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            AlertDialog.Builder(a).setTitle(t("마이크 권한이 필요해요", "Microphone access needed"))
                .setMessage(t("권한에서 마이크를 허용한 뒤 다시 녹음해 주세요.",
                    "Allow microphone access in Permissions, then try recording again."))
                .setPositiveButton(t("설정 열기", "Open settings")) { _, _ ->
                    runCatching { a.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", a.packageName, null))) }
                }.setNegativeButton(android.R.string.cancel, null).show()
        } else if (requestCode == RECORD) record(onRecord)
        else onSpeech?.let(::dictate)
        onRecord = null
        onSpeech = null
    }

    fun stop() {
        cancelDictation?.invoke()
        cancelDictation = null
        playback?.dismiss()
    }

    fun thumbnail(attachment: Attachment): View {
        val size = (84 * a.resources.displayMetrics.density).toInt()
        return if (attachment.kind == "image") image(attachment, size).apply {
            scaleType = ImageView.ScaleType.CENTER_CROP
            setOnClickListener { view(attachment) }
        } else Button(a).apply {
            text = if (attachment.kind == "audio") "▶  ${attachment.duration.toInt()}s" else "▶  Video"
            setOnClickListener { view(attachment) }
        }
    }

    private fun image(item: Attachment, size: Int): ImageView {
        val view = ImageView(a).apply { contentDescription = t("사진", "Photo") }
        val path = file(a, item).path
        imagePool.execute {
            runCatching {
                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, opts)
                while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize.coerceAtLeast(1) > size * 2) {
                    opts.inSampleSize = opts.inSampleSize.coerceAtLeast(1) * 2
                }
                opts.inJustDecodeBounds = false
                val bitmap = BitmapFactory.decodeFile(path, opts)
                val angle = runCatching { when (ExifInterface(path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)) {
                    ExifInterface.ORIENTATION_ROTATE_90 -> 90
                    ExifInterface.ORIENTATION_ROTATE_180 -> 180
                    ExifInterface.ORIENTATION_ROTATE_270 -> 270
                    else -> 0
                } }.getOrDefault(0)
                a.runOnUiThread {
                    if (bitmap == null) view.setImageResource(android.R.drawable.ic_menu_report_image)
                    else {
                        view.setImageBitmap(bitmap)
                        view.rotation = angle.toFloat()
                    }
                }
            }
        }
        return view
    }

    fun view(attachment: Attachment) {
        if (attachment.kind == "audio") return play(attachment)
        playback?.dismiss()
        val video = if (attachment.kind == "video") VideoView(a).apply {
            setVideoPath(file(a, attachment).path)
            setMediaController(MediaController(a))
        } else null
        val content = video ?: image(attachment, 1200).apply {
            setOnClickListener {
                scaleX = if (scaleX == 1f) 2f else 1f
                scaleY = scaleX
            }
        }
        val d = AlertDialog.Builder(a, android.R.style.Theme_Material_NoActionBar_Fullscreen)
            .setView(content).setNegativeButton(android.R.string.cancel, null).create()
        d.setOnDismissListener { video?.stopPlayback() }
        playback = d
        d.show()
        video?.start()
    }

    internal fun audioInfo(audio: Attachment, failed: Boolean, show: (Long, CaptureIssue?) -> Unit) {
        val known = a.captureIssue(audio)
        val cached = audioLengths.get(audio.fileName)
        show(voiceDuration(audio.duration, cached), known)
        if (cached != null && (!failed || known != null)) return
        val app = a.applicationContext
        imagePool.execute {
            val source = runCatching { file(app, audio) }.getOrNull() ?: return@execute
            val millis = voiceDuration(audio.duration, cached ?: encodedDuration(source))
            val legacy = if (failed && known == null && millis in 1L..120_000L)
                OfflineSpeech.inspectInput(app, source) else null
            a.runOnUiThread {
                if (!a.isDestroyed && !a.isFinishing) {
                    if (millis > 0) audioLengths.put(audio.fileName, millis)
                    show(millis, known ?: legacy)
                }
            }
        }
    }

    fun play(attachment: Attachment) {
        stop()
        val player = MediaPlayer()
        val body = a.col().pad(20, 18)
        val header = body.add(a.row())
        header.add(a.icon("wave", a.ink), 20, 20)
        header.fill(a.label(t("녹음 재생", "Recording"), 16, a.ink, true), 8)
        val time = header.add(a.label("00:00", 21, a.ink, true).apply { fontFeatureSettings = "tnum" }, WRAP, left = 8)
        val total = header.add(a.label("", 14, a.muted).apply { fontFeatureSettings = "tnum" }, WRAP, left = 5)
        val seek = body.add(SeekBar(a).apply {
            contentDescription = t("재생 위치", "Playback position")
            progressTintList = ColorStateList.valueOf(a.ink)
            thumbTintList = ColorStateList.valueOf(a.ink)
            progressBackgroundTintList = ColorStateList.valueOf(a.rule)
            isEnabled = false
        }, h = 52, top = 12)
        val actions = body.add(a.row(), top = 10)
        val dialog = a.voicePanel(body, cancelable = true)
        actions.add(a.button(t("닫기", "Close")) { dialog.dismiss() }.voiceButton(), 0, weight = 1f)
        val toggle = a.button(t("준비 중", "Loading"), true) {}.voiceButton()
        toggle.isEnabled = false
        actions.add(toggle, 0, weight = 1.45f, left = 10)
        var dragging = false
        var ended = false
        var second = -1
        fun progress(millis: Int) {
            if (second == millis / 1000) return
            second = millis / 1000
            val clock = voiceTime(millis.toLong())
            time.text = clock
            if (Build.VERSION.SDK_INT >= 30) seek.stateDescription = "$clock ${total.text}"
        }
        val ticker = object : Runnable {
            override fun run() {
                if (!dialog.isShowing) return
                if (!dragging) {
                    seek.progress = player.currentPosition
                    progress(seek.progress)
                }
                seek.postDelayed(this, 150)
            }
        }
        fun resume() {
            if (ended) {
                player.seekTo(0L, MediaPlayer.SEEK_CLOSEST)
                ended = false
            }
            player.start()
            toggle.text = t("일시정지", "Pause")
            seek.removeCallbacks(ticker)
            seek.post(ticker)
        }
        dialog.setOnDismissListener {
            seek.removeCallbacks(ticker)
            player.release()
            if (playback === dialog) playback = null
        }
        player.setOnErrorListener { _, _, _ ->
            if (dialog.isShowing) {
                dialog.dismiss()
                a.ioToast(t("재생할 수 없어요.", "Playback failed."))
            }
            true
        }
        player.setOnCompletionListener {
            if (!dialog.isShowing) return@setOnCompletionListener
            seek.removeCallbacks(ticker)
            ended = true
            toggle.text = t("다시 재생", "Replay")
            if (!dragging) {
                seek.progress = seek.max
                progress(seek.max)
            }
        }
        player.setOnPreparedListener {
            if (!dialog.isShowing) return@setOnPreparedListener
            seek.max = player.duration.coerceAtLeast(1)
            audioLengths.put(attachment.fileName, seek.max.toLong())
            total.text = "/ " + voiceTime(seek.max.toLong())
            progress(0)
            seek.isEnabled = true
            toggle.isEnabled = true
            fun moveTo(value: Int) {
                ended = false
                player.seekTo(value.toLong(), MediaPlayer.SEEK_CLOSEST)
                if (!player.isPlaying) toggle.text = t("재생", "Play")
            }
            seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, value: Int, user: Boolean) {
                    if (user) {
                        progress(value)
                        if (!dragging) moveTo(value) // Keyboard and accessibility actions
                    }
                }
                override fun onStartTrackingTouch(bar: SeekBar) { dragging = true }
                override fun onStopTrackingTouch(bar: SeekBar) { dragging = false; moveTo(bar.progress) }
            })
            toggle.setOnClickListener {
                if (player.isPlaying) {
                    player.pause()
                    seek.removeCallbacks(ticker)
                    toggle.text = t("재생", "Play")
                } else resume()
            }
            resume()
        }
        playback = dialog
        runCatching { player.setDataSource(file(a, attachment).path); player.prepareAsync() }.onFailure {
            dialog.dismiss()
            a.ioToast(t("녹음 파일이 없어요.", "Missing audio file."))
        }
    }

    internal fun settings(issue: CaptureIssue? = null) {
        val checkMic = issue in listOf(CaptureIssue.SILENT, CaptureIssue.WEAK, CaptureIssue.PERMISSION)
        val body = a.col().pad(20, 18)
        val title = t("기기 내 전사", "On-device transcription")
        body.add(a.label(title, 20, a.ink, true))
        if (issue != null) body.add(a.label(a.issueText(issue), 15, a.ink, true), top = 14)
        if (checkMic) body.add(a.label(t("마이크 권한, 음소거와 연결된 이어폰을 확인한 뒤 다시 녹음하세요.",
            "Check microphone access, mute and connected headsets before recording again."), 14, a.muted), top = 8)
        val message = when {
            Build.VERSION.SDK_INT < 33 -> t("녹음 전사는 Android 13 이상이 필요해요. 녹음과 재생은 계속 사용할 수 있어요.",
                "Transcribing a recording requires Android 13 or later. Recording and playback are still available.")
            !OfflineSpeech.available(a) -> t("기기 내 음성 인식기가 없어요. 음성 설정에서 지원 여부를 확인하세요.",
                "No on-device recognizer found. Check support in voice settings.")
            else -> t("음성 설정에서 한국어 오프라인 모델을 확인하세요. 설치를 마치면 노트에서 다시 전사할 수 있어요.",
                "Check the English offline model in voice settings. After installation, retry from the note.")
        }
        body.add(a.label(message, 14, a.muted).apply { setLineSpacing(a.dp(4).toFloat(), 1f) }, top = 10)
        val dialog = a.voicePanel(body, cancelable = true)
        fun open(intent: Intent) {
            runCatching { a.startActivity(intent) }.onSuccess { dialog.dismiss() }
                .onFailure { a.ioToast(t("시스템 설정에서 마이크와 음성 인식을 확인하세요.",
                    "Check microphone and speech recognition in system settings.")) }
        }
        if (checkMic) body.add(a.button(t("마이크 설정 열기", "Microphone settings"), true) {
            open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", a.packageName, null)))
        }.voiceButton(), top = 18)
        if (Build.VERSION.SDK_INT >= 33) body.add(a.button(t("음성 설정 열기", "Voice settings"), !checkMic) {
            open(Intent(Settings.ACTION_VOICE_INPUT_SETTINGS))
        }.voiceButton(), top = if (checkMic) 8 else 18)
        body.add(a.button(t("닫기", "Close")) { dialog.dismiss() }.voiceButton(), top = 8)
    }

    fun transcribe(attachment: Attachment, done: (String?) -> Unit) {
        if (!OfflineSpeech.available(a)) {
            done(null)
            return settings()
        }
        OfflineSpeech.transcribe(a, attachment) { text ->
            if (!a.isDestroyed && !a.isFinishing) done(text)
        }
    }
}
private val imagePool = java.util.concurrent.Executors.newFixedThreadPool(2)
