package ai.twolab.teum

import android.app.Dialog
import android.content.ClipboardManager
import android.graphics.Color
import android.graphics.drawable.ColorDrawable
import android.os.Build
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.Window
import android.view.WindowManager
import android.view.accessibility.AccessibilityNodeInfo
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.*
import kotlin.concurrent.thread

internal const val GITHUB_SIGNUP_URL = "https://github.com/signup"
internal const val GITHUB_TOKEN_URL = "https://github.com/settings/tokens/new?scopes=repo&description=Teum%20Backup"
internal const val GITHUB_REPOSITORY_TOKEN_URL = "https://github.com/settings/personal-access-tokens/new?contents=write&name=Teum%20Sync"

/** GitHub can refuse a second token with the same name. Both links end with the name, so add the time. */
internal fun namedTokenUrl(url: String, now: java.time.LocalDateTime = java.time.LocalDateTime.now()): String =
    url + java.time.format.DateTimeFormatter.ofPattern("'%20'uuuu-MM-dd'%20'HHmm", java.util.Locale.ROOT).format(now)

/** Every step scrolls independently of its close button. Only the public instructions allow screenshots. */
internal class GitHubPanel(
    private val a: MainActivity,
    title: String,
    secure: Boolean = true,
    private val back: (() -> Unit)? = null
) {
    private val window = Dialog(a, a.dialogTheme)
    private val shell = a.col().apply {
        background = a.shape(a.paper, 24)
        clipToOutline = true
        if (secure) {
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
            if (Build.VERSION.SDK_INT >= 29) importantForContentCapture = View.IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
        }
    }
    val body = a.col().pad(20, 12)
    private val message = a.label("", 14).apply {
        visibility = View.GONE
        accessibilityLiveRegion = View.ACCESSIBILITY_LIVE_REGION_POLITE
    }.pad(20, 8)
    private val inputs = mutableListOf<EditText>()
    private val controls = mutableListOf<View>()
    private var busy = false
    private var search: Thread? = null

    init {
        window.requestWindowFeature(Window.FEATURE_NO_TITLE)
        if (secure) window.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        window.window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
        @Suppress("DEPRECATION")
        window.window?.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        val header = shell.add(a.row().pad(16, 4))
        if (back != null) header.add(action(a.actionIcon("back", a.t("뒤로", "Back")) { previous() }), 48, 48)
        header.fill(a.label(title, 20, a.ink, true).apply {
            if (Build.VERSION.SDK_INT >= 28) isAccessibilityHeading = true
        }.pad(4, 8))
        header.add(action(a.label(a.t("닫기", "Close"), 14, a.muted, true).apply {
            gravity = Gravity.CENTER
            minHeight = a.dp(48)
            minWidth = a.dp(48)
        }.pad(4, 8).tap { close() }), WRAP, left = 4)
        a.separator(shell)
        shell.add(message)
        shell.add(ScrollView(a).apply { addView(body) })
        window.setContentView(shell)
        window.setCanceledOnTouchOutside(!secure)
        window.setOnCancelListener { if (back != null) back.invoke() }
        window.setOnDismissListener {
            search?.interrupt()
            inputs.forEach { it.text.clear() }
        }
    }

    private fun previous() {
        if (busy && search == null) return
        close()
        back?.invoke()
    }

    fun show() {
        if (a.isDestroyed || a.isFinishing) return
        window.show()
        val width = minOf(440, a.resources.configuration.screenWidthDp - 28)
        window.window?.setLayout(a.dp(width), WRAP)
    }

    fun close() = window.dismiss()

    fun explain(text: String, top: Int = 8) = body.add(a.label(text, 14, a.muted).apply {
        setLineSpacing(a.dp(4).toFloat(), 1f)
    }, top = top)

    fun error(text: String) {
        message.text = text
        message.setTextColor(a.danger)
        message.visibility = View.VISIBLE
    }

    private fun <T : View> action(view: T): T {
        controls.add(view)
        view.accessibilityDelegate = object : View.AccessibilityDelegate() {
            override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
                super.onInitializeAccessibilityNodeInfo(host, info)
                info.className = Button::class.java.name
            }
        }
        return view
    }

    fun button(title: String, primary: Boolean = false, top: Int = 12, tap: () -> Unit) =
        body.add(action(a.button(title, primary, tap)), top = top)

    fun item(title: String, number: Int? = null, danger: Boolean = false, tap: () -> Unit) {
        val row = a.row().pad(0, 10).apply {
            minimumHeight = a.dp(50)
            contentDescription = title
        }
        if (number != null) row.add(a.label(number.toString(), 14, a.ink, true).apply {
            background = a.shape(a.panel, 16)
            gravity = Gravity.CENTER
            minHeight = a.dp(28)
        }, 28)
        row.fill(a.label(title, 16, if (danger) a.danger else a.ink, true), if (number != null) 10 else 0)
        if (number == null) row.add(a.icon("next", a.muted), 18, 18, left = 8)
        else row.add(a.label("↗", 19, a.ink), WRAP, left = 8)
        body.add(action(row.tap(tap)))
    }

    fun disclosure(title: String, text: String, link: String, tap: () -> Unit) {
        val row = a.row().pad(0, 8).apply {
            minimumHeight = a.dp(48)
            contentDescription = title
        }
        row.fill(a.label(title, 14, a.muted, true))
        val arrow = row.add(a.icon("next", a.muted), 18, 18, left = 8)
        val detail = a.col()
        detail.add(a.label(text, 14, a.muted).apply { setLineSpacing(a.dp(4).toFloat(), 1f) }, top = 8)
        detail.add(action(a.button(link, false, tap)), top = 10)
        fun expand(open: Boolean) {
            detail.visibility = if (open) View.VISIBLE else View.GONE
            arrow.rotation = if (open) -90f else 90f
            if (Build.VERSION.SDK_INT >= 30) row.stateDescription =
                if (open) a.t("펼쳐짐", "Expanded") else a.t("접힘", "Collapsed")
        }
        expand(false)
        body.add(action(row.tap { expand(detail.visibility != View.VISIBLE) }))
        body.add(detail)
    }

    fun field(title: String, hint: String, secret: Boolean): EditText {
        val header = body.add(a.row(), top = 6)
        header.fill(a.label(title, 15, a.ink, true))
        val input = body.add(a.field(hint).apply {
            contentDescription = title
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or
                if (secret) InputType.TYPE_TEXT_VARIATION_PASSWORD else InputType.TYPE_TEXT_VARIATION_URI
            imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or EditorInfo.IME_ACTION_DONE
            isSaveEnabled = false
            importantForAutofill = View.IMPORTANT_FOR_AUTOFILL_NO
        }, top = if (secret) 0 else 8)
        inputs.add(input)
        controls.add(input)
        if (secret) {
            val paste = a.label(a.t("붙여넣기", "Paste"), 14, a.ink, true).apply {
                minHeight = a.dp(48)
                gravity = Gravity.CENTER
            }.pad(6, 8).tap {
                // Read text only after the user taps Paste. Never resolve clipboard URIs.
                val text = runCatching {
                    a.getSystemService(ClipboardManager::class.java)?.primaryClip?.getItemAt(0)?.text?.toString()?.trim()
                }.getOrNull()
                if (text.isNullOrBlank()) error(a.t("복사한 텍스트가 없어요.", "Copy the text first."))
                else {
                    message.visibility = View.GONE
                    input.setText(text)
                    input.setSelection(input.length())
                }
            }
            header.add(action(paste), WRAP, left = 6)
        }
        return input
    }

    fun lockWhileBusy(view: View) { controls.add(view) }

    fun <T> submit(label: String, operation: () -> T, readOnly: Boolean = false, handle: (Result<T>) -> Unit) {
        if (busy || !window.isShowing) return
        a.getSystemService(InputMethodManager::class.java)?.hideSoftInputFromWindow(shell.windowToken, 0)
        val enabled = controls.filter { it.isEnabled && (!readOnly || isInsideBody(it)) }
        busy = true
        window.setCancelable(readOnly)
        enabled.forEach { it.isEnabled = false }
        message.text = label
        message.setTextColor(a.muted)
        message.visibility = View.VISIBLE
        val worker = thread(name = "teum-github") {
            val result = runCatching(operation)
            a.runOnUiThread {
                if (!a.isDestroyed && !a.isFinishing && window.isShowing) {
                    busy = false
                    search = null
                    window.setCancelable(true)
                    enabled.forEach { it.isEnabled = true }
                    message.visibility = View.GONE
                    handle(result)
                }
            }
        }
        if (readOnly) search = worker
    }

    private fun isInsideBody(view: View): Boolean {
        var parent = view.parent
        while (parent != null) {
            if (parent === body) return true
            parent = parent.parent
        }
        return false
    }
}
