package ai.twolab.teum

import android.content.*
import android.database.Cursor
import android.database.MatrixCursor
import android.graphics.*
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.text.*
import java.io.File
import java.io.FileNotFoundException
import java.time.format.DateTimeFormatter

/** Share only generated images. Never expose the attachment store or note database. */
class ImageProvider : ContentProvider() {
    override fun onCreate() = true
    override fun getType(uri: Uri) = "image/png"

    private fun image(uri: Uri): File {
        val name = uri.lastPathSegment ?: throw FileNotFoundException()
        val folder = File(requireNotNull(context).cacheDir, "cards")
        val file = File(folder, name)
        if (uri.pathSegments.size != 1 || !name.matches(Regex("[0-9A-F-]{36}\\.png")) ||
            !file.isFile || file.canonicalFile.parentFile != folder.canonicalFile) throw FileNotFoundException()
        return file
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException()
        return ParcelFileDescriptor.open(image(uri), ParcelFileDescriptor.MODE_READ_ONLY)
    }
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?,
                       selectionArgs: Array<out String>?, sortOrder: String?): Cursor {
        val file = image(uri)
        val names = projection?.toList() ?: listOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        return MatrixCursor(names.toTypedArray()).apply {
            addRow(names.map {
                when (it) {
                    OpenableColumns.DISPLAY_NAME -> "Teum.png"
                    OpenableColumns.SIZE -> file.length()
                    else -> null
                }
            })
        }
    }
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}

internal fun MainActivity.copyNoteImage(note: Note) {
    val date = note.date.local().format(DateTimeFormatter.ofPattern("yyyy.MM.dd    HH:mm"))
    val text = note.text.ifBlank { note.attachments.mapNotNull { it.transcription }.joinToString("\n") }
    val photo = note.attachments.firstOrNull { it.kind == "image" }
    if (text.isEmpty() && photo == null) return toast(t("이미지로 만들 본문이 없어요.", "No text to copy."))
    ioWork(t("노트 이미지 만드는 중", "Preparing image"), {
        val folder = File(cacheDir, "cards").apply { mkdirs() }
        folder.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86400000 }?.forEach { it.delete() }
        val ink = TextPaint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.rgb(28, 28, 32) }
        fun layout(size: Float): StaticLayout {
            ink.textSize = size
            return StaticLayout.Builder.obtain(text, 0, text.length, ink, 928)
                .setIncludePad(true).setLineSpacing(0f, 1.28f).build()
        }
        var lines = layout(52f)
        while (lines.height > 3600 && ink.textSize > 20) lines = layout(ink.textSize - 4)
        require(lines.height <= 4700) { t("노트가 너무 길어서 한 장에 담을 수 없어요.", "Note is too long for one image.") }
        val picture = photo?.let {
            val path = Media.file(this, it).path
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, options)
            options.inSampleSize = 1
            while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > 1600) options.inSampleSize *= 2
            options.inJustDecodeBounds = false
            BitmapFactory.decodeFile(path, options)
        }
        val h = picture?.let { minOf(980, it.height * 928 / it.width) } ?: 0
        val height = maxOf(780, lines.height + 340 + h)
        val card = Bitmap.createBitmap(1080, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(card)
        canvas.drawColor(Color.rgb(249, 248, 245))
        val label = Paint(Paint.ANTI_ALIAS_FLAG).apply { textSize = 30f; color = Color.DKGRAY }
        canvas.drawText(date, 76f, 92f, label)
        canvas.save()
        canvas.translate(76f, 165f)
        lines.draw(canvas)
        canvas.restore()
        if (picture != null) {
            val width = h * picture.width / picture.height
            val top = 202 + lines.height
            canvas.drawBitmap(picture, null, Rect(76, top, 76 + width, top + h), null)
            picture.recycle()
        }
        label.typeface = Typeface.DEFAULT_BOLD
        canvas.drawText("Teum", 76f, height - 70f, label)
        val file = File(folder, uuid() + ".png")
        file.outputStream().use { check(card.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        card.recycle()
        Uri.Builder().scheme("content").authority("ai.twolab.teum.share").appendPath(file.name).build()
    }) { uri ->
        val clip = ClipData.newUri(contentResolver, "Teum", uri)
        getSystemService(android.content.ClipboardManager::class.java)?.setPrimaryClip(clip)
        confirm(t("이미지를 복사했어요. 다른 앱에 바로 공유할까요?", "Image copied. Share to another app?"),
            t("공유", "Share")) {
            val send = Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = clip }
            startActivity(Intent.createChooser(send, t("노트 공유", "Share note")))
        }
    }
}
