package ai.twolab.teum

import android.app.Activity
import android.app.AlertDialog
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.util.Base64
import android.widget.*
import org.json.JSONArray
import java.io.File
import java.security.KeyStore
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import kotlin.concurrent.thread

internal class Vault(context: Context) {
    private val prefs = context.getSharedPreferences("teum-keys", Context.MODE_PRIVATE)
    private val alias = "ai.twolab.teum.credentials"

    private fun key(): SecretKey = synchronized(Vault::class.java) {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey) ?: KeyGenerator.getInstance("AES", "AndroidKeyStore").run {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
            generateKey()
        }
    }
    fun save(name: String, value: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(name.toByteArray())
        val payload = cipher.iv + cipher.doFinal(value.toByteArray())
        check(prefs.edit().putString(name, Base64.encodeToString(payload, Base64.NO_WRAP)).commit())
    }
    fun load(name: String): String? {
        val raw = Base64.decode(prefs.getString(name, null) ?: return null, Base64.NO_WRAP)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, raw, 0, 12))
        cipher.updateAAD(name.toByteArray())
        return String(cipher.doFinal(raw, 12, raw.size - 12), Charsets.UTF_8)
    }
    fun remove(name: String) { prefs.edit().remove(name).apply() }
}

internal fun <T> staged(context: Context, task: (File) -> T): T {
    val stage = File(context.cacheDir, "restore-${uuid()}")
    check(stage.mkdir())
    return try { task(stage) } finally { stage.deleteRecursively() }
}

// Write a recovery copy before changing the database. Added files always have fresh names.
internal fun install(context: Context, original: List<Note>, notes: List<Note>, stage: File, sync: Boolean = false) {
    require(notes.isNotEmpty() && notes.distinctBy { it.id }.size == notes.size)
    val store = Store(context)
    val backup = AtomicFile(File(context.filesDir, if (sync) "before-sync.json" else "before-import.json"))
    val out = backup.startWrite()
    try {
        out.write(JSONArray(original.map { it.json() }).toString().toByteArray())
        backup.finishWrite(out)
    } catch (failure: Throwable) {
        backup.failWrite(out)
        throw failure
    }
    val added = mutableListOf<File>()
    try {
        for (item in notes.flatMap { it.attachments }.distinctBy { it.fileName }) {
            val source = File(stage, Media.leaf(item.fileName))
            if (!source.exists()) continue
            val dest = Media.file(context, item)
            check(!dest.exists() && source.renameTo(dest))
            added.add(dest)
        }
        check(store.replaceAll(notes, original)) { "Local data changed. Please retry." }
    } catch (failure: Throwable) {
        added.forEach { it.delete() }
        throw failure
    }
}

class Transfer(private val a: Activity, private val refresh: () -> Unit) {
    companion object {
        private const val EXPORT = 7751
        private const val IMPORT = 7752
        private const val JOB = 7753
        private const val POLL = 7754
        fun changed(context: Context) {
            val p = context.getSharedPreferences("teum-sync", Context.MODE_PRIVATE)
            synchronized(Transfer::class.java) {
                if (!p.contains("repo")) return
                p.edit().putString("pending", uuid()).apply()
            }
            schedule(context)
        }
        internal fun schedule(context: Context) {
            val p = context.getSharedPreferences("teum-sync", Context.MODE_PRIVATE)
            if (!p.contains("repo") || !p.getBoolean("auto", true)) return
            val scheduler = context.getSystemService(JobScheduler::class.java) ?: return
            fun job(id: Int) = JobInfo.Builder(id, ComponentName(context, TransferJob::class.java))
                .setPersisted(true).setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .setBackoffCriteria(60000, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            if (scheduler.getPendingJob(POLL) == null) {
                scheduler.schedule(job(POLL).setPeriodic(15 * 60_000L).build())
            }
            if (p.contains("pending") && scheduler.getPendingJob(JOB) == null) {
                scheduler.schedule(job(JOB).setMinimumLatency(15000).build())
            }
        }
        internal fun cancel(context: Context) {
            context.getSystemService(JobScheduler::class.java)?.apply {
                cancel(JOB)
                cancel(POLL)
            }
        }
    }
    private val pairing = Pairing(a, refresh)
    private val watch = TransferWatch(a, refresh)
    fun foreground() = watch.start()
    fun background() = watch.stop()
    private val store = Store(a)
    private fun t(ko: String, en: String) = a.ioText(ko, en)
    private var exportTask: Pair<String, FileExport>? = null
    private var importOptions: ImportOptions? = null

    fun export() {
        runCatching { store.readAllStrict() }.onSuccess { export(it, true) }.onFailure {
            a.ioToast(t("메모를 읽을 수 없습니다.", "Could not read notes."))
        }
    }
    fun export(notes: List<Note>) = export(notes, false)

    private fun export(notes: List<Note>, all: Boolean) {
        val formats = listOf("zip", "json", "csv", "md", "pdf")
        val types = listOf("application/zip", "application/json", "text/csv", "text/markdown", "application/pdf")
        val stats = CheckBox(a).apply { text = t("통계 포함", "Include statistics"); isChecked = true }
        val picker = Spinner(a).apply {
            adapter = ArrayAdapter(a, android.R.layout.simple_spinner_dropdown_item, listOf(
                t("ZIP · 녹음 및 사진 포함", "ZIP · with attachments"), "JSON", "CSV", "Markdown", "PDF"))
            onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
                override fun onNothingSelected(view: AdapterView<*>?) {}
                override fun onItemSelected(view: AdapterView<*>?, row: android.view.View?, pos: Int, id: Long) {
                    stats.isEnabled = pos != 2
                }
            }
        }
        val details = if (all) t("휴지통 포함", "Includes trash") else t("선택한 기록", "Selected notes")
        AlertDialog.Builder(a).setTitle(t("내보내기", "Export"))
            .setMessage("$details · ${notes.size}\n" + t("암호화되지 않은 파일입니다. 첨부 원본은 ZIP에만 포함됩니다. 복원 가능한 파일은 최대 100 MB입니다.",
                "Files are unencrypted. Only ZIP includes attachment files. Import limit: 100 MB."))
            .setView(LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; addView(picker); addView(stats) })
            .setNegativeButton(android.R.string.cancel, null)
            .setPositiveButton(t("저장 위치 선택", "Choose location")) { _, _ ->
                val i = picker.selectedItemPosition
                val ext = formats[i]
                val stamp = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyyMMdd-HHmmss"))
                exportTask = ext to FileExport(a, notes, stats.isChecked)
                launch(Intent(Intent.ACTION_CREATE_DOCUMENT).setType(types[i])
                    .putExtra(Intent.EXTRA_TITLE, "Teum-$stamp.$ext"), EXPORT)
            }.show()
    }

    fun importFile() {
        val mode = Spinner(a).apply {
            adapter = ArrayAdapter(a, android.R.layout.simple_spinner_dropdown_item, listOf(
                t("같은 ID 건너뛰기", "Skip duplicate IDs"), t("교체", "Replace"),
                t("새 메모로 추가", "Create a copy"), t("본문 병합", "Merge text")))
        }
        fun toggle(label: String) = CheckBox(a).apply { text = label; isChecked = true }
        val preserve = toggle(t("메모 ID 유지", "Preserve IDs"))
        val trash = toggle(t("삭제된 메모도 복원", "Restore deleted notes"))
        val verify = toggle(t("ZIP 첨부 파일 확인", "Verify ZIP attachments"))
        val form = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            addView(mode); addView(preserve); addView(trash); addView(verify)
        }
        AlertDialog.Builder(a).setTitle(t("가져오기", "Import"))
            .setMessage(t("ZIP, JSON 2.0, CSV, ISO 날짜를 쓴 Markdown을 읽습니다. 적용 직전에 메모 사본을 저장합니다.",
                "Supports ZIP, JSON 2.0, CSV and Markdown with ISO dates. Saves a local copy first."))
            .setView(form).setNegativeButton(android.R.string.cancel, null)
            .setPositiveButton(t("파일 선택", "Select file")) { _, _ ->
                importOptions = ImportOptions(mode.selectedItemPosition, preserve.isChecked, trash.isChecked, verify.isChecked)
                launch(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*"), IMPORT)
            }.show()
    }

    private fun launch(intent: Intent, code: Int) {
        runCatching { a.startActivityForResult(intent.addCategory(Intent.CATEGORY_OPENABLE), code) }
            .onFailure { a.ioToast(t("파일 앱을 열 수 없습니다.", "File picker unavailable.")) }
    }

    fun result(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != EXPORT && requestCode != IMPORT) return pairing.result(requestCode, resultCode, data)
        val exp = exportTask
        val options = importOptions
        exportTask = null
        importOptions = null
        val uri = data?.data ?: return
        if (resultCode != Activity.RESULT_OK || uri.scheme != "content") return
        if (requestCode == EXPORT && exp != null) {
            a.ioWork(t("내보내는 중", "Exporting"), {
                staged(a) { stage ->
                    val output = File(stage, "export")
                    output.outputStream().use { exp.second.write(exp.first, it) }
                    if (exp.first != "pdf") checkTransferSize(output.length())
                    a.contentResolver.openOutputStream(uri, "wt")!!.use { dest ->
                        output.inputStream().use { it.copyTo(dest) }
                    }
                }
            }) { a.ioToast(t("저장했습니다.", "Saved.")) }
        } else if (requestCode == IMPORT && options != null) {
            a.ioWork(t("검사하고 가져오는 중", "Checking and importing"), {
                staged(a) { stage ->
                    val source = File(stage, "source")
                    a.contentResolver.openInputStream(uri)!!.use { stream ->
                        source.outputStream().use { stream.copyLimited(it, IMPORT_LIMIT) }
                    }
                    val original = store.readAllStrict()
                    val result = FileImport(stage, original, options) { item ->
                        val file = Media.file(a, item)
                        file.isFile && file.length() > 0
                    }.read(source)
                    if (result.added + result.updated > 0) {
                        install(a, original, result.notes, stage)
                        changed(a)
                    }
                    result
                }
            }) { r ->
                refresh()
                a.ioToast(t("추가 ${r.added} · 수정 ${r.updated} · 건너뜀 ${r.skipped} · 첨부 누락 ${r.missing}",
                    "Added ${r.added} · Updated ${r.updated} · Skipped ${r.skipped} · Missing files ${r.missing}"))
            }
        } else a.ioToast(t("다시 선택해 주세요.", "Please select the file again."))
    }

    fun github() = GitHubDialog(a, refresh, pairing).show()
}

class TransferJob : JobService() {
    private val running = mutableMapOf<Int, Thread>()
    override fun onStartJob(params: JobParameters): Boolean {
        running[params.jobId] = thread(name = "teum-sync") {
            val job = Thread.currentThread()
            val failed = runCatching { GitBackup.upload(this, automatic = true) }.isFailure
            android.os.Handler(mainLooper).post {
                if (running[params.jobId] === job) {
                    running.remove(params.jobId)
                    val p = getSharedPreferences("teum-sync", Context.MODE_PRIVATE)
                    val retry = p.contains("repo") && p.getBoolean("auto", true) && (failed || p.contains("pending"))
                    jobFinished(params, retry)
                }
            }
        }
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        running.remove(params.jobId)?.interrupt()
        return true
    }
}
