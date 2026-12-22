package ai.twolab.teum

import android.content.Context
import android.util.Base64
import android.util.Base64OutputStream
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

private const val MARKER = ".2lab-backup.json"
private const val MANIFEST = ".2lab-manifest.json"
private const val MAX_BODY = 100_000_060
private val shaPattern = Regex("[a-f0-9]{40,64}")
private fun JSONObject.sha(): String = getString("sha").also { require(shaPattern.matches(it)) }
private val month = DateTimeFormatter.ofPattern("yyyy/MM", Locale.ROOT).withZone(ZoneId.systemDefault())
private fun Long.ym() = month.format(Instant.ofEpochMilli(this))
private fun ByteArray.hash() = MessageDigest.getInstance("SHA-256").digest(this).syncHex()
internal class GitHttpError(val status: Int) : IllegalStateException(when (status) {
    401 -> "GitHub rejected this token. Check the token or its expiration date."
    403 -> "GitHub denied access. Check repository permissions and API limits."
    404 -> "Backup not found. Check the repository name and token access."
    else -> "GitHub HTTP $status"
})
private class ChangedHead : IllegalStateException("Remote revision changed while synchronizing. Retrying.")
private fun ByteArray.json() = JSONObject(String(this, Charsets.UTF_8))
private fun repoName(path: String) = path.also { require(Regex("[a-zA-Z0-9-]+/mono-backup-[a-zA-Z0-9_.-]+").matches(it)) }
internal fun ownedBackupName(login: String, source: String): String {
    val path = source.trim().removePrefix("https://github.com/").trimEnd('/').removeSuffix(".git")
    val name = repoName(if ('/' in path) path else "$login/$path")
    require(name.substringBefore('/').equals(login, true)) { "Use the account that owns this backup." }
    return name
}

internal fun validGitCredential(value: String) = value.matches(Regex("[A-Za-z0-9_-]{1,1024}"))

/** The null option always starts a new backup. Selecting an existing backup is explicit even with one result. */
internal class GitBackups(val login: String) {
    init { require(login.matches(Regex("[a-zA-Z0-9-]{1,39}"))) }

    private val found = linkedSetOf<String>()
    val options: List<String?> get() = found.toList() + listOf(null)
    var unverified = 0
        private set

    fun consider(fullName: String, privateRepo: Boolean, marked: (String) -> Boolean) {
        if (!privateRepo || !fullName.substringBefore('/').equals(login, true) ||
            !fullName.substringAfter('/', "").startsWith("mono-backup-")) return
        val name = repoName(fullName)
        if (marked(name)) found.add(name) else unverified++
    }
}

internal data class CreatedRepo(val name: String, val id: Long, val owner: Long, val isPrivate: Boolean)
internal class CreationError(val reason: Reason) : IllegalStateException(reason.name) {
    enum class Reason { DENIED, NOT_READY, CHANGED, HAS_BACKUP }
}

/** One new repository per app session. A retry resumes the one already created and never repeats the POST. */
internal class BackupCreation(private val pause: (Long) -> Unit = Thread::sleep) {
    private var pending: CreatedRepo? = null

    fun <T> open(owner: String, post: () -> CreatedRepo, state: (String) -> CreatedRepo,
        load: (String) -> T, marked: (T) -> Boolean): T {
        val resumed = pending?.takeIf { it.name.substringBefore('/').equals(owner, true) }
        val repo = resumed ?: try {
            post().also { pending = it }
        } catch (error: GitHttpError) {
            // GitHub answers 404 here when a classic token lacks the repo scope.
            throw if (error.status == 403 || error.status == 404) CreationError(CreationError.Reason.DENIED) else error
        }
        try {
            return settled {
                if (!repo.isPrivate || state(repo.name) != repo) throw CreationError(CreationError.Reason.CHANGED)
                load(repo.name).also { if (marked(it)) throw CreationError(CreationError.Reason.HAS_BACKUP) }
            }
        } catch (error: CreationError) {
            // Only a repository that may still appear is worth resuming. Anything else, including one
            // that is still missing on the second try, must not block a new backup until a restart.
            if (error.reason != CreationError.Reason.NOT_READY || resumed != null) pending = null
            throw error
        }
    }

    fun clear() { pending = null }

    // A new repository and its first ref can stay invisible for a moment. Only reads belong here.
    private fun <T> settled(read: () -> T): T {
        var wait = 500L
        while (true) {
            try { return read() } catch (error: GitHttpError) {
                if (error.status != 404 && error.status != 409) throw error
                if (wait > 2000L) throw CreationError(CreationError.Reason.NOT_READY)
            }
            pause(wait)
            wait *= 2
        }
    }
}

// Unindexed nonempty legacy snapshots are readable. Before any remote deletion can reach
// a known local note, the backup's index must agree with the complete set of note files.
internal fun verifyBackupIndex(previous: Set<String>, remote: Set<String>, allowEmpty: Boolean,
    version: String?, count: Int?, singleCommit: Boolean) {
    require(allowEmpty || remote.isNotEmpty()) { "No restorable notes" }
    if (singleCommit || remote.isEmpty() || !remote.containsAll(previous)) {
        require(version == "3.0" && count == remote.size) {
            "Incomplete backup. Check the repository before syncing."
        }
    }
}

private fun checkActive() { check(!Thread.currentThread().isInterrupted) { "Cancelled" } }

private fun InputStream.body(size: Int): ByteArray {
    require(size <= MAX_BODY) { "Backup file too large" }
    if (size < 0) return ByteArrayOutputStream().use { copyLimited(it, MAX_BODY.toLong()); it.toByteArray() }
    val result = ByteArray(size)
    java.io.DataInputStream(this).readFully(result)
    return result
}

internal class GitApi(private val token: String) {
    // This is a read-only hint. Never trust it for a write, or if local changes are pending.
    fun unchanged(repo: String, head: String, p: android.content.SharedPreferences): Boolean {
        require(validGitCredential(token))
        val base = repoName(repo)
        val tag = if (p.getString("validatorHead", null) == head) p.getString("validator", null) else null
        val c = URL("https://api.github.com/repos/$base/commits?per_page=1").openConnection() as HttpURLConnection
        try {
            c.instanceFollowRedirects = false
            c.connectTimeout = 10000
            c.readTimeout = 15000
            c.useCaches = false
            c.setRequestProperty("Authorization", "Bearer $token")
            c.setRequestProperty("Accept", "application/vnd.github+json")
            c.setRequestProperty("User-Agent", "Teum-Android")
            if (tag != null) c.setRequestProperty("If-None-Match", tag)
            if (c.responseCode == 304) return tag != null
            check(c.responseCode == 200) { "GitHub HTTP ${c.responseCode}" }
            val body = c.inputStream.use { it.body(c.contentLength) }
            if (JSONArray(String(body, Charsets.UTF_8)).getJSONObject(0).sha() != head) return false
            val next = c.getHeaderField("ETag")
            if (next != tag && p.getString("repo", null) == repo) {
                p.edit().putString("validator", next).putString("validatorHead", head).apply()
            }
            return true
        } finally { c.disconnect() }
    }

    private fun request(path: String, method: String = "GET", json: JSONObject? = null, blob: ByteArray? = null, raw: Boolean = false): ByteArray {
        checkActive()
        require(validGitCredential(token)) { "Invalid GitHub token" }
        val c = URL("https://api.github.com/$path").openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15000
            c.readTimeout = 120000
            c.instanceFollowRedirects = false
            c.requestMethod = method
            c.setRequestProperty("Authorization", "Bearer $token")
            c.setRequestProperty("Accept", if (raw) "application/vnd.github.raw+json" else "application/vnd.github+json")
            c.setRequestProperty("User-Agent", "Teum-Android")
            if (json != null || blob != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                if (blob == null) {
                    val bytes = requireNotNull(json).bytes()
                    c.setFixedLengthStreamingMode(bytes.size)
                    c.outputStream.use { it.write(bytes) }
                } else {
                    val prefix = "{\"encoding\":\"base64\",\"content\":\"".toByteArray()
                    val suffix = "\"}".toByteArray()
                    c.setFixedLengthStreamingMode(prefix.size + ((blob.size + 2) / 3) * 4 + suffix.size)
                    c.outputStream.buffered().use { out ->
                        out.write(prefix)
                        Base64OutputStream(out, Base64.NO_WRAP or Base64.NO_CLOSE).use { it.write(blob) }
                        out.write(suffix)
                    }
                }
            }
            if (method == "PATCH" && c.responseCode in listOf(409, 422)) throw ChangedHead()
            if (c.responseCode !in 200..299) {
                val limited = c.responseCode == 403 &&
                    (c.getHeaderField("X-RateLimit-Remaining") == "0" || c.getHeaderField("Retry-After") != null)
                throw GitHttpError(if (limited) 429 else c.responseCode)
            }
            return c.inputStream.use { it.body(c.contentLength) }
        } finally { c.disconnect() }
    }

    fun get(path: String) = request(path).json()
    fun post(path: String, json: JSONObject) = request(path, "POST", json).json()
    fun push(path: String, commit: String) { request(path, "PATCH", obj("sha" to commit, "force" to false)) }
    fun blob(base: String, bytes: ByteArray) = request("$base/git/blobs", "POST", blob = bytes).json().sha()
    fun fetch(base: String, sha: String): ByteArray {
        require(shaPattern.matches(sha))
        return request("$base/git/blobs/$sha", raw = true)
    }
    fun discover(source: String = ""): GitBackups {
        val account = GitBackups(get("user").getString("login"))
        fun marked(name: String): Boolean {
            // A candidate only. Envelope.verify must decrypt the marker before any local or remote change.
            return try {
                get("repos/$name/contents/$MARKER").optString("type") == "file"
            } catch (e: GitHttpError) {
                if (e.status != 404) throw e
                false
            }
        }
        if (source.isNotBlank()) {
            val name = ownedBackupName(account.login, source)
            val info = get("repos/$name")
            val full = repoName(info.getString("full_name"))
            require(full.equals(name, true) && info.getBoolean("private"))
            account.consider(full, true, ::marked)
            check(account.unverified == 0) { "Check the private backup repository and Contents permission." }
            return account
        }
        var page = 1
        while (true) {
            val data = request("user/repos?visibility=private&affiliation=owner&sort=updated&per_page=100&page=$page")
            val repos = JSONArray(String(data, Charsets.UTF_8))
            for (r in repos.objects()) {
                account.consider(r.getString("full_name"), r.getBoolean("private"), ::marked)
            }
            if (repos.length() < 100) break
            page++
        }
        return account
    }
}

private fun JSONObject.createdRepo() = CreatedRepo(repoName(getString("full_name")), getLong("id"),
    getJSONObject("owner").getLong("id"), getBoolean("private"))

private class Revision(val api: GitApi, val repo: String) {
    val base = "repos/${repoName(repo)}"
    private val info = api.get(base)
    val branch = info.getString("default_branch").also {
        require(info.getString("full_name").equals(repo, true) && info.getBoolean("private") && it.matches(Regex("[A-Za-z0-9_.-]+"))) { "Private backup repository required" }
    }
    val identity = info.getLong("id")
    private fun currentHead() = api.get("$base/git/ref/heads/$branch").getJSONObject("object").sha()
    val head = currentHead()
    private val tree by lazy { api.get("$base/git/commits/$head").getJSONObject("tree").sha() }
    val files: Map<String, String> by lazy {
        val response = api.get("$base/git/trees/$tree?recursive=1")
        check(!response.getBoolean("truncated")) { "Incomplete Git tree" }
        val entries = mutableMapOf<String, String>()
        for (entry in response.getJSONArray("tree").objects()) {
            if (entry.getString("type") == "tree") continue
            require(entry.getString("type") == "blob" && entries.put(entry.getString("path"), entry.sha()) == null) {
                "Invalid or duplicate Git tree entry"
            }
        }
        entries
    }
    fun verifyHead() { if (currentHead() != head) throw ChangedHead() }
    fun bytes(path: String) = api.fetch(base, files[path] ?: error("Missing backup file: $path"))

    fun commit(diff: JSONArray, beforePush: () -> Unit): String {
        val next = api.post("$base/git/trees", obj("base_tree" to tree, "tree" to diff)).sha()
        val commit = api.post("$base/git/commits", obj("tree" to next, "message" to "Teum backup",
            "parents" to JSONArray().put(head))).sha()
        beforePush()
        api.push("$base/git/refs/heads/$branch", commit)
        return commit
    }
}

private class Envelope(seed: String) {
    private val key = Base64.decode(Core.call("backup.derive", "seed" to seed).getString("key"), Base64.NO_WRAP)
    fun seal(data: ByteArray) = Native.crypt(true, key, data) ?: error("Backup encryption failed")
    fun open(data: ByteArray) = Native.crypt(false, key, data) ?: error("Invalid recovery words or damaged backup")
    fun clear() { key.fill(0) }
    fun verify(revision: Revision) {
        val marker = open(revision.bytes(MARKER)).json()
        val encryption = marker.getJSONObject("encryption")
        require(marker.getString("version") == "3.0" && encryption.getString("algorithm") == "AES-256-GCM"
            && encryption.getString("keyDerivation") == "BIP39") { "Unsupported backup" }
    }
}

private fun marker() = obj("version" to "3.0", "appVersion" to "1.0", "platform" to "Android", "createdAt" to iso(),
    "appIdentifierHash" to uuid().toByteArray().hash().take(16), "backupType" to "full",
    "encryption" to obj("algorithm" to "AES-256-GCM", "keyDerivation" to "BIP39", "seedVersion" to "1.0"))

// UUID dictionaries in the Swift JSON use alternating keys and values.
private fun JSONObject.overlays(): Map<String, String> {
    if (!has("textOverlays")) return emptyMap()
    val pairs = getJSONArray("textOverlays")
    require(pairs.length() % 2 == 0)
    return (0 until pairs.length() step 2).associate { i ->
        pairs.getString(i).canonicalId() to pairs.getString(i + 1)
    }
}

internal fun Note.syncPayload(): JSONObject {
    val voices = attachments.filter { it.audio }
    val row = exportJson(true)
    // Keep transcripts inside the encrypted note. The required iOS sidecar field stays empty.
    row.put("audioMetadata", JSONArray(voices.map { obj("id" to it.id, "transcription" to it.transcription) }))
    row.put("mediaMetadata", JSONArray(attachments.filterNot { it.audio }.map {
        obj("id" to it.id, "type" to it.kind, "duration" to it.duration, "mimeType" to it.mime,
            "createdAt" to syncDate(it.createdAt), "textOverlay" to it.textOverlay)
    }))
    return obj("version" to "2.0", "timestamp" to syncDate(date), "notes" to JSONArray().put(row),
        "ddays" to JSONArray(), "hasAudioContent" to voices.isNotEmpty(), "hasMediaContent" to (voices.size < attachments.size))
}

private class Publisher(private val ctx: Context, private val rev: Revision, private val crypto: Envelope, private val old: JSONObject) {
    val fingerprints = JSONObject()
    val blobs = JSONObject().apply { put(MARKER, rev.files[MARKER]) }
    private val diff = JSONArray()
    private val byHash = JSONObject()
    private val noteMap = JSONArray() // Swift UUID dictionaries encode alternating key/value pairs.
    private var count = 0
    private var totalBytes = 0L

    private fun enqueue(path: String, sha: Any) {
        diff.put(obj("path" to path, "type" to "blob", "mode" to "100644", "sha" to sha))
    }

    private fun put(path: String, data: ByteArray, secret: Boolean = true, hash: String = data.hash()) {
        if (fingerprints.has(path)) return
        fingerprints.put(path, hash)
        val sha = if (rev.files.containsKey(path) && old.optString(path) == hash) rev.files.getValue(path)
            else rev.api.blob(rev.base, if (secret) crypto.seal(data) else data).also { enqueue(path, it) }
        blobs.put(path, sha)
    }

    fun publish(notes: List<Note>, beforePush: () -> Unit): String {
        if (!rev.files.containsKey(MARKER)) put(MARKER, marker().bytes())
        // Preserve only overlays already present in this repository's public metadata.
        // New annotations are carried exclusively inside the encrypted note.
        val previous = if (rev.files.containsKey(MANIFEST)) rev.bytes(MANIFEST).json().overlays() else emptyMap()
        val publicOverlays = linkedMapOf<String, String>()
        for (note in notes) {
            checkActive()
            put("notes/${note.date.ym()}/${note.id.lowercase(Locale.ROOT)}.enc", note.syncPayload().bytes())
            val media = JSONArray()
            for (item in note.attachments) {
                val file = Media.file(ctx, item)
                require(file.length() in 1..100_000_000L) { "Missing or oversized attachment: ${item.id}" }
                val bytes = file.readBytes()
                val hash = bytes.hash()
                if (item.audio) {
                    val dir = "audio/${item.createdAt.ym()}/${note.id}"
                    put("$dir/${item.fileName}", bytes, hash = hash)
                    // AudioRecordingBackup uses Foundation's reference epoch, not Unix time.
                    val meta = item.metadata(note, file.length()).put("createdAt", item.createdAt / 1000.0 - 978307200.0)
                        .put("transcription", "").put("sha256Hash", hash).apply { remove("textOverlay") }
                    put("$dir/${item.id}.json", meta.bytes(), false)
                } else {
                    val overlay = previous[item.id]
                    if (overlay != null && overlay == item.textOverlay) publicOverlays[item.id] = overlay
                    val path = byHash.optJSONObject(hash)?.getString("remotePath") ?: "media/${item.createdAt.ym()}/$hash.${file.extension}"
                    put(path, bytes, hash = hash)
                    val info = byHash.optJSONObject(hash) ?: obj("hash" to hash, "remotePath" to path,
                        "fileSize" to file.length(), "firstSeenDate" to iso())
                    info.put("referenceCount", info.optInt("referenceCount") + 1)
                    byHash.put(hash, info)
                    media.put(obj("attachmentId" to item.id, "version" to "original", "hash" to hash, "remotePath" to path,
                        "originalFileName" to item.fileName, "fileSize" to file.length()))
                    count++
                    totalBytes += file.length()
                }
            }
            if (media.length() > 0) noteMap.put(note.id).put(media)
        }
        val stats = obj("totalEntries" to count, "uniqueFiles" to byHash.length(),
            "duplicateReferences" to count - byHash.length(), "totalSize" to totalBytes)
        val overlays = JSONArray()
        publicOverlays.forEach { (id, text) -> overlays.put(id).put(text) }
        put(MANIFEST, obj("version" to "1.0.0", "createdAt" to iso(), "updatedAt" to iso(),
            "noteMediaMap" to noteMap, "hashMap" to byHash, "textOverlays" to overlays, "stats" to stats).bytes(), false)
        put("metadata.json", obj("version" to "3.0", "syncType" to "single_commit", "syncDate" to iso(), "noteCount" to notes.size).bytes(), false)
        // A missing note is authoritative only after a verified three-way merge.
        // Other clients can still refer to an older media blob. Never prune those implicitly.
        for (path in rev.files.keys) {
            if (path.startsWith("notes/") && path.endsWith(".enc") && old.has(path) && !fingerprints.has(path)) {
                enqueue(path, JSONObject.NULL)
            }
        }
        return rev.commit(diff, beforePush)
    }
}

private class Restore(private val rev: Revision, private val crypto: Envelope, private val stage: File,
    local: List<Note>, private val fileStore: SyncFiles, private val base: Map<String, String>,
    private val oldBlobs: JSONObject) {
    val blobs = JSONObject().apply { put(MARKER, rev.files[MARKER]) }
    private val localText = local.filter { it.visible && it.attachments.isEmpty() }.associateBy { it.id }
    private val localFiles = local.flatMap { it.attachments }.associateBy { it.id }
    val fingerprints = JSONObject()
    private val entries = mutableMapOf<String, JSONObject>()
    private var overlays = emptyMap<String, String>()
    private val recordings = rev.files.keys.filter { it.startsWith("audio/") && it.endsWith(".json") }
        .associateBy { it.split('/').takeLast(2).joinToString("/").lowercase(Locale.ROOT) }
    private val saved = mutableMapOf<String, Attachment>()

    fun read(allowEmpty: Boolean): List<Note> {
        crypto.verify(rev)
        if (rev.files.containsKey(MANIFEST)) {
            val manifest = rev.bytes(MANIFEST).json()
            require(manifest.getString("version") == "1.0.0") { "Unsupported media manifest" }
            overlays = manifest.overlays()
            val map = manifest.getJSONArray("noteMediaMap")
            require(map.length() % 2 == 0)
            for (i in 1 until map.length() step 2) {
                for (entry in map.getJSONArray(i).objects()) {
                    if (entry.getString("version") == "original") entries[entry.getString("attachmentId").canonicalId()] = entry
                }
            }
        }
        val paths = rev.files.keys.filter { it.startsWith("notes/") && it.endsWith(".enc") }
        require(paths.all { it.matches(Regex("notes/[0-9]{4}/[0-9]{2}/[^/]+\\.enc")) }) { "Unrecognized backup path" }
        require(paths.size <= 100000)
        val remoteIds = paths.mapTo(mutableSetOf()) { it.substringAfterLast('/').dropLast(4).canonicalId() }
        require(remoteIds.size == paths.size) { "Duplicate backup note" }
        val index = listOf("metadata.json", "manifest.json").firstOrNull { it in rev.files }
        val info = index?.let { rev.bytes(it).json() }
        verifyBackupIndex(base.keys, remoteIds, allowEmpty, info?.optString("version"),
            info?.optInt("noteCount", -1), info?.optString("syncType") == "single_commit")
        return paths.map { path ->
            val id = path.substringAfterLast('/').dropLast(4).canonicalId()
            blobs.put(path, rev.files.getValue(path))
            val local = localText[id]
            if (local != null && oldBlobs.optString(path) == rev.files.getValue(path)
                && local.syncDigest(fileStore::hash) == base[id]) {
                fingerprints.put(path, local.syncPayload().bytes().hash())
                return@map local
            }
            val payload = crypto.open(rev.bytes(path)).json()
            require(payload.getString("version") == "2.0" && (payload.optJSONArray("ddays")?.length() ?: 0) == 0)
            val row = payload.getJSONArray("notes").objects().single()
            val noteId = row.getString("id").canonicalId()
            require(noteId == id)
            decodeNote(row) { id, audio ->
                saved.getOrPut(id) { if (audio) audioItem(row, noteId, id) else imageItem(row, id) }
            }.also { note ->
                require(note.visible) { "Invalid backup note" }
                fingerprints.put(path, note.syncPayload().bytes().hash())
            }
        }
    }

    private fun fetch(id: String, path: String, hash: String?, size: Long): String {
        require(size in 1..100_000_000L && rev.files.containsKey(path)) { "Missing or invalid attachment" }
        val sha = rev.files.getValue(path)
        blobs.put(path, sha)
        val cached = localFiles[id]
        if (cached != null && !hash.isNullOrBlank() && oldBlobs.optString(path) == sha &&
            runCatching { fileStore.hash(cached).equals(hash, true) && fileStore.size(cached) == size }.getOrDefault(false)) {
            fingerprints.put(path, hash.lowercase(Locale.ROOT))
            return cached.fileName
        }
        val bytes = crypto.open(rev.bytes(path))
        require(bytes.size.toLong() == size) { "Attachment size mismatch" }
        val actual = bytes.hash()
        fingerprints.put(path, actual)
        if (!hash.isNullOrEmpty()) require(hash.equals(actual, true)) { "Attachment hash mismatch" }
        val ext = path.substringAfterLast('.').lowercase(Locale.ROOT)
        require(ext.matches(Regex("[a-z0-9]{1,8}")))
        val name = "${uuid()}.$ext"
        File(stage, name).writeBytes(bytes)
        return name
    }

    private fun audioItem(row: JSONObject, noteId: String, id: String): Attachment {
        val path = recordings["$noteId/$id.json".lowercase(Locale.ROOT)] ?: error("Missing audio metadata")
        val meta = rev.bytes(path).json()
        require(meta.getString("noteId").canonicalId() == noteId && meta.getString("id").canonicalId() == id)
        val file = Media.leaf(meta.getString("fileName"))
        val name = fetch(id, path.substringBeforeLast('/') + "/" + file, meta.optString("sha256Hash"), meta.getLong("fileSize"))
        val text = row.optJSONArray("audioMetadata")?.objects()?.find { it.optString("id").equals(id, true) }
            ?.optString("transcription")?.takeIf { it.isNotBlank() } ?: meta.optString("transcription").takeIf { it.isNotBlank() }
        return Attachment(id, "audio", name, meta.getDouble("duration"), text, meta.optString("mimeType", "audio/mp4"),
            ((meta.getDouble("createdAt") + 978307200.0) * 1000).toLong())
    }

    private fun imageItem(row: JSONObject, id: String): Attachment {
        val entry = entries[id] ?: error("Missing media metadata")
        val path = entry.getString("remotePath")
        require(path.startsWith("media/"))
        val name = fetch(id, path, entry.getString("hash"), entry.getLong("fileSize"))
        val ext = name.substringAfterLast('.')
        val video = ext in setOf("mp4", "m4v", "mov", "webm")
        val meta = row.optJSONArray("mediaMetadata")?.objects()?.find { it.optString("id").equals(id, true) }
        val kind = meta?.optString("type")?.takeIf { it == "image" || it == "video" } ?: if (video) "video" else "image"
        val stamp = meta?.optString("createdAt")?.takeIf { it.isNotBlank() }?.noteTime() ?: runCatching {
            java.time.YearMonth.parse(path.substring(6, 13), DateTimeFormatter.ofPattern("uuuu/MM", Locale.ROOT))
                .atDay(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
        }.getOrElse { row.getString("date").noteTime() }
        return Attachment(id, kind, name, duration = meta?.optDouble("duration", 0.0) ?: 0.0,
            mime = meta?.optString("mimeType") ?: "$kind/${if (ext == "jpg") "jpeg" else ext}", createdAt = stamp,
            textOverlay = meta?.optString("textOverlay")?.takeUnless { meta.isNull("textOverlay") } ?: overlays[id])
    }
}

internal object GitBackup {
    private val creation = BackupCreation()
    private fun prefs(c: Context) = c.getSharedPreferences("teum-sync", Context.MODE_PRIVATE)

    @Synchronized fun connect(c: Context, token: String, seed: String, source: String?, expectedOwner: String? = null) {
        val p = prefs(c)
        check(!p.contains("repo")) { "Disconnect the existing repository first" }
        val api = GitApi(token)
        val crypto = Envelope(seed)
        try {
            val owner = api.get("user").getString("login")
            require(expectedOwner == null || owner.equals(expectedOwner, true))
            val revision = if (source != null) Revision(api, ownedBackupName(owner, source)) else creation.open(owner,
                post = { api.post("user/repos", obj("name" to "mono-backup-" + uuid().take(6).lowercase(Locale.ROOT),
                    "private" to true, "auto_init" to true)).createdRepo() },
                state = { api.get("repos/$it").createdRepo() },
                load = { Revision(api, it) },
                marked = { MARKER in it.files })
            val repo = revision.repo
            require(owner.equals(repo.substringBefore('/'), true)) {
                "The backup must belong to the authenticated account"
            }
            try {
                runSync(c, revision, crypto, automatic = false, restore = false, creating = source == null) { pending ->
                    // No credentials or active sync jobs before the selected tree and every attachment validate.
                    val vault = Vault(c)
                    vault.save("github", obj("token" to token, "seed" to seed).toString())
                    if (!p.edit().clear().putString("repo", repo).putLong("identity", revision.identity)
                        .putBoolean("auto", true).putString("initialHead", if (source == null) revision.head else null)
                        .putString("pending", pending).commit()) {
                        p.edit().clear().apply()
                        vault.remove("github")
                        error("Could not save GitHub settings")
                    }
                }
            } catch (error: Exception) {
                if (p.contains("repo")) p.edit().putBoolean("error", true).apply()
                throw error
            } finally {
                if (p.contains("repo")) {
                    creation.clear()
                    Transfer.schedule(c)
                }
            }
        } finally { crypto.clear() }
    }

    /** Replace only the GitHub credential after verifying the existing backup and owner.
     * The local seed, repository selection and sync baseline stay untouched. */
    @Synchronized fun replaceToken(c: Context, token: String) {
        require(validGitCredential(token)) { "Invalid GitHub token" }
        val p = prefs(c)
        val repo = requireNotNull(p.getString("repo", null)) { "No connected backup" }
        val expectedOwner = repo.substringBefore('/')
        require(expectedOwner.isNotBlank() && repo.substringAfter('/').isNotBlank())
        val stored = JSONObject(requireNotNull(Vault(c).load("github")) { "Missing GitHub credentials" })
        val seed = stored.getString("seed")
        val api = GitApi(token)
        val owner = api.get("user").getString("login")
        require(owner.equals(expectedOwner, true)) { "The token belongs to another account" }
        val info = api.get("repos/${repoName(repo)}")
        require(info.getString("full_name").equals(repo, true) && info.getBoolean("private")) {
            "Private backup repository required"
        }
        require(info.optJSONObject("permissions")?.optBoolean("push") == true) {
            "Contents write access required"
        }
        val expectedIdentity = p.getLong("identity", -1L)
        val revision = Revision(api, repo)
        require(expectedIdentity < 0L || revision.identity == expectedIdentity) {
            "Repository identity changed"
        }
        val crypto = Envelope(seed)
        try {
            crypto.verify(revision)
            Vault(c).save("github", obj("token" to token, "seed" to seed).toString())
        } finally { crypto.clear() }
    }

    private fun baseline(c: Context): Map<String, String>? {
        val text = prefs(c).getString("baseline", null) ?: return null
        val json = JSONObject(text)
        val digest = Regex("[a-f0-9]{64}")
        return json.keys().asSequence().associate { id ->
            id.canonicalId() to json.getString(id).also { require(digest.matches(it)) }
        }
    }

    private fun remember(c: Context, revision: Revision, head: String, files: JSONObject,
                         blobs: JSONObject, merged: Map<String, String>, pending: String?) {
        val p = prefs(c)
        val update = p.edit().putLong("identity", revision.identity).putString("head", head)
            .putString("baseline", JSONObject(merged).toString()).putString("files", files.toString())
            .putString("blobs", blobs.toString())
            .putLong("verified", System.currentTimeMillis())
            .putLong("last", System.currentTimeMillis()).remove("error").remove("initialHead")
        // A concurrent write after this snapshot must keep its own retry marker.
        synchronized(Transfer::class.java) {
            if (pending == p.getString("pending", null)) update.remove("pending")
            check(update.commit())
        }
    }

    private fun runSync(c: Context, revision: Revision, crypto: Envelope, automatic: Boolean, restore: Boolean,
        creating: Boolean = false, activate: ((String) -> Unit)? = null) {
        val p = prefs(c)
        val store = Store(c)
        var opening = activate != null
        fun ensureActive() {
            checkActive()
            if (opening) {
                check(!p.contains("repo") && !automatic && !restore)
                return
            }
            check(p.getString("repo", null) == revision.repo && (!automatic || p.getBoolean("auto", true)))
            check(p.getLong("identity", revision.identity) == revision.identity) { "Repository identity changed" }
        }
        ensureActive()
        val pending = if (opening) uuid() else p.getString("pending", null)
        val original = store.readAllStrict()
        val previous = if (opening) JSONObject() else JSONObject(p.getString("blobs", "{}")!!)
        val base = if (!opening && !restore && previous.optString(MARKER) == revision.files[MARKER]) baseline(c) else null
        val first = creating || (!opening && revision.head == p.getString("initialHead", null) && MARKER !in revision.files)
        if (first) {
            check(revision.files.keys.all { it == "README.md" }) { "Unexpected files in new backup repository" }
        }
        val unchanged = !restore && !first && base != null && revision.head == p.getString("head", null)
        staged(c) { stage ->
            val fileStore = SyncFiles(c, stage)
            val incoming: List<Note>
            val remote: Map<String, String>
            val oldFiles: JSONObject
            val currentBlobs: JSONObject
            when {
                first -> {
                    incoming = emptyList()
                    remote = emptyMap()
                    oldFiles = JSONObject()
                    currentBlobs = JSONObject()
                }
                unchanged -> {
                    crypto.verify(revision)
                    incoming = emptyList()
                    remote = requireNotNull(base)
                    oldFiles = JSONObject(requireNotNull(p.getString("files", null)))
                    currentBlobs = previous
                }
                else -> {
                    val download = Restore(revision, crypto, stage, original, fileStore, base.orEmpty(), previous)
                    incoming = download.read(allowEmpty = !restore)
                    remote = fileStore.index(incoming)
                    oldFiles = download.fingerprints
                    currentBlobs = download.blobs
                }
            }

            // Only the separately confirmed "replace all" command enters this branch.
            val outcome = if (restore) SyncMerge(incoming, false, 0) else {
                val local = fileStore.index(original)
                val plan = syncPlan(base.orEmpty(), local, remote)
                mergeVersions(original, incoming, base.orEmpty(), local, remote, plan)
            }
            val notes = outcome.notes
            val merged = fileStore.index(notes)
            ensureActive()
            if (opening || notes != original) revision.verifyHead()
            if (activate != null) {
                check(store.readAllStrict() == original) { "Local notes changed during setup" }
                activate(requireNotNull(pending))
                opening = false
                ensureActive()
            }
            if (notes != original) {
                install(c, original, notes, stage, sync = true)
                p.edit().putString("revision", uuid()).putInt("conflicts", outcome.conflicts).apply()
            }
            if (outcome.publish || first) {
                // Do not advance the shared baseline until the non-forced ref update succeeds.
                val publisher = Publisher(c, revision, crypto, oldFiles)
                val commit = publisher.publish(notes.filter { it.visible }) {
                    ensureActive()
                    check(store.readAllStrict().associateBy { it.id } == notes.associateBy { it.id }) {
                        "Local data changed. Retrying."
                    }
                }
                remember(c, revision, commit, publisher.fingerprints, publisher.blobs, merged, pending)
            } else {
                check(merged == remote)
                remember(c, revision, revision.head, oldFiles, currentBlobs, merged, pending)
            }
        }
    }

    @Synchronized fun upload(c: Context, automatic: Boolean = false, restore: Boolean = false) {
        check(!automatic || !restore)
        val p = prefs(c)
        val repo = p.getString("repo", null) ?: return
        if (automatic && !p.getBoolean("auto", true)) return
        try {
            val credentials = JSONObject(requireNotNull(Vault(c).load("github")))
            val api = GitApi(credentials.getString("token"))
            val knownHead = p.getString("head", null)
            val idle = automatic && !restore && !p.contains("pending") && !p.contains("error") &&
                p.contains("baseline") && p.contains("blobs") && p.contains("identity")
            if (idle && knownHead != null && System.currentTimeMillis() - p.getLong("verified", 0L) in 0L..299999L &&
                api.unchanged(repo, knownHead, p)) return
            for (attempt in 0..1) {
                val revision = Revision(api, repo)
                if (automatic && !p.contains("pending") && !p.contains("error") && p.contains("baseline") && p.contains("blobs")
                    && p.getLong("identity", -1) == revision.identity && p.getString("head", null) == revision.head) {
                    p.edit().putLong("verified", System.currentTimeMillis()).apply()
                    return
                }
                val crypto = Envelope(credentials.getString("seed"))
                try {
                    runSync(c, revision, crypto, automatic, restore)
                    return
                } catch (moved: ChangedHead) {
                    if (attempt > 0 || restore) throw moved
                } finally { crypto.clear() }
            }
        } catch (error: Exception) {
            if (p.getString("repo", null) == repo && (!automatic || p.getBoolean("auto", true))) {
                p.edit().putBoolean("error", true).apply()
            }
            throw error
        }
    }

    @Synchronized fun disconnect(c: Context) {
        Transfer.cancel(c)
        creation.clear()
        prefs(c).edit().clear().commit()
        Vault(c).remove("github")
    }
}
