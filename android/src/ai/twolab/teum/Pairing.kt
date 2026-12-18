package ai.twolab.teum

import android.app.Activity
import android.app.AlertDialog
import android.content.Context
import android.content.Intent
import android.view.WindowManager
import java.io.ByteArrayOutputStream
import org.json.JSONObject

// Only encrypted bytes reach the chosen provider. No codes or credentials in URLs,
// Activity extras, clipboard, saved instance state, or the Git repository.
internal class Pairing(private val a: Activity, private val refresh: () -> Unit) {
    private val prefs get() = a.getSharedPreferences("teum-sync", Context.MODE_PRIVATE)
    private fun t(ko: String, en: String) = a.ioText(ko, en)
    private fun prompt() = AlertDialog.Builder(a).setNegativeButton(android.R.string.cancel, null)
    private fun AlertDialog.Builder.secure() {
        val dialog = create()
        dialog.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        dialog.show()
    }

    private fun picker(write: Boolean) {
        val intent = Intent(if (write) Intent.ACTION_CREATE_DOCUMENT else Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE).setType(if (write) "application/octet-stream" else "*/*")
        if (write) intent.putExtra(Intent.EXTRA_TITLE, "Teum.teum-link")
        try { a.startActivityForResult(intent, if (write) SEND else OPEN) }
        catch (_: Exception) { a.ioToast(t("파일 앱을 열 수 없습니다.", "No file picker available.")) }
    }

    fun export() {
        prompt().setTitle(t("내 다른 기기 연결", "Link another device"))
            .setMessage(t("연결 파일과 코드를 함께 가지면 GitHub 토큰과 복구 문구를 사용할 수 있습니다. 본인 기기에만 파일을 옮기고 코드는 따로 입력하세요. 앱에서 10분간 연결할 수 있습니다.",
                "Together the link file and code grant access to your GitHub token and recovery words. Transfer the file only to your own device and enter the code separately within 10 minutes."))
            .setPositiveButton(t("연결 파일 저장", "Save link file")) { _, _ -> picker(true) }.show()
    }
    fun receive() = picker(false)

    fun result(requestCode: Int, resultCode: Int, data: Intent?) {
        if (resultCode != Activity.RESULT_OK || (requestCode != OPEN && requestCode != SEND)) return
        val uri = data?.data?.takeIf { it.scheme == "content" } ?: return
        if (requestCode == SEND) {
            a.ioWork(t("연결 파일 생성 중", "Creating link file"), {
                val recipe = synchronized(GitBackup) {
                    val repo = requireNotNull(prefs.getString("repo", null))
                    val login = JSONObject(requireNotNull(Vault(a).load("github")))
                    Core.call("pair.create", "token" to login.getString("token"),
                        "repo" to repo, "seed" to login.getString("seed"))
                }
                requireNotNull(a.contentResolver.openOutputStream(uri, "wt")).use {
                    it.write(recipe.getString("packet").toByteArray())
                }
                recipe.getString("code")
            }) { code ->
                AlertDialog.Builder(a).setTitle(t("새 기기에 입력할 코드", "Enter on the new device"))
                    .setMessage("$code\n\n" + t("새 기기에서 파일을 열고 이 코드를 입력하세요. 사용 후 연결 파일을 삭제하세요.",
                        "Open the file on the other device and enter the code. Delete the file afterward."))
                    .setPositiveButton(android.R.string.ok, null).secure()
            }
        } else {
            val field = secretField(a, t("연결 코드", "Link code"))
            prompt().setTitle(t("기기 연결", "Link device")).setView(field)
                .setPositiveButton(t("확인", "Verify")) { _, _ ->
                    val code = field.text.toString()
                    field.text.clear()
                    a.ioWork(t("연결 확인 중", "Checking link"), {
                        val bytes = ByteArrayOutputStream()
                        requireNotNull(a.contentResolver.openInputStream(uri)).use { it.copyLimited(bytes, 8192) }
                        Core.call("pair.open", "code" to code, "packet" to bytes.toString("UTF-8"))
                    }) { request ->
                        val repo = request.getString("repo")
                        prompt().setTitle(repo)
                            .setMessage(t("이 저장소의 기록과 기기 메모를 합칩니다. 이후 메모와 첨부를 자동으로 동기화합니다.",
                                "Merge this private backup with local notes and automatically sync notes and attachments."))
                            .setPositiveButton(t("연결 및 동기화", "Link and sync")) { _, _ ->
                                a.ioWork(t("동기화 중", "Syncing"), {
                                    check(request.getLong("expires") > System.currentTimeMillis()/1000)
                                    check(!prefs.contains("repo"))
                                    GitBackup.connect(a, request.getString("token"), request.getString("seed"), repo)
                                }) { refresh() }
                            }.secure()
                    }
                }.secure()
        }
    }
    private companion object { const val SEND = 7840; const val OPEN = 7841 }
}
