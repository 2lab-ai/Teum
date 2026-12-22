package ai.twolab.teum

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.time.ZoneId

// Run on a host JVM with the same classpath as PlatformProbe.
fun main(args: Array<String>) {
    testBackupValidation()
    testBackupCreation()
    if (args.singleOrNull() == "--github-only") return
    testSync()
    val csv = "Date,Time,Text,Character Count,Audio Count,Media Count\r\n" +
        "\"2026-01-02\",\"00:00:01\",\"가, \"\"나\"\"\n다\",8,0,0\r\n" +
        "\"2026-01-02\",\"12:30:22\",\"# test\",6,0,0"
    val rows = readCsv(csv)
    check(rows.size == 2)
    check(rows.first().text == "가, \"나\"\n다")
    check(rows.last().text == "# test")
    check(rows.first().date == LocalDate.of(2026,1,2).atTime(0,0,1).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli())
    check(runCatching { readCsv(csv.dropLast(6) + "\"") }.isFailure)

    val stamp = 1780000000000L
    check(syncDate(stamp).endsWith(".000Z"))
    check(syncDate(stamp + 123).noteTime() == stamp + 123)
    val md = "# Teum\n\n## Notes\n\n### ${syncDate(stamp)}\n\n한글\n둘\n\n---\n\n" +
        "### ${syncDate(stamp + 3)}\n\nother\n\n---\n\n"
    check(readMarkdown(md).map { it.text } == listOf("한글\n둘", "other"))

    val legacy = readMarkdown("# Mono Notes Export\n\n## Notes\n\n### 2026년 8월 4일\n\n하나\n\n---\n\n### August 5, 2026\n\ntwo\n\n---\n\n")
    check(legacy.map { it.day } == listOf(LocalDate.of(2026,8,4), LocalDate.of(2026,8,5)))
    check(legacy.map { it.text } == listOf("하나", "two"))
    check(readMarkdown(md.replace("한글", "### 2026-12-18")).size == 2)
    val old = Note(text = "local")
    val incoming = old.copy(text = "incoming")
    fun combine(i: Int, preserve: Boolean = true, include: Boolean = true, item: Note = incoming) =
        combineNotes(listOf(old), listOf(item), ImportOptions(i, preserve, include, true), 0)
    check(combine(0).skipped == 1 && combine(0).notes.single() == old)
    check(combine(1).updated == 1 && combine(1).notes.single() == incoming)
    check(combine(2).notes.map { it.id }.distinct().size == 2)
    check(combine(3).notes.single().text == "local\n\n---\n\nincoming")
    check(combine(0, preserve = false).added == 1)
    check(combine(1, include = false, item = incoming.copy(deletedAt = stamp)).skipped == 1)
    check(combine(1, item = incoming.copy(deletedAt = stamp)).notes.single().deletedAt == null)

    for (bad in listOf("../leak", "/data", "x\\..\\a", ".", "..", "\u0000", "")) {
        check(runCatching { Media.leaf(bad) }.isFailure)
    }
    check(Media.leaf("photo.jpg") == "photo.jpg")
    val empty = combine(1, item = incoming.copy(text = "  "))
    check(empty.notes.single() == old && empty.skipped == 1)
    checkTransferSize(100_000_000L)
    check(runCatching { checkTransferSize(100_000_001L) }.isFailure)
    val out = ByteArrayOutputStream()
    check(ByteArrayInputStream(ByteArray(77)).copyLimited(out, 77) == 77L)
    check(runCatching { ByteArrayInputStream(ByteArray(78)).copyLimited(out, 77) }.isFailure)
    check(out.size() == 77)
    val tmp = java.io.File.createTempFile("teum-media", ".jpg")
    val zip = args.firstOrNull()?.let { java.io.File(it) } ?: java.io.File.createTempFile("teum-test", ".zip")
    try {
        val photo = "33445566-0022-4321-88AB-001122334455"
        val note = "ABCDEF00-1234-4321-88AB-001122334455"
        val stampText = "2026-12-17T06:00:00Z"
        val name = "${photo}_original.jpg"
        val source = args.getOrNull(1)?.let { java.io.File(it).readBytes() } ?: byteArrayOf(1, 22, 13)
        tmp.writeBytes(source)
        val data = """{"exportDate":"$stampText","exportSource":"Mono","schemaVersion":"2.0","notes":[{"id":"$note","date":"$stampText","text":"안녕 Teum","charCount":7,"mediaAttachmentIds":["$photo"]}],"mediaMetadata":[{"id":"$photo","noteId":"$note","fileName":"$name","mimeType":"image/jpeg","fileSize":${source.size},"createdAt":"$stampText","type":"image"}]}""".toByteArray()
        zip.outputStream().use { writeTeumZip(it, data, mapOf("media/$name" to tmp)) }
        val raw = java.nio.ByteBuffer.wrap(zip.readBytes()).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        var offset = 0
        for (len in listOf(data.size, source.size)) {
            check(raw.getInt(offset) == 0x04034b50)
            check(raw.getShort(offset + 6).toInt() and 8 == 0)
            check(raw.getShort(offset + 8).toInt() == 0)
            check(raw.getInt(offset + 18) == len && raw.getInt(offset + 22) == len)
            offset += 30 + raw.getShort(offset + 26) + raw.getShort(offset + 28) + len
        }
        java.util.zip.ZipFile(zip).use { z ->
            check(z.getInputStream(z.getEntry("notes.json")).readBytes().contentEquals(data))
            check(z.getInputStream(z.getEntry("media/$name")).readBytes().contentEquals(source))
        }
    } finally { tmp.delete(); if (args.isEmpty()) zip.delete() }
    println("TransferProbe OK · CSV, Markdown, millisecond timestamps, 4 duplicate modes, trash, names, size limit, ZIP headers and bytes")
}

// The host SDK's org.json classes are stubs. This fixture contains only UUID and digest fields.
private fun bridgePlan(base: Map<String, String>, local: Map<String, String>, remote: Map<String, String>): List<SyncAction> {
    fun index(map: Map<String, String>) = map.entries.joinToString(",", "{", "}") {
        require(it.key.canonicalId() == it.key && it.value.matches(Regex("[a-f0-9]{64}")))
        "\\\"${it.key}\\\":\\\"${it.value}\\\""
    }
    val request = """{"op":"sync.plan","base":"${index(base)}","local":"${index(local)}","remote":"${index(remote)}"}"""
    val response = String(Native.invoke(request.toByteArray()), Charsets.UTF_8)
    check("\"actions\"" in response) { response }
    return Regex("\\{[^{}]+}").findAll(response).map { match ->
        fun value(key: String) = Regex("\"$key\":\"([^\"]+)\"").find(match.value)?.groupValues?.get(1)
        SyncAction(requireNotNull(value("id")), requireNotNull(value("kind")), value("copy"))
    }.toList()
}

private fun testBackupValidation() {
    val expected = "user/mono-backup-2026"
    for (input in listOf("mono-backup-2026", expected, "https://github.com/$expected/",
        " https://github.com/$expected.git ")) check(ownedBackupName("user", input) == expected)
    for (invalid in listOf("", "user/notes", "other/mono-backup-2026", "$expected?query",
        "$expected/../private", "https://example.org/$expected", "https://github.com@host/$expected"))
        check(runCatching { ownedBackupName("user", invalid) }.isFailure)

    // Synthetic metadata only. Discovery must leave creation an explicit, separate choice.
    val account = GitBackups("user")
    check(account.options == listOf(null))
    account.consider("other/mono-backup-x", true) { error("unexpected foreign lookup") }
    account.consider("user/mono-backup-public", false) { error("unexpected public lookup") }
    account.consider("user/notes", true) { error("unexpected path lookup") }
    account.consider("USER/mono-backup-private", true) { false }
    check(account.options == listOf(null) && account.unverified == 1)
    account.consider(expected, true) { true }
    check(account.login == "user" && account.options == listOf(expected, null))
    account.consider(expected, true) { true }
    check(account.options == listOf(expected, null))
    check(runCatching { account.consider("user/mono-backup-checked", true) { error("network") } }.isFailure)
    check(account.options == listOf(expected, null))
    check(runCatching { GitBackups("bad/account") }.isFailure)
    check(validGitCredential("synthetic_only") && !validGitCredential("") &&
        !validGitCredential("line\nbreak") && !validGitCredential("x".repeat(1025)))
    check(GITHUB_SIGNUP_URL == "https://github.com/signup")
    check(GITHUB_TOKEN_URL == "https://github.com/settings/tokens/new?scopes=repo&description=Teum%20Backup")
    check(namedTokenUrl(GITHUB_TOKEN_URL, java.time.LocalDateTime.of(2026, 1, 2, 3, 4)) == GITHUB_TOKEN_URL + "%202026-01-02%200304")
    val single = java.net.URI(GITHUB_REPOSITORY_TOKEN_URL)
    check(single.host == "github.com" && single.path == "/settings/personal-access-tokens/new")
    check(single.rawQuery.split("&").filterNot { it.startsWith("name=") } == listOf("contents=write"))
    println("PASS GitHub onboarding, owner isolation, inaccessible marker, visible creation, credentials and official links")

    val prior = setOf("a", "b")
    val missing = setOf("a")
    verifyBackupIndex(emptySet(), prior, true, null, null, false)
    verifyBackupIndex(prior, missing, true, "3.0", 1, false)
    verifyBackupIndex(prior, emptySet(), true, "3.0", 0, true)
    check(runCatching { verifyBackupIndex(prior, missing, true, null, null, false) }.isFailure)
    check(runCatching { verifyBackupIndex(prior, missing, true, "3.0", 2, false) }.isFailure)
    check(runCatching { verifyBackupIndex(prior, prior, true, "3.0", 3, true) }.isFailure)
    check(runCatching { verifyBackupIndex(prior, emptySet(), true, null, null, false) }.isFailure)
    check(runCatching { verifyBackupIndex(prior, emptySet(), false, "3.0", 0, true) }.isFailure)
    println("PASS GitHub backup selection, owner and path checks, partial trees and empty restore guard")
}

// The transport needs org.json, which is a stub on the host. Drive the creation steps directly.
private class CreationFixture {
    val made = CreatedRepo("user/mono-backup-a1b2c3", 314, 17, true)
    var remote = made
    var denied: Int? = null
    var posts = 0
    var loads = 0
    var marked = false
    val failures = ArrayDeque<Int>()
    val waits = mutableListOf<Long>()
    val creation = BackupCreation { waits.add(it) }

    fun open(owner: String = "user") = creation.open(owner, {
        denied?.let { throw GitHttpError(it) }
        posts++
        made.copy(name = "$owner/mono-backup-a1b2c3")
    }, { remote.copy(name = if (remote.name == made.name) it else remote.name) }, { name ->
        loads++
        failures.removeFirstOrNull()?.let { throw GitHttpError(it) }
        name
    }, { marked })

    fun reason(owner: String = "user") = (runCatching { open(owner) }.exceptionOrNull() as? CreationError)?.reason
    fun status() = (runCatching { open() }.exceptionOrNull() as? GitHttpError)?.status
}

private fun testBackupCreation() {
    fun expect(label: String, actual: Any?, expected: Any?) = check(actual == expected) { "$label: $actual, expected $expected" }

    CreationFixture().apply {
        failures.addAll(listOf(404, 409))
        expect("first ref appears late", runCatching { open() }.getOrNull(), made.name)
        expect("POST count", posts, 1)
        expect("waits", waits, listOf(500L, 1000L))
    }
    CreationFixture().apply {
        failures.addAll(listOf(409, 404, 404, 404))
        expect("still not ready", reason(), CreationError.Reason.NOT_READY)
        expect("bounded waits", waits, listOf(500L, 1000L, 2000L))
        expect("retry opens the same repository", runCatching { open() }.getOrNull(), made.name)
        expect("POST count after a retry", posts, 1)
    }
    CreationFixture().apply {
        for (status in listOf(401, 403, 500)) {
            failures.add(status)
            expect("only 404 and 409 wait", status(), status)
        }
        expect("no waits", waits, emptyList<Long>())
        open()
        expect("POST count after failed reads", posts, 1)
    }
    for (changed in with(CreationFixture()) { listOf(made.copy(id = 987), made.copy(owner = 19), made.copy(isPrivate = false),
        made.copy(name = "user/mono-backup-other")) }) CreationFixture().apply {
        failures.add(500)
        status()
        val before = loads
        remote = changed
        expect("resumed repository changed", reason(), CreationError.Reason.CHANGED)
        expect("nothing is read from a changed repository", loads, before)
        expect("POST count for a changed repository", posts, 1)
        remote = made
        open()
        expect("a changed repository does not block a new backup", posts, 2)
    }
    CreationFixture().apply {
        marked = true
        expect("an existing backup is never replaced", reason(), CreationError.Reason.HAS_BACKUP)
        expect("POST count with a backup present", posts, 1)
        expect("marker is not retried", waits, emptyList<Long>())
        marked = false
        open()
        expect("an existing backup does not block a new one", posts, 2)
    }
    CreationFixture().apply {
        failures.addAll(List(8) { 404 })
        repeat(2) { expect("deleted during setup", reason(), CreationError.Reason.NOT_READY) }
        expect("POST count while it may still appear", posts, 1)
        open()
        expect("a missing repository does not block a new backup", posts, 2)
    }
    CreationFixture().apply {
        for (status in listOf(403, 404)) {
            denied = status
            expect("creation denied", reason(), CreationError.Reason.DENIED)
        }
        denied = 429
        expect("rate limit stays separate", status(), 429)
        denied = null
        open()
        open("other")
        expect("another account needs its own repository", posts, 2)
        creation.clear()
        open("other")
        expect("a cleared creation starts over", posts, 3)
    }
    println("PASS GitHub creation, late first ref, resumed repository, changed identity, existing marker and denied token")
}

private fun testSync() {
    val photo = Attachment(kind = "image", fileName = "local.jpg", textOverlay = "시작")
    val voice = Attachment(kind = "audio", fileName = "local.m4a", transcription = "음성")
    val shared = Note(text = "양쪽", attachments = listOf(photo, voice))
    val localOnly = Note(text = "이 기기에서만 작성")
    val remoteOnly = Note(text = "다른 기기에서만 작성")
    val deleted = Note(text = "휴지통", deletedAt = 10L)
    val renamed = shared.copy(attachments = listOf(voice.copy(fileName = "remote.m4a"), photo.copy(fileName = "remote.jpg")))
    fun snapshot(notes: List<Note>) = notes.filter { it.visible }.associate { it.id to it.syncDigest { item -> item.kind } }
    fun reconcile(base: List<Note>, local: List<Note>, remote: List<Note>): SyncMerge {
        val a = snapshot(base)
        val b = snapshot(local)
        val c = snapshot(remote)
        return mergeVersions(local, remote, a, b, c, bridgePlan(a, b, c), now = 99L)
    }
    check(snapshot(listOf(shared)) == snapshot(listOf(renamed)))
    check(shared.syncDigest { "original" } != shared.syncDigest { "different" })
    val notes = listOf(shared, localOnly, deleted)
    val first = reconcile(emptyList(), notes, listOf(renamed, remoteOnly))
    check(first.publish && first.conflicts == 0 && first.notes.toSet() == (notes + remoteOnly).toSet())
    val after = reconcile(first.notes, first.notes, first.notes.filter { it.visible })
    check(!after.publish && after.notes == first.notes)

    val localEdit = shared.copy(text = "local")
    val remoteEdit = renamed.copy(text = "remote")
    val base = listOf(shared)
    fun conflict() = reconcile(base, listOf(localEdit), listOf(remoteEdit))
    val both = conflict()
    check(both.publish && both.conflicts == 1 && both == conflict() && both.notes.size == 2)
    check(both.notes.single { it.id == shared.id } == remoteEdit)
    val fork = both.notes.single { it.id != shared.id }
    check(fork.text == localEdit.text && fork.attachments.size == 2)
    check(fork.attachments.map { it.fileName } == localEdit.attachments.map { it.fileName })
    check(fork.attachments.map { it.id }.intersect(shared.attachments.map { it.id }.toSet()).isEmpty())
    check(fork.attachments.first().textOverlay == photo.textOverlay && fork.attachments.last().transcription == voice.transcription)
    val retry = reconcile(base, both.notes, listOf(remoteEdit))
    check(retry.publish && retry.conflicts == 0 && retry.notes == both.notes)

    val trashed = shared.copy(deletedAt = 99L)
    check(reconcile(base, base, emptyList()).notes.single() == trashed)
    check(reconcile(base, listOf(trashed), base).let { it.publish && it.notes.single() == trashed })
    check(reconcile(base, listOf(localEdit), emptyList()).let { it.publish && it.notes.single() == localEdit })
    check(reconcile(base, listOf(trashed), listOf(remoteEdit)).let {
        !it.publish && it.notes.single { n -> n.visible } == remoteEdit &&
            it.notes.single { n -> !n.visible }.text == shared.text
    })
    check(reconcile(base, base, listOf(remoteEdit)).let { !it.publish && it.notes.single() == remoteEdit })
    check(reconcile(base, listOf(localEdit), base).let { it.publish && it.notes.single() == localEdit })
    check(reconcile(base, emptyList(), emptyList()).let { !it.publish && it.notes.isEmpty() })
    check(runCatching {
        mergeVersions(base, emptyList(), emptyMap(), snapshot(base), emptyMap(), listOf(SyncAction(shared.id, "trash")))
    }.isFailure)
    println("PASS Rust/JNI sync: first link union, no-op, pull, push, attachment conflicts, retry, trash and simultaneous edits")
}
