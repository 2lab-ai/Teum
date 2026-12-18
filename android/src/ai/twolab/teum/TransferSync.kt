package ai.twolab.teum

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.util.Locale
import java.util.UUID

internal data class SyncAction(val id: String, val kind: String, val copy: String? = null)
internal data class SyncMerge(val notes: List<Note>, val publish: Boolean, val conflicts: Int)

internal fun ByteArray.syncHex(): String = buildString(size * 2) {
    val digits = "0123456789abcdef"
    for (value in this@syncHex) {
        append(digits[(value.toInt() ushr 4) and 15])
        append(digits[value.toInt() and 15])
    }
}

private fun File.sha256(): String {
    require(isFile && length() in 1..100_000_000L) { "Missing or oversized attachment" }
    val digest = MessageDigest.getInstance("SHA-256")
    inputStream().buffered().use { input ->
        val buffer = ByteArray(65536)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            digest.update(buffer, 0, n)
        }
    }
    return digest.digest().syncHex()
}

// Each device compares the same logical representation before and after a wire round trip.
// Ignore transient file paths, encryption nonces, upload timestamps and regenerated thumbnails.
internal fun Note.syncDigest(hash: (Attachment) -> String): String {
    val digest = MessageDigest.getInstance("SHA-256")
    fun field(value: String?) {
        val bytes = value.orEmpty().toByteArray()
        digest.update(("${bytes.size}:").toByteArray())
        digest.update(bytes)
    }
    field(date.toString())
    field(text)
    field(transcriptionStatus)
    for (file in attachments.sortedBy { !it.audio }) {
        field(file.id)
        field(file.kind)
        field(file.transcription)
        field(file.textOverlay)
        field(hash(file))
    }
    return digest.digest().syncHex()
}

internal class SyncFiles(private val c: Context, private val stage: File) {
    private val hashes = mutableMapOf<String, String>()
    fun size(item: Attachment) = Media.file(c, item).length()
    fun hash(item: Attachment) = hashes.getOrPut(item.fileName) {
        val incoming = File(stage, Media.leaf(item.fileName))
        if (incoming.isFile) incoming.sha256() else Media.file(c, item).sha256()
    }
    fun index(notes: List<Note>): Map<String, String> =
        notes.filter { it.visible }.associate { it.id to it.syncDigest(::hash) }
}

internal fun syncPlan(base: Map<String, String>, local: Map<String, String>, remote: Map<String, String>): List<SyncAction> {
    val response = Core.call("sync.plan", "base" to JSONObject(base).toString(),
        "local" to JSONObject(local).toString(), "remote" to JSONObject(remote).toString())
    return response.getJSONArray("actions").objects().map {
        SyncAction(it.getString("id").canonicalId(), it.getString("kind"),
            if (it.isNull("copy")) null else it.getString("copy").canonicalId())
    }
}

private fun copyId(noteId: String, suffix: String) =
    UUID.nameUUIDFromBytes("teum/$noteId/$suffix".toByteArray()).toString().uppercase(Locale.ROOT)

// Separate attachment IDs keep both versions addressable by iOS's ID-keyed media store.
// Local files are immutable and may be shared until the last reference is purged.
private fun Note.fork(target: String): Note = copy(id = target,
    attachments = attachments.map { it.copy(id = copyId(target, it.id)) })

internal fun mergeVersions(
    original: List<Note>,
    incoming: List<Note>,
    base: Map<String, String>,
    local: Map<String, String>,
    remote: Map<String, String>,
    actions: List<SyncAction>,
    now: Long = System.currentTimeMillis()
): SyncMerge {
    val result = original.associateByTo(linkedMapOf()) { it.id }
    val pulled = incoming.associateBy { it.id }
    require(result.size == original.size && pulled.size == incoming.size)
    val planned = actions.map { it.id }.toSet()
    require(actions.size == planned.size && planned == base.keys + local.keys + remote.keys)
    var publish = false
    var conflicts = 0
    val copies = mutableListOf<Note>()
    for ((id, kind, copy) in actions) {
        val before = result[id]
        when (kind) {
            "pull" -> {
                val fresh = pulled.getValue(id)
                if (before?.deletedAt != null && before.copy(deletedAt = null) != fresh) {
                    // A prior local-only trashed version must also remain recoverable.
                    copies.add(before.fork(copyId(id, "trash-${before.deletedAt}")))
                }
                result[id] = fresh
            }
            "push" -> { require(local.containsKey(id)); publish = true }
            "trash" -> {
                require(id in base && base[id] == local[id] && id !in remote)
                result[id] = requireNotNull(before).copy(deletedAt = now)
            }
            "delete" -> {
                require(id in base && base[id] == remote[id] && id !in local)
                publish = true
            }
            "conflict" -> {
                require(id in local && id in remote && copy != null && copy != id)
                copies.add(requireNotNull(before).fork(copy))
                result[id] = pulled.getValue(id)
                conflicts++
                publish = true
            }
            "same" -> require(local[id] == remote[id])
            "absent" -> require(id !in local && id !in remote)
            else -> error("Unknown synchronization action")
        }
    }
    for (note in copies) {
        val previous = result[note.id]
        require(previous == null || previous == note) { "Conflict copy already exists with different content" }
        result[note.id] = note
    }
    return SyncMerge(result.values.toList(), publish, conflicts)
}
