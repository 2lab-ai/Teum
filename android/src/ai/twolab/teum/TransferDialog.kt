package ai.twolab.teum

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.res.ColorStateList
import android.net.Uri
import android.os.PersistableBundle
import android.widget.CheckBox
import java.io.IOException
import java.text.DateFormat
import java.util.Date

internal class GitHubDialog(activity: Activity, private val refresh: () -> Unit, private val pairing: Pairing) {
    private val a = activity as MainActivity
    private val prefs = a.getSharedPreferences("teum-sync", Activity.MODE_PRIVATE)
    private fun t(ko: String, en: String) = a.t(ko, en)
    private val title get() = t("GitHub 동기화", "GitHub sync")

    // Never show network exception text. It can contain untrusted data or a URL.
    private fun problem(error: Throwable, fallback: String) = when (error) {
        is GitHttpError -> when (error.status) {
            401 -> t("토큰이 만료됐거나 올바르지 않아요. 토큰을 다시 발급하세요.",
                "The token is invalid or expired. Create a new token.")
            403 -> t("저장소 접근 권한과 GitHub 요청 한도를 확인하세요.",
                "Check repository permissions and GitHub rate limits.")
            404 -> t("백업을 찾을 수 없어요. 저장소 이름과 토큰의 접근 범위를 확인하세요.",
                "Backup not found. Check the repository name and token access.")
            429 -> t("GitHub 요청 한도에 도달했어요. 잠시 후 다시 시도하세요.",
                "GitHub rate limit reached. Try again later.")
            else -> fallback
        }
        is CreationError -> when (error.reason) {
            CreationError.Reason.DENIED -> t("이 토큰으로는 새 저장소를 만들 수 없어요. 토큰 발급하기로 새 토큰을 만들어 바꿔 주세요.",
                "This token can’t create a repository. Go back to Create a token and use a new one.")
            CreationError.Reason.NOT_READY -> t("저장소는 만들었지만 아직 준비 중이에요. 잠시 뒤 다시 누르면 이어서 백업해요.",
                "The repository was created but isn’t ready yet. Try again in a moment to continue.")
            CreationError.Reason.CHANGED -> t("만든 저장소의 소유자나 공개 설정이 바뀌었어요. GitHub에서 확인하세요.",
                "The new repository’s owner or visibility changed. Check it on GitHub.")
            CreationError.Reason.HAS_BACKUP -> t("이 저장소에 이미 백업이 있어요. 뒤로 가서 백업을 다시 찾은 뒤 보관한 복구 문구로 여세요.",
                "This repository already has a backup. Go back, search again and open it with the same recovery words.")
        }
        is IOException -> t("인터넷 연결을 확인한 뒤 다시 시도하세요.", "Check your connection and try again.")
        else -> fallback
    }

    fun show() {
        val repo = prefs.getString("repo", null) ?: return chooseConnection()
        val panel = GitHubPanel(a, title)
        val last = prefs.getLong("last", 0)
        val date = DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT, a.locale).format(Date(last))
        val status = when {
            prefs.getBoolean("error", false) && last == 0L -> t("연결됨 · 첫 동기화 실패", "Connected · Initial sync failed")
            prefs.getBoolean("error", false) -> t("동기화에 실패했어요. 다시 시도하세요.", "Sync failed. Try again.")
            last == 0L -> t("첫 동기화 대기 중", "Initial sync pending")
            prefs.contains("pending") -> t("변경 사항 전송 대기 중", "Changes pending")
            else -> t("마지막 동기화  $date", "Last sync  $date")
        }
        val automatic = prefs.getBoolean("auto", true)
        panel.body.add(a.label(repo, 17, a.ink, true), top = 4)
        panel.explain(status)
        panel.button(t("지금 동기화", "Sync now"), true) { sync(panel, false) }
        panel.item(if (automatic) t("자동 동기화 끄기", "Disable auto sync") else t("자동 동기화 켜기", "Enable auto sync")) {
            prefs.edit().putBoolean("auto", !automatic).apply()
            if (automatic) Transfer.cancel(a) else Transfer.changed(a)
            panel.close()
            show()
        }
        a.separator(panel.body)
        panel.item(t("다른 기기 연결", "Link another device")) { panel.close(); pairing.export() }
        a.separator(panel.body)
        panel.item(t("토큰 교체", "Replace token")) { panel.close(); renewToken() }
        a.separator(panel.body)
        panel.item(t("백업으로 전체 교체", "Replace from backup")) { panel.close(); confirmRestore(repo) }
        a.separator(panel.body)
        panel.item(t("연결 해제", "Disconnect"), danger = true) { panel.close(); confirmDisconnect(repo) }
        panel.show()
    }

    private fun open(panel: GitHubPanel, url: String) {
        runCatching { a.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
            .onFailure { panel.error(t("브라우저에서 열어 주세요. ", "Open in your browser. ") + url) }
    }

    private fun tokenLinks(panel: GitHubPanel, step: Int? = null) {
        panel.item(t("토큰 발급하기", "Create a token"), step) { open(panel, namedTokenUrl(GITHUB_TOKEN_URL)) }
        panel.explain(t("권한이 선택된 채로 열려요. 만료일을 고르고 맨 아래 Generate token을 눌러 복사하세요.",
            "Permissions are already selected. Choose an expiration, tap Generate token at the bottom and copy it."), 0)
        panel.disclosure(t("저장소 하나만 허용하고 싶다면", "Limit the token to one repository"),
            t("위 토큰은 내 모든 비공개 저장소에 접근할 수 있어요. 이미 있는 백업을 열기만 한다면, 그 저장소 하나만 고르고 Contents 읽기·쓰기를 허용한 토큰을 써도 돼요.",
                "The token above can reach all of your private repositories. To only open an existing backup, you can select that one repository and allow Contents read and write."),
            t("저장소 하나용 토큰 발급 ↗", "Token for one repository ↗")) { open(panel, namedTokenUrl(GITHUB_REPOSITORY_TOKEN_URL)) }
    }

    private fun chooseConnection() {
        val panel = GitHubPanel(a, title, secure = false)
        panel.explain(t("글과 첨부를 내 비공개 저장소에 암호화해요. 파일명, 크기, 날짜는 저장소에 표시돼요.",
            "Notes and attachments are encrypted in your private repository. File names, sizes and dates remain visible."), 0)
        panel.item(t("GitHub 계정 만들기", "Create a GitHub account"), 1) { open(panel, GITHUB_SIGNUP_URL) }
        panel.explain(t("이미 가입했다면 건너뛰세요.", "Skip if you have an account."), 0)
        a.separator(panel.body, top = 10)
        tokenLinks(panel, 2)
        panel.button(t("토큰 입력하기", "Enter a token"), true, top = 12) { panel.close(); login() }
        panel.button(t("기존 기기에서 연결", "Link from another device"), top = 8) {
            panel.close()
            pairing.receive()
        }
        panel.show()
    }

    private fun login() {
        val panel = GitHubPanel(a, t("토큰 붙여넣기", "Paste your token"), back = ::chooseConnection)
        panel.explain(t("토큰은 GitHub에만 보내요. 검색할 때는 저장소를 만들거나 수정하지 않아요.",
            "Only GitHub receives your token. Searching won’t create or change a repository."), 0)
        val key = panel.field(t("개인 액세스 토큰", "Personal access token"), t("GitHub에서 복사한 토큰", "Token from GitHub"), true)
        val location = panel.field(t("저장소 이름 또는 URL (선택)", "Repository name or URL (optional)"),
            "mono-backup-…", false)
        panel.button(t("내 백업 찾기", "Find my backups"), true, top = 18) {
            val token = key.text.toString().trim()
            val source = location.text.toString().trim()
            if (!validGitCredential(token)) {
                panel.error(t("GitHub에서 발급한 토큰을 붙여넣으세요.", "Paste a valid GitHub token."))
                return@button
            }
            panel.submit(t("계정과 백업 확인 중…", "Checking your account and backups…"),
                { GitApi(token).discover(source) }, readOnly = true) { result ->
                result.onSuccess { account ->
                    panel.close()
                    chooseBackup(token, account)
                }.onFailure {
                    panel.error(problem(it, if (source.isNotEmpty())
                        t("본인 소유의 비공개 mono-backup 저장소와 Contents 권한을 확인하세요.",
                            "Check your private mono-backup repository and Contents access.")
                    else t("백업 목록을 확인하지 못했어요. 다시 시도하세요.", "Could not load backups. Try again.")))
                }
            }
        }
        panel.show()
    }

    private fun renewToken() {
        val repo = prefs.getString("repo", null) ?: return chooseConnection()
        val panel = GitHubPanel(a, t("GitHub 토큰 교체", "Replace GitHub token"), back = ::show)
        panel.explain(t(
            "현재 연결된 백업만 다시 확인해요. 새 토큰이 다른 계정이나 저장소를 가리키면 교체하지 않습니다.",
            "Only the connected backup is checked. A token for another account or repository is rejected."
        ), 0)
        tokenLinks(panel)
        val key = panel.field(t("새 개인 액세스 토큰", "New personal access token"),
            t("GitHub에서 복사한 토큰", "Token from GitHub"), true)
        panel.button(t("확인하고 교체", "Verify and replace"), true, top = 18) {
            val token = key.text.toString().trim()
            if (!validGitCredential(token)) {
                panel.error(t("GitHub에서 발급한 토큰을 붙여넣으세요.", "Paste a valid GitHub token."))
                return@button
            }
            panel.submit(t("계정과 백업 확인 중…", "Checking account and backup…"),
                { GitBackup.replaceToken(a, token) }) { result ->
                result.onSuccess {
                    panel.close()
                    refresh()
                    show()
                }.onFailure {
                    panel.error(problem(it, t(
                        "현재 연결된 비공개 백업의 Contents 쓰기 권한을 확인하세요.",
                        "Check Contents write access to the connected private backup."
                    )))
                }
            }
        }
        panel.show()
    }

    private fun chooseBackup(token: String, account: GitBackups) {
        val panel = GitHubPanel(a, t("백업 선택", "Choose a backup"), back = ::login)
        panel.body.add(a.label("@" + account.login, 17, a.ink, true), top = 4)
        val options = account.options
        if (options.size == 1 && account.unverified == 0) {
            panel.explain(t("접근 가능한 백업이 없어요. 기존 백업이 있다면 토큰의 저장소 접근 권한을 확인하세요.",
                "No accessible backup found. Check repository access if you already have one."))
        }
        if (account.unverified > 0) {
            panel.explain(t("확인하지 못한 저장소가 ${account.unverified}개 있어요. 방금 만든 백업이면 잠시 뒤 다시 찾아 보세요. 계속 보이지 않으면 토큰이 그 저장소를 읽을 수 있는지 확인하세요.",
                "Could not verify ${account.unverified} repositories. If you just made the backup, search again in a moment. If it stays missing, check that the token can read it."))
        }
        for (repo in options) {
            if (repo == null) {
                panel.button(t("새 비공개 백업 만들기", "Create a private backup"), true) {
                    val words = runCatching { Core.call("backup.generate").getString("seed") }.getOrNull()
                    if (words == null) panel.error(t("복구 문구를 만들지 못했어요.", "Could not generate recovery words."))
                    else { panel.close(); newBackup(token, account, words) }
                }
            } else {
                panel.item(repo.substringAfter('/')) { panel.close(); recovery(token, account, repo) }
                a.separator(panel.body)
            }
        }
        panel.show()
    }

    private fun recovery(token: String, account: GitBackups, repo: String) {
        val panel = GitHubPanel(a, t("기존 백업 열기", "Open backup"), back = { chooseBackup(token, account) })
        panel.body.add(a.label(repo, 16, a.ink, true))
        panel.explain(t("처음 보관한 문구로 백업을 확인하고 이 기기의 노트와 합쳐요. 이후 자동으로 동기화해요.",
            "Use the original words to verify this backup, merge local notes and enable automatic sync."))
        val words = panel.field(t("복구 문구 20단어", "20 recovery words"), t("원래 순서대로 입력", "Enter in order"), true)
        panel.button(t("연결 및 병합", "Link and merge"), true) {
            val seed = runCatching { Core.call("backup.validate", "seed" to words.text.toString()) }
                .getOrNull()?.takeIf { it.optBoolean("valid") }?.optString("seed")
            if (seed.isNullOrBlank()) panel.error(t("20단어와 순서를 확인하세요.", "Check the 20 words and their order."))
            else connect(panel, token, account.login, seed, repo)
        }
        panel.show()
    }

    private fun newBackup(token: String, account: GitBackups, phrase: String) {
        val panel = GitHubPanel(a, t("복구 문구 20단어", "20 recovery words"), back = { chooseBackup(token, account) })
        panel.explain(t("@${account.login} 계정에 비공개 백업을 만들어요. 문구를 잃으면 복구할 수 없어요. 토큰과 따로 보관하세요.",
            "Create a private backup for @${account.login}. Lost words cannot be recovered. Store them separately from your token."))
        panel.body.add(a.label(phrase, 17).apply {
            isSaveEnabled = false
            setLineSpacing(a.dp(6).toFloat(), 1f)
            background = a.shape(a.panel)
        }.pad(14), top = 14)
        panel.button(t("복구 문구 복사", "Copy recovery words")) {
            val clip = ClipData.newPlainText("Teum", phrase)
            clip.description.extras = PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE", true) }
            runCatching { requireNotNull(a.getSystemService(ClipboardManager::class.java)).setPrimaryClip(clip) }
                .onSuccess { a.ioToast(t("복사했어요.", "Copied.")) }
                .onFailure { panel.error(t("복사하지 못했어요.", "Could not copy.")) }
        }
        val saved = panel.body.add(CheckBox(a).apply {
            text = t("20단어를 순서대로 보관했어요.", "I saved all 20 words in order.")
            setTextColor(a.ink)
            buttonTintList = ColorStateList.valueOf(a.ink)
            minHeight = a.dp(50)
            isSaveEnabled = false
        }, top = 10)
        panel.lockWhileBusy(saved)
        val confirm = panel.button(t("생성 및 백업", "Create and back up"), true) {
            if (saved.isChecked) connect(panel, token, account.login, phrase, null)
        }
        confirm.isEnabled = false
        confirm.alpha = .45f
        saved.setOnCheckedChangeListener { _, checked ->
            confirm.isEnabled = checked
            confirm.alpha = if (checked) 1f else .45f
        }
        panel.show()
    }

    private fun connect(panel: GitHubPanel, token: String, owner: String, seed: String, repo: String?) {
        val label = if (repo == null) t("비공개 백업 만드는 중…", "Creating a private backup…")
            else t("백업 확인 및 병합 중…", "Verifying and merging…")
        panel.submit(label, { GitBackup.connect(a, token, seed, repo, owner) }) { result ->
            val error = result.exceptionOrNull()
            // A successful link and an incomplete first transfer are separate states.
            if (error == null || prefs.contains("repo")) {
                panel.close()
                refresh()
                show()
            } else panel.error(problem(error, if (repo == null)
                t("저장소 생성 권한과 새 저장소 접근 권한을 확인하세요.",
                    "Check permission to create and access a new private repository.")
            else t("백업을 열 수 없어요. 복구 문구와 백업 파일을 확인하세요.",
                "Check your recovery words and the backup files.")))
        }
    }

    private fun sync(panel: GitHubPanel, restore: Boolean) {
        panel.submit(if (restore) t("복원 중…", "Restoring…") else t("동기화 중…", "Syncing…"),
            { GitBackup.upload(a, restore = restore) }) { result ->
            result.onSuccess {
                panel.close()
                refresh()
                show()
            }.onFailure {
                panel.error(problem(it, t("동기화하지 못했어요. 백업 파일과 접근 권한을 확인하세요.",
                    "Sync failed. Check your backup files and repository access.")))
            }
        }
    }

    private fun confirmRestore(repo: String) {
        val panel = GitHubPanel(a, t("전체 교체", "Replace all notes"), back = ::show)
        panel.body.add(a.label(repo, 16, a.ink, true))
        panel.explain(t("현재 노트와 휴지통을 이 백업으로 교체해요. 다운로드와 검증에 모두 성공한 경우에만 적용해요.",
            "This replaces all local notes and trash after the complete backup is downloaded and verified."))
        panel.button(t("전체 교체", "Replace all"), true) { sync(panel, true) }
        panel.show()
    }

    private fun confirmDisconnect(repo: String) {
        val panel = GitHubPanel(a, t("연결 해제", "Disconnect"), back = ::show)
        panel.body.add(a.label(repo, 16, a.ink, true))
        panel.explain(t("이 기기에서 토큰과 복구 문구를 지워요. 기기 노트와 GitHub 백업은 남아요.",
            "Remove the token and recovery words from this device. Local notes and the GitHub backup remain."))
        panel.button(t("연결 해제", "Disconnect"), true) {
            panel.submit(t("연결 해제 중…", "Disconnecting…"), { GitBackup.disconnect(a) }) { result ->
                result.onSuccess { panel.close(); refresh() }
                    .onFailure { panel.error(t("연결을 해제할 수 없어요.", "Could not disconnect.")) }
            }
        }
        panel.show()
    }
}
