package ai.twolab.teum

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.net.Uri
import android.os.PersistableBundle
import android.text.InputType
import android.view.WindowManager
import android.widget.*
import java.text.DateFormat
import java.util.Date

internal class GitHubDialog(private val a: Activity, private val refresh: () -> Unit, private val pairing: Pairing) {
    private val prefs = a.getSharedPreferences("teum-sync", Activity.MODE_PRIVATE)
    private fun t(ko: String, en: String) = a.ioText(ko, en)
    private fun dialog() = AlertDialog.Builder(a).setNegativeButton(android.R.string.cancel, null)
    private fun openExternal(url: String) {
        runCatching { a.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { a.ioToast(url) }
    }
    private fun AlertDialog.Builder.secure(): AlertDialog {
        val alert = create()
        alert.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        alert.show()
        return alert
    }

    fun show() {
        val repo = prefs.getString("repo", null) ?: return chooseConnection()
        val last = prefs.getLong("last", 0)
        val whenSaved = if (last == 0L) t("첫 전송 미완료", "Initial transfer incomplete")
            else DateFormat.getDateTimeInstance().format(Date(last))
        val pending = when {
            prefs.getBoolean("error", false) -> t("최근 작업 실패", "Last transfer failed")
            prefs.contains("pending") -> t("변경 사항 대기 중", "Changes pending")
            else -> ""
        }
        val automatic = prefs.getBoolean("auto", true)
        val actions = arrayOf(t("지금 동기화", "Sync now"), t("백업으로 전체 교체", "Replace from backup"),
            if (automatic) t("자동 동기화 끄기", "Disable auto sync") else t("자동 동기화 켜기", "Enable auto sync"),
            t("다른 기기 연결", "Link another device"), t("연결 해제", "Disconnect"))
        dialog().setTitle("$repo\n$whenSaved" + if (pending.isBlank()) "" else "\n$pending")
            .setItems(actions) { _, i ->
                when (i) {
                    0 -> sync(false)
                    1 -> confirmRestore(repo) { sync(true) }
                    2 -> {
                        prefs.edit().putBoolean("auto", !automatic).apply()
                        if (!automatic) Transfer.changed(a)
                        else Transfer.cancel(a)
                        show()
                    }
                    3 -> pairing.export()
                    4 -> dialog().setTitle(actions[4]).setMessage(t(
                        "기기에 저장한 토큰과 복구 문구를 지웁니다. GitHub의 백업은 남습니다.",
                        "Removes this device’s token and recovery words. Your backup stays on GitHub."))
                        .setPositiveButton(actions[4]) { _, _ ->
                            a.ioWork(actions[4], { GitBackup.disconnect(a) }) { refresh() }
                        }.show()
                }
            }.show()
    }

    private fun sync(restore: Boolean) {
        a.ioWork(if (restore) t("복원 중", "Restoring") else t("동기화 중", "Syncing"),
            { GitBackup.upload(a, restore = restore) }) {
            refresh()
            a.ioToast(if (restore) t("복원했습니다.", "Restored.") else t("동기화했습니다.", "Synced."))
        }
    }

    private fun chooseConnection() {
        dialog().setTitle(t("GitHub 동기화", "GitHub sync"))
            .setMessage(t("연결하면 Teum이 노트, 사진, 녹음을 암호화해 GitHub 비공개 저장소로 전송합니다. 파일명, 크기, 날짜 등은 저장소에서 볼 수 있습니다.\n\n같은 저장소에 연결한 기기끼리 백그라운드에서도 자동으로 동기화합니다. 동시에 수정한 노트는 두 버전을 모두 남깁니다. 설정 → GitHub 백업 → 연결 해제에서 중지할 수 있습니다.",
                "When connected, Teum sends encrypted notes, photos and recordings to a private GitHub repository. File names, sizes and dates remain visible in the repository.\n\nLinked devices sync automatically, including in the background. Simultaneous edits keep both versions. To stop, open Settings → GitHub backup → Disconnect."))
            .setPositiveButton(t("GitHub로 연결", "Use GitHub")) { _, _ -> login() }
            .setNeutralButton(t("기존 기기에서 연결", "Link from another device")) { _, _ -> pairing.receive() }
            .show()
    }

    private fun login() {
        val key = secretField(a, "GitHub Personal Access Token")
        val source = EditText(a).apply {
            hint = t("저장소 이름 또는 URL (선택)", "Repository name or URL (optional)")
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_URI
            isSingleLine = true
            isSaveEnabled = false
            importantForAutofill = android.view.View.IMPORTANT_FOR_AUTOFILL_NO
        }
        val form = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            val inset = a.dp(20)
            setPadding(inset, 0, inset, 0)
            addView(Button(a).apply {
                text = t("GitHub 계정 만들기", "Create a GitHub account")
                setOnClickListener { openExternal("https://github.com/signup") }
            })
            addView(Button(a).apply {
                text = t("GitHub 토큰 만들기", "Create a GitHub token")
                setOnClickListener { openExternal("https://github.com/settings/personal-access-tokens/new") }
            })
            addView(key)
            addView(source)
        }
        val loginDialog = dialog().setTitle("GitHub")
            .setMessage(t("1. GitHub 계정을 만들거나 로그인하세요.\n2. 토큰 만들기를 눌러 Contents 읽기·쓰기를 허용하세요.\n3. 발급된 토큰을 아래에 붙여 넣으세요.",
                "1. Create or sign in to GitHub.\n2. Create a token with Contents read and write access.\n3. Paste the token below."))
            .setView(form).setPositiveButton(t("백업 찾기", "Find backups"), null).secure()
        loginDialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
            val token = key.text.toString().trim()
            if (token.isBlank()) {
                key.error = t("토큰을 입력하세요.", "Enter a token.")
                return@setOnClickListener
            }
            val location = source.text.toString().trim()
            a.ioWork(t("백업 검색 중", "Looking for backups"), { GitApi(token).discover(location) }) { repos ->
                loginDialog.dismiss()
                if (repos.size == 1) return@ioWork recovery(token, repos.single())
                val actions = repos + t("새 비공개 백업 만들기", "Create a private backup")
                dialog().setTitle("GitHub").setItems(actions.toTypedArray()) { _, i ->
                    if (i == repos.size) newBackup(token) else recovery(token, repos[i])
                }.show()
            }
        }
    }

    private fun recovery(token: String, repo: String) {
        val words = secretField(a, t("복구 문구 20단어", "20 recovery words")).apply {
            isSingleLine = false
            maxLines = 5
            inputType = inputType or InputType.TYPE_TEXT_FLAG_MULTI_LINE
        }
        dialog().setTitle(repo)
            .setMessage(t("복구 문구로 저장소를 확인한 뒤 이 기기의 노트와 병합하고 자동 동기화를 시작합니다.",
                "Verify the repository with your recovery words, merge local notes and enable auto sync."))
            .setView(words)
            .setNeutralButton(t("새 저장소", "New repository")) { _, _ -> newBackup(token) }
            .setPositiveButton(t("연결 및 병합", "Link and merge")) { _, _ ->
            val check = Core.call("backup.validate", "seed" to words.text.toString())
            if (check.getBoolean("valid")) {
                connect(token, check.getString("seed"), repo)
            } else {
                a.ioToast(t("복구 문구를 확인해 주세요.", "Check the recovery words."))
                recovery(token, repo)
            }
        }.secure()
    }

    private fun confirmRestore(repo: String, restore: () -> Unit) {
        dialog().setTitle(t("기기 메모 전체를 교체할까요?", "Replace all local notes?"))
            .setMessage("$repo\n" + t("현재 메모와 휴지통을 백업 내용으로 교체합니다. 다운로드와 검증에 모두 성공한 경우에만 적용합니다.",
                "Restoring replaces all notes, including trash, after the complete backup has been downloaded and verified."))
            .setPositiveButton(t("전체 교체", "Replace all")) { _, _ -> restore() }.show()
    }

    private fun newBackup(token: String) {
        val phrase = Core.call("backup.generate").getString("seed")
        val box = LinearLayout(a).apply {
            orientation = LinearLayout.VERTICAL
            val pad = (20 * resources.displayMetrics.density).toInt()
            setPadding(pad, pad, pad, pad)
            addView(TextView(a).apply {
                text = phrase
                textSize = 19f
            })
        }
        val copy = Button(a).apply { text = t("복구 문구 복사", "Copy recovery words") }
        val saved = CheckBox(a).apply { text = t("안전한 곳에 따로 보관했습니다.", "I saved the words in a safe place.") }
        box.addView(copy)
        box.addView(saved)
        val alert = dialog().setTitle(t("복구 문구 20단어", "20 recovery words"))
            .setMessage(t("문구를 잃으면 복원할 수 없습니다. 생성 후 자동 동기화합니다. 본문과 첨부는 암호화되며 개수, 시각, 파일명과 미디어 관계는 저장소에서 볼 수 있습니다.",
                "You need these words to restore. Automatic sync encrypts notes and attachments. Counts, times, filenames and media references remain visible in the repository."))
            .setView(ScrollView(a).apply { addView(box) })
            .setPositiveButton(t("생성 및 백업", "Create and back up")) { _, _ -> connect(token, phrase, null) }
            .secure()
        val confirm = alert.getButton(AlertDialog.BUTTON_POSITIVE)
        confirm.isEnabled = false
        copy.setOnClickListener {
            val clip = ClipData.newPlainText("Teum", phrase)
            clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
            a.getSystemService(ClipboardManager::class.java)?.setPrimaryClip(clip)
            copy.isEnabled = false
            copy.text = t("복사했습니다.", "Copied")
            confirm.isEnabled = saved.isChecked
        }
        saved.setOnCheckedChangeListener { _, checked -> confirm.isEnabled = checked }
    }

    private fun connect(token: String, seed: String, repo: String?) {
        a.ioWork(if (repo == null) t("비공개 저장소 생성 및 백업 중", "Creating private backup") else t("확인 및 병합 중", "Verifying and merging"),
            { GitBackup.connect(a, token, seed, repo) }) {
            refresh()
            show()
        }
    }
}
