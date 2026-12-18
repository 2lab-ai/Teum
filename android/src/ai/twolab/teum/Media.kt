package ai.twolab.teum

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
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

class Media(private val a: Activity) {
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
            runCatching { file(context, attachment).delete() }
        }
    }

    private var onPhotos: ((List<Attachment>) -> Unit)? = null
    private var onAudio: ((Attachment) -> Unit)? = null
    private var onRecord: ((Attachment) -> Unit)? = null
    private var onSpeech: ((String) -> Unit)? = null

    private var playback: AlertDialog? = null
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
        OfflineSpeech.listen(a) { text ->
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
            a.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), RECORD)
            return
        }
        playback?.dismiss()
        VoiceService.begin(a as MainActivity, done)
    }

    fun permission(requestCode: Int, grantResults: IntArray) {
        if (requestCode != RECORD && requestCode != SPEECH) return
        val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
        if (!granted) a.ioToast(t("마이크 사용 권한이 필요합니다.", "Microphone permission is required."))
        else if (requestCode == RECORD) record(onRecord)
        else onSpeech?.let(::dictate)
        onRecord = null
        onSpeech = null
    }

    fun stop() { playback?.dismiss() }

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

    fun play(attachment: Attachment) {
        playback?.dismiss()
        val player = MediaPlayer()
        val seek = SeekBar(a)
        val pause = Button(a).apply { text = "Ⅱ" }
        val box = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; addView(seek); addView(pause) }
        val dialog = AlertDialog.Builder(a).setTitle(t("녹음 재생", "Recording"))
            .setView(box).setNegativeButton(android.R.string.cancel, null).create()
        val ticker = object : Runnable {
            override fun run() {
                if (!dialog.isShowing) return
                if (!seek.isPressed) seek.progress = player.currentPosition
                seek.postDelayed(this, 250)
            }
        }
        dialog.setOnDismissListener { seek.removeCallbacks(ticker); player.release() }
        player.setOnErrorListener { _, _, _ -> dialog.dismiss(); a.ioToast(t("재생할 수 없습니다.", "Playback failed.")); true }
        player.setOnCompletionListener { pause.text = "▶" }
        player.setOnPreparedListener {
            seek.max = player.duration
            seek.setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, value: Int, user: Boolean) { if (user) player.seekTo(value) }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
            pause.setOnClickListener {
                if (player.isPlaying) { player.pause(); pause.text = "▶" }
                else { player.start(); pause.text = "Ⅱ" }
            }
            player.start()
            seek.post(ticker)
        }
        playback = dialog
        dialog.show()
        runCatching { player.setDataSource(file(a, attachment).path); player.prepareAsync() }.onFailure {
            dialog.dismiss()
            a.ioToast(t("녹음 파일이 없습니다.", "Missing audio file."))
        }
    }

    fun settings() {
        val message = t("Android 13 이상에서 기기의 음성 인식 모델로 녹음을 전사합니다. 해당 언어의 오프라인 모델이 필요해요. 지원되지 않으면 녹음만 남겨요.",
            "On Android 13 or newer, install the matching offline speech model. If unavailable, only audio is saved.")
        AlertDialog.Builder(a).setTitle(t("기기 내 전사", "On-device transcription"))
            .setMessage(message).setPositiveButton(android.R.string.ok, null).show()
    }

    fun transcribe(attachment: Attachment, done: (String) -> Unit) {
        if (!OfflineSpeech.available(a)) return settings()
        val progress = AlertDialog.Builder(a).setMessage(t("기기에서 전사 중", "Transcribing on device"))
            .setCancelable(false).show()
        OfflineSpeech.transcribe(a, attachment) { text ->
            if (!a.isDestroyed && !a.isFinishing) {
                progress.dismiss()
                if (text == null) settings() else done(text)
            }
        }
    }
}
private val imagePool = java.util.concurrent.Executors.newFixedThreadPool(2)
