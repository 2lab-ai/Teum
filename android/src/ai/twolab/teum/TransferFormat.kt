package ai.twolab.teum

import android.content.Context
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.OutputStream
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeFormatterBuilder
import java.time.format.TextStyle
import java.time.format.FormatStyle
import java.util.Locale
import java.util.UUID
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

internal fun obj(vararg pairs: Pair<String, Any?>) = JSONObject().apply {
    for ((key, value) in pairs) put(key, value)
}
internal fun JSONArray.objects() = (0 until length()).map { getJSONObject(it) }
internal fun JSONObject.bytes() = toString().toByteArray()
internal fun iso(time: Long = System.currentTimeMillis()) = Instant.ofEpochMilli(time).truncatedTo(java.time.temporal.ChronoUnit.SECONDS).toString()
internal fun syncDate(time: Long) = DateTimeFormatterBuilder().appendInstant(3).toFormatter().format(Instant.ofEpochMilli(time))
internal fun String.noteTime() = Instant.parse(this).toEpochMilli()
internal fun String.canonicalId() = UUID.fromString(this).toString().uppercase(Locale.ROOT).also { require(it.equals(this, true)) }
internal val Attachment.audio get() = kind == "audio"
internal val Attachment.folder get() = if (audio) "audio" else "media"

internal fun Note.exportJson(sync: Boolean = false): JSONObject {
    val voices = attachments.filter { it.audio }.map { it.id }
    val photos = attachments.filterNot { it.audio }.map { it.id }
    return obj("id" to id, "date" to if (sync) syncDate(date) else iso(date),
        "text" to text, "charCount" to charCount, "transcriptionStatus" to transcriptionStatus,
        "audioRecordingIds" to voices.takeIf { it.isNotEmpty() }?.let { JSONArray(it) },
        "mediaAttachmentIds" to photos.takeIf { it.isNotEmpty() }?.let { JSONArray(it) },
        "mediaCount" to photos.size, "deletedAt" to deletedAt?.let(::iso))
}

internal fun Attachment.metadata(note: Note, size: Long) = obj(
    "noteId" to note.id, "id" to id, "fileName" to fileName, "fileSize" to size,
    "duration" to duration, "transcription" to transcription, "createdAt" to iso(createdAt),
    "mimeType" to mime, "type" to kind, "textOverlay" to textOverlay
)

internal fun decodeNote(row: JSONObject, lookup: (String, Boolean) -> Attachment?): Note {
    val attachments = mutableListOf<Attachment>()
    for ((key, audio) in listOf("audioRecordingIds" to true, "mediaAttachmentIds" to false)) {
        if (row.isNull(key)) continue
        val ids = row.getJSONArray(key)
        for (i in 0 until ids.length()) lookup(ids.getString(i).canonicalId(), audio)?.let { attachments.add(it) }
    }
    require(row.get("text") is String)
    return Note(row.getString("id").canonicalId(), row.getString("date").noteTime(),
        row.getString("text"), attachments, if (row.isNull("deletedAt")) null else row.getString("deletedAt").noteTime(),
        transcriptionStatus = row.optString("transcriptionStatus").takeUnless { row.isNull("transcriptionStatus") })
}

private fun summary(notes: List<Note>): JSONObject {
    val chars = notes.sumOf { it.charCount }
    val weekday = notes.groupingBy { it.day.dayOfWeek }.eachCount().maxByOrNull { it.value }?.key
    return obj("totalNotes" to notes.size, "totalCharacters" to chars,
        "averageLength" to chars / notes.size.coerceAtLeast(1), "longestStreak" to Core.streak(notes).longest,
        "mostProductiveWeekday" to (weekday?.getDisplayName(TextStyle.FULL, Locale.getDefault()) ?: ""),
        "firstNoteDate" to notes.minOfOrNull { it.date }?.let(::iso),
        "lastNoteDate" to notes.maxOfOrNull { it.date }?.let(::iso))
}

internal const val IMPORT_LIMIT = 100_000_000L
internal fun checkTransferSize(bytes: Long) {
    require(bytes in 0..IMPORT_LIMIT) { "100 MB limit. Export a smaller selection." }
}

// The iOS reader consumes local headers directly, without trailing data descriptors.
internal fun writeTeumZip(out: OutputStream, payload: ByteArray, files: Map<String, File>) {
    checkTransferSize(payload.size.toLong() + files.values.sumOf { it.length() })
    ZipOutputStream(out.buffered()).use { zip ->
        fun entry(name: String, length: Long, checksum: Long) {
            zip.putNextEntry(ZipEntry(name).apply {
                method = ZipEntry.STORED
                size = length
                compressedSize = length
                crc = checksum
            })
        }
        entry("notes.json", payload.size.toLong(), CRC32().apply { update(payload) }.value)
        zip.write(payload)
        zip.closeEntry()
        val block = ByteArray(65536)
        for ((name, file) in files) {
            require(file.isFile && file.length() > 0) { "Missing attachment: $name" }
            val checksum = CRC32()
            file.inputStream().use { input ->
                while (true) {
                    val count = input.read(block)
                    if (count < 0) break
                    checksum.update(block, 0, count)
                }
            }
            entry(name, file.length(), checksum.value)
            file.inputStream().use { it.copyTo(zip) }
            zip.closeEntry()
        }
    }
}

internal class FileExport(private val context: Context, val notes: List<Note>, val stats: Boolean) {
    private fun json(): JSONObject {
        val voices = JSONArray()
        val images = JSONArray()
        notes.forEach { note ->
            note.attachments.forEach { item ->
                (if (item.audio) voices else images).put(item.metadata(note, Media.file(context, item).length()))
            }
        }
        return obj("schemaVersion" to "2.0", "exportDate" to iso(), "exportSource" to "Mono",
            "notes" to JSONArray(notes.map { it.exportJson() }), "audioMetadata" to voices,
            "mediaMetadata" to images, "statistics" to if (stats) summary(notes) else null)
    }

    private fun archive(out: OutputStream) {
        val payload = json().bytes()
        val files = notes.flatMap { it.attachments }.associate { item ->
            "${item.folder}/${item.fileName}" to Media.file(context, item)
        }
        writeTeumZip(out, payload, files)
    }

    private fun csv(out: OutputStream) {
        val fmt = DateTimeFormatter.ofPattern("HH:mm:ss", Locale.ROOT).withZone(ZoneId.systemDefault())
        out.bufferedWriter().use { w ->
            w.appendLine("Date,Time,Text,Character Count,Audio Count,Media Count")
            notes.forEach { note ->
                val voice = note.attachments.count { it.audio }
                val text = note.text.replace("\"", "\"\"")
                val time = fmt.format(Instant.ofEpochMilli(note.date))
                w.appendLine("\"${note.day}\",\"$time\",\"$text\",${note.charCount},$voice,${note.attachments.size - voice}")
            }
        }
    }

    private fun heading(): String {
        if (!stats) return "Teum"
        val info = summary(notes)
        return "Teum   ·   ${info.getInt("totalNotes")} notes   ·   ${info.getInt("totalCharacters")} characters   ·   ${info.getInt("longestStreak")} days"
    }

    private fun markdown(out: OutputStream) {
        out.bufferedWriter().use { w ->
            w.appendLine("# ${heading()}\n")
            w.appendLine("## Notes\n")
            notes.forEach {
                w.appendLine("### ${syncDate(it.date)}\n")
                w.appendLine(it.text)
                w.appendLine("\n---\n")
            }
        }
    }

    private fun pdf(out: OutputStream) {
        val doc = PdfDocument()
        try {
            var pageNo = 0
            fun page() = doc.startPage(PdfDocument.PageInfo.Builder(595, 842, ++pageNo).create())
            var page = page()
            var y = 48
            fun write(text: String, size: Int, ink: Int) {
                val pen = TextPaint(1).apply { textSize = size.toFloat(); color = ink }
                val layout = StaticLayout.Builder.obtain(text, 0, text.length, pen, 505)
                    .setAlignment(Layout.Alignment.ALIGN_NORMAL).setLineSpacing(2f, 1f).build()
                var line = 0
                while (line < layout.lineCount) {
                    val top = layout.getLineTop(line)
                    if (y + layout.getLineBottom(line) - top > 795) {
                        doc.finishPage(page)
                        page = page()
                        y = 48
                    }
                    do { line++ } while (line < layout.lineCount && y + layout.getLineBottom(line) - top <= 795)
                    val height = layout.getLineTop(line) - top
                    page.canvas.apply {
                        save()
                        translate(45f, (y - top).toFloat())
                        clipRect(0, top, 505, top + height)
                        layout.draw(this)
                        restore()
                    }
                    y += height
                }
                y += 8
            }
            write(heading(), 16, 0xff171717.toInt())
            notes.forEach {
                write(Instant.ofEpochMilli(it.date).atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm")), 10, 0xff525252.toInt())
                write(it.text, 12, 0xff171717.toInt())
            }
            doc.finishPage(page)
            doc.writeTo(out)
        } finally { doc.close() }
    }

    fun write(format: String, output: OutputStream) {
        when (format) {
            "zip" -> archive(output)
            "json" -> output.write(json().bytes())
            "pdf" -> pdf(output)
            "csv" -> csv(output)
            "md" -> markdown(output)
            else -> error("Unknown format")
        }
    }
}

internal data class ImportOptions(val duplicates: Int, val preserveIds: Boolean, val includeTrash: Boolean, val verify: Boolean)
internal data class ImportResult(val notes: List<Note>, val added: Int, val updated: Int, val skipped: Int, val missing: Int)

internal fun combineNotes(original: List<Note>, incoming: List<Note>, options: ImportOptions, missing: Int): ImportResult {
    val notes = original.associateByTo(linkedMapOf()) { it.id }
    var added = 0
    var updated = 0
    var skipped = 0
    for (raw in incoming) {
        if ((raw.text.isBlank() && raw.attachments.isEmpty()) || (raw.deletedAt != null && !options.includeTrash)) { skipped++; continue }
        val note = raw.copy(id = if (options.preserveIds) raw.id else uuid(), deletedAt = null)
        val old = notes[note.id]
        when {
            old == null -> { added++; notes[note.id] = note }
            options.duplicates == 1 -> { updated++; notes[note.id] = note }
            options.duplicates == 2 -> { added++; val id = uuid(); notes[id] = note.copy(id = id) }
            options.duplicates == 3 -> { updated++; notes[old.id] = old.copy(text = old.text + "\n\n---\n\n" + note.text) }
            else -> skipped++
        }
    }
    return ImportResult(notes.values.toList(), added, updated, skipped, missing)
}

// The caller owns the stage. Incoming names never become paths on the device.
internal class FileImport(private val stage: File, private val original: List<Note>, private val opts: ImportOptions,
    private val available: (Attachment) -> Boolean) {
    private val known = original.flatMap { it.attachments }.associateBy { it.id }
    private var expanded = 0L
    private var missing = 0

    fun read(source: File): ImportResult {
        val zip = source.inputStream().use { it.read() == 80 && it.read() == 75 }
        val input = if (zip) ZipFile(source).use { z ->
            val records = z.getEntry("notes.json") ?: error("Missing notes.json")
            val file = File(stage, "notes.json")
            z.getInputStream(records).use { stream -> file.outputStream().use { expanded = stream.copyLimited(it, IMPORT_LIMIT) } }
            json(JSONObject(file.readText()), z)
        } else {
            val text = source.readText().removePrefix("\uFEFF").trimStart()
            when {
                text.startsWith("{") -> json(JSONObject(text), null)
                text.startsWith("Date,Time,Text") -> readCsv(text)
                text.startsWith("#") -> readMarkdown(text)
                else -> error("Unsupported format")
            }
        }
        require(input.size in 1..100000 && input.distinctBy { it.id }.size == input.size) { "Empty, duplicate or too many notes" }
        return combineNotes(original, input, opts, missing)
    }

    private fun json(data: JSONObject, zip: ZipFile?): List<Note> {
        require(data.optString("schemaVersion", data.optString("version")) == "2.0") { "Unsupported export file" }
        val rows = data.getJSONArray("notes")
        require(rows.length() <= 100000)
        val references = mapOf("audioRecordingIds" to "audioMetadata", "mediaAttachmentIds" to "mediaMetadata")
            .mapValues { (_, key) -> data.optJSONArray(key)?.objects().orEmpty().groupBy { it.getString("noteId").canonicalId() } }
        val metadata = references.values.flatMap { it.values.flatten() }.associateBy { it.getString("id").canonicalId() }
        val resolved = mutableMapOf<Pair<String, Boolean>, Attachment?>()
        fun resolve(id: String, audio: Boolean): Attachment? = resolved.getOrPut(id to audio) {
            val info = metadata[id]
            val defaultName = if (audio) "recording_$id.m4a" else "${id}_original.jpg"
            val name = Media.leaf(info?.optString("fileName") ?: defaultName)
            val ext = File(name).extension.lowercase(Locale.ROOT).takeIf { it.matches(Regex("[a-z0-9]{1,8}")) } ?: "bin"
            val kind = if (audio) "audio" else if (info?.optString("type") == "video" || ext in listOf("mp4", "mov", "m4v")) "video" else "image"
            val local = "${uuid()}.$ext"
            val item = Attachment(if (known.containsKey(id) && zip != null) uuid() else id, kind, local,
                info?.optDouble("duration", 0.0) ?: 0.0, info?.optString("transcription")?.takeIf { it.isNotEmpty() },
                info?.optString("mimeType").orEmpty(), info?.optString("createdAt")?.takeIf { it.isNotEmpty() }?.noteTime() ?: System.currentTimeMillis(),
                textOverlay = info?.optString("textOverlay")?.takeUnless { info.isNull("textOverlay") })
            val entry = zip?.getEntry("${item.folder}/$name")
            if (zip != null && entry != null && !entry.isDirectory) {
                zip.getInputStream(entry).use { input ->
                    File(stage, local).outputStream().use { out ->
                        val count = input.copyLimited(out, IMPORT_LIMIT - expanded)
                        val expected = info?.optLong("fileSize", count) ?: count
                        require(count > 0 && (!opts.verify || expected == count)) { "Attachment size mismatch" }
                        expanded += count
                    }
                }
                item
            } else {
                val existing = known[id]?.takeIf { it.audio == audio && available(it) }
                if (existing == null) {
                    require(zip == null || !opts.verify) { "Missing attachment: $name" }
                    missing++
                }
                existing
            }
        }
        return rows.objects().map { row ->
            val noteId = runCatching { row.getString("id").canonicalId() }.getOrElse { uuid() }
            row.put("id", noteId)
            for ((key, byNote) in references) {
                if (row.isNull(key)) byNote[noteId]?.let { items -> row.put(key, JSONArray(items.map { it.getString("id") })) }
            }
            decodeNote(row, ::resolve)
        }
    }
}

internal fun readCsv(text: String): List<Note> {
    val result = mutableListOf<Note>()
    var quoted = false
    val field = StringBuilder()
    val row = mutableListOf<String>()
    var p = text.indexOf('\n') + 1
    require(p > 0)
    while (p <= text.length) {
        val ch = text.getOrNull(p++) ?: '\n'
        when {
            ch == '"' && quoted && text.getOrNull(p) == '"' -> { field.append('"'); p++ }
            ch == '"' -> quoted = !quoted
            !quoted && ch == ',' -> { row.add(field.toString()); field.clear() }
            !quoted && ch == '\r' -> Unit
            !quoted && ch == '\n' -> {
                row.add(field.toString()); field.clear()
                if (row.size > 1 || row[0].isNotEmpty()) {
                    require(row.size >= 3)
                    val millis = LocalDateTime.parse(row[0] + "T" + row[1]).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
                    result.add(Note(date = millis, text = row[2]))
                }
                row.clear()
            }
            else -> field.append(ch)
        }
    }
    require(!quoted)
    return result
}

private fun markdownTime(stamp: String): Long? {
    runCatching { stamp.noteTime() }.getOrNull()?.let { return it }
    val formats = listOf(DateTimeFormatter.ISO_LOCAL_DATE, DateTimeFormatter.ofPattern("yyyy년 M월 d일", Locale.KOREAN),
        DateTimeFormatter.ofPattern("MMMM d, yyyy", Locale.US),
        DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(Locale.getDefault()))
    for (format in formats) {
        val day = runCatching { LocalDate.parse(stamp, format) }.getOrNull() ?: continue
        return day.atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
    }
    return null
}

internal fun readMarkdown(text: String): List<Note> {
    val normalized = text.replace("\r\n", "\n")
    val sections = Regex("(?m)^###? ([^\\n]{1,96})\\n").findAll(normalized).mapNotNull { header ->
        val time = markdownTime(header.groupValues[1]) ?: return@mapNotNull null
        header to time
    }.toList()
    val headers = sections.filterIndexed { i, (match, _) ->
        i == 0 || !normalized.startsWith("# Teum") ||
            normalized.regionMatches(match.range.first - 5, "---\n\n", 0, 5)
    }
    return headers.mapIndexed { i, (match, millis) ->
        val body = normalized.substring(match.range.last + 1, headers.getOrNull(i + 1)?.first?.range?.first ?: normalized.length)
        Note(date = millis, text = body.removePrefix("\n").removeSuffix("\n\n---\n\n"))
    }
}
