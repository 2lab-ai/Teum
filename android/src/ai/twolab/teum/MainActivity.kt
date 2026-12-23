@file:Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
package ai.twolab.teum

import android.app.Activity
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Color
import android.os.*
import android.view.*
import android.view.inputmethod.InputMethodManager
import android.widget.*
import org.json.JSONObject
import java.time.*
import java.util.*

class MainActivity : Activity() {
    internal val store by lazy { Store(this) }
    internal val prefs get() = store.prefs
    internal val media by lazy { Media(this) }
    internal val transfer by lazy { Transfer(this) { render(true) } }
    internal val english get() = prefs.getString("language", "ko") == "en"
    private val dark get() = when (prefs.getString("dark", "system")) {
        "light" -> false
        "dark" -> true
        else -> resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
    }
    internal val dialogTheme get() = if (dark) R.style.TeumDialogDark else R.style.TeumDialogLight
    internal val paper get() = if (dark) 0xff101010.toInt() else Color.WHITE
    internal val panel get() = if (dark) 0xff212121.toInt() else 0xfff5f5f5.toInt()
    internal val ink get() = if (dark) 0xfff8f8f8.toInt() else 0xff101010.toInt()
    internal val muted get() = if (dark) 0xffababab.toInt() else 0xff686868.toInt()
    internal val rule get() = if (dark) 0xff373737.toInt() else 0xffe2e2e2.toInt()
    internal val elapsed get() = if (dark) 0xff818181.toInt() else 0xffaaaaaa.toInt()
    internal val sideInset get() = 22 + ((resources.configuration.screenWidthDp - 560) / 2).coerceAtLeast(0)
    internal val danger get() = if (dark) 0xffff8989.toInt() else 0xffbb3333.toInt()

    private lateinit var root: LinearLayout
    private lateinit var scroll: ScrollView
    internal lateinit var body: LinearLayout
    internal lateinit var header: LinearLayout
    internal var tab = 0
    internal var calendar = false
    internal var yearly = false
    internal var selected = LocalDate.now()
    internal var trash = false
    internal var search: Filters? = null
    internal var pageLimit = 40
    internal var draft = ""
    internal var photos = listOf<Attachment>()
    internal var quick: EditText? = null
    internal var editorBack: (() -> Unit)? = null
    internal var currentEdit: (() -> Note)? = null
    internal var originalEdit: Note? = null
    private var undo: View? = null
    private var tutorial = -1
    private var nav: View? = null
    private var typing = false
    private var renderedAt = LocalDateTime.now()

    override fun onCreate(state: Bundle?) {
        // Like the original iOS app, a new install starts in the phone's language. Before 1.0.3 every
        // install started in Korean, so people who already use the app keep Korean.
        if (!prefs.contains("language")) {
            val korean = Locale.getDefault().language == "ko" || prefs.getBoolean("tutorial", false) ||
                store.notes().isNotEmpty()
            prefs.edit().putString("language", if (korean) "ko" else "en").apply()
        }
        setTheme(if (dark) R.style.TeumDark else R.style.TeumLight)
        super.onCreate(state)
        root = col().apply {
            isFocusableInTouchMode = true
            requestFocus()
        }
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            root.setOnApplyWindowInsetsListener { view, insets ->
                val safe = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                    or WindowInsets.Type.ime())
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom)
                // On a short phone the tabs above the keyboard would cover the line being typed.
                typing = insets.isVisible(WindowInsets.Type.ime())
                nav?.visibility = if (typing) View.GONE else View.VISIBLE
                insets
            }
        }
        setContentView(root)
        store.clean()
        Widgets.refresh(this)
        Alarms.reschedule(this)
        if (state != null) {
            tab = state.getInt("tab")
            calendar = state.getBoolean("calendar")
            yearly = state.getBoolean("yearly")
            val pending = restoreDraft(state)
            val quickDraft = pending?.optJSONObject("quick")?.let { Note.parse(it) }
            draft = quickDraft?.text.orEmpty()
            photos = quickDraft?.attachments.orEmpty()
            selected = LocalDate.ofEpochDay(state.getLong("day"))
            tutorial = state.getInt("tutorial", -1)
            render()
            pending?.optJSONObject("editor")?.let { edit ->
                val original = pending.optJSONObject("original")?.let { Note.parse(it) }
                editNote(original, Note.parse(edit))
            }
        } else if (!navigate(intent)) {
            if (!prefs.getBoolean("tutorial", false)) tutorial = 0
            render()
        }
    }

    override fun onSaveInstanceState(state: Bundle) {
        state.putInt("tab", tab)
        state.putBoolean("calendar", calendar)
        state.putBoolean("yearly", yearly)
        if (draft.isNotEmpty() || photos.isNotEmpty() || currentEdit != null) {
            val pending = JSONObject()
                .put("quick", Note(text = draft, attachments = photos).json())
                .put("editor", currentEdit?.invoke()?.json())
                .put("original", originalEdit?.json())
            persistDraft(state, pending)
        }
        state.putLong("day", selected.toEpochDay())
        state.putInt("tutorial", tutorial)
        super.onSaveInstanceState(state)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (editorBack == null) {
            val quickLink = intent.data?.host.equals("quicknote", true) || intent.getStringExtra("route") == "quicknote"
            if (search == null || !quickLink) navigate(intent)
        }
    }

    private fun navigate(intent: Intent): Boolean {
        val uri = intent.data?.takeIf { it.scheme.equals("teum", true) && it.isHierarchical }
        val route = uri?.host?.lowercase(Locale.ROOT) ?: intent.getStringExtra("route") ?: return false
        fun param(key: String) = uri?.getQueryParameter(key) ?: intent.getStringExtra(key)
        when (route) {
            "home" -> open(0)
            "dday" -> {
                val id = param("id")
                if (uri != null && !runCatching { UUID.fromString(id).toString().equals(id, true) }.getOrDefault(false))
                    return false
                open(1)
                store.ddays().firstOrNull { it.id.equals(id, true) }?.let { editDay(it) }
            }
            "notes" -> open(2)
            "note" -> {
                if (uri == null || !uri.path.isNullOrEmpty() || uri.port != -1 || uri.userInfo != null ||
                    uri.fragment != null || uri.queryParameterNames != setOf("id")) return false
                val id = CalendarEvent.noteId(uri.getQueryParameters("id").singleOrNull()) ?: return false
                val note = store.visible().firstOrNull { it.id.equals(id, true) }
                calendar = false
                open(2)
                if (note != null) editNote(note)
                else toast(t("이 기기에서 메모를 찾을 수 없어요.", "Note not found on this device."))
            }
            "settings" -> open(3)
            "alarm" -> { open(3); Alarms.open(this) }
            "daynote", "week" -> {
                selected = if (route == "week") LocalDate.now()
                    else runCatching { LocalDate.parse(param("date")) }.getOrNull()
                        ?.takeIf { it.year in 1..9999 } ?: return false
                calendar = true
                open(2)
            }
            "quicknote" -> {
                val prompt = when (param("template")) {
                    "learned" -> t("오늘 배운 것 ", "Today I learned ")
                    "grateful" -> t("오늘 감사한 것 ", "Today I'm grateful for ")
                    "accomplished" -> t("오늘 이룬 것 ", "Today I accomplished ")
                    "feeling" -> t("지금 내 기분 ", "Right now I'm feeling ")
                    else -> ""
                }
                if (draft.isEmpty()) draft = prompt
                openQuick()
            }
            "voice", "voicenote" -> {
                calendar = false
                open(2)
                // The exported Activity can receive the same URI from any other app.
                if (isVoiceTap(intent) || isPinnedVoice(intent)) root.post { if (!isFinishing && !isDestroyed) quickRecord() }
                else confirm(t("음성 메모 녹음을 시작할까요?", "Start a voice recording?"), t("녹음", "Record")) {
                    quickRecord()
                }
            }
            else -> return false
        }
        return true
    }

    internal fun open(index: Int) {
        tutorial = -1
        trash = false
        search = null
        tab = index
        pageLimit = 40
        render()
    }

    internal fun openQuick() {
        calendar = false
        open(2)
        quick?.let { focus(it) }
    }

    internal fun render(keepPosition: Boolean = false) {
        val y = if (keepPosition && ::scroll.isInitialized) scroll.scrollY else 0
        renderedAt = LocalDateTime.now()
        getSystemService(InputMethodManager::class.java)?.hideSoftInputFromWindow(root.windowToken, 0)
        root.removeAllViews()
        root.requestFocus()
        root.setBackgroundColor(paper)
        if (Build.VERSION.SDK_INT >= 30) {
            val mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
            window.insetsController?.setSystemBarsAppearance(if (dark) 0 else mask, mask)
        } else {
            window.statusBarColor = paper
            window.navigationBarColor = paper
            window.decorView.systemUiVisibility = if (dark) 0 else View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR or View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR
        }
        quick = null
        undo = null
        val titles = listOf(t("홈", "Home"), "D-Day", t("노트", "Notes"), t("설정", "Settings"))
        val side = sideInset
        header = root.add(row().pad(side, 8))
        when {
            tutorial >= 0 -> {
                header.fill(label("Teum", 29, ink, true))
                header.add(label(t("건너뛰기", "Skip"), 15, muted).pad(8, 14).tap { finishTutorial(false) }, WRAP)
            }
            trash || search != null -> {
                header.add(actionIcon("back", t("뒤로", "Back")) { open(tab) }, 48, 48)
                header.fill(label(if (trash) t("휴지통", "Trash") else t("검색", "Search"), 25, ink, true))
            }
            tab == 0 -> {
                val today = LocalDate.now()
                header.add(label(today.year.toString(), 46, ink, true).apply { maxLines = 1 }, WRAP)
                header.fill(label(today.format(java.time.format.DateTimeFormatter.ofPattern(
                    t("M월 d일 EEEE", "EEE, MMM d"), locale)), 15, muted, true).apply { gravity = Gravity.END }.pad(0, 15)
                    .tap { showDay(today) }, 12)
            }
            else -> header.fill(label(titles[tab], 32, ink, true).pad(0, 7))
        }
        scroll = root.add(ScrollView(this).apply { isFillViewport = true }, MATCH, 0, 1f)
        body = col().apply { setPadding(dp(side), dp(8), dp(side), dp(32)) }
        scroll.addView(body)
        when {
            tutorial >= 0 -> tutorialPage(tutorial)
            trash -> trashPage()
            search != null -> searchPage(search!!)
            tab == 0 -> homePage()
            tab == 1 -> dayPage()
            tab == 2 -> notePage()
            else -> settingsPage()
        }
        nav = null
        if (tutorial >= 0) tutorialActions(root, tutorial, { tutorial += it; render() }, { finishTutorial(true) })
        else {
            if (tab == 0) homeActions(root)
            val tabs = root.add(col())
            tabs.visibility = if (typing) View.GONE else View.VISIBLE
            nav = tabs
            separator(tabs)
            val nav = tabs.add(row().pad(8, 5))
            val icons = listOf("home", "day", "notes", "settings")
            val size = rowSize(titles, 12, (resources.configuration.screenWidthDp - 16) / 4 - 10)
            titles.forEachIndexed { i, title ->
                val tone = if (tab == i) ink else muted
                val cell = col().apply {
                    gravity = Gravity.CENTER
                    isSelected = tab == i
                    contentDescription = title
                }.pad(4, 4)
                cell.add(View(this).apply { background = shape(if (tab == i) ink else paper, 2) }, 18, 2)
                cell.add(View(this), 1, 5)
                cell.add(icon(icons[i], tone), 23, 23)
                cell.add(label(title, 12, tone, tab == i).oneLine(size), WRAP, top = 4)
                nav.fill(cell.tap { open(i) })
            }
        }
        if (y > 0) scroll.post { scroll.scrollTo(0, y) }
    }

    internal fun review() { tutorial = 0; render() }

    private fun finishTutorial(write: Boolean) {
        val first = !prefs.getBoolean("tutorial", false)
        prefs.edit().putBoolean("tutorial", true).apply()
        tutorial = -1
        if (first && write) openQuick() else render()
    }

    internal fun deleted(note: Note) {
        if (!store.delete(note.id)) return
        render(true)
        val line = row().apply { background = shape(ink) }.pad(15, 3)
        line.fill(label(t("휴지통으로 옮겼어요", "Moved to trash"), 14, paper))
        line.add(label(t("실행 취소", "Undo"), 15, paper, true).pad(10, 14).tap {
            if (store.restore(note.id)) render(true)
        }, WRAP)
        undo = line
        root.addView(line, root.childCount - 1)
        root.postDelayed({ if (undo === line) root.removeView(line) }, 10000)
    }

    override fun onBackPressed() {
        when {
            editorBack != null -> editorBack?.invoke()
            tutorial > 0 -> { tutorial--; render() }
            tutorial == 0 -> finishTutorial(false)
            trash || search != null -> open(tab)
            tab != 0 -> open(0)
            else -> super.onBackPressed()
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        val refocus = quick?.hasFocus() == true
        render(true)
        if (refocus) quick?.let { focus(it) }
    }

    private val clock = object : Runnable {
        override fun run() {
            if (tab == 0 && tutorial < 0) render(true)
            root.postDelayed(this, 60000 - System.currentTimeMillis() % 60000)
        }
    }
    override fun onPause() {
        root.removeCallbacks(clock)
        transfer.background()
        super.onPause()
    }
    override fun onResume() {
        super.onResume()
        VoiceService.resume(this)
        VoiceService.recover(this)
        transfer.foreground()
        root.postDelayed(clock, 60000 - System.currentTimeMillis() % 60000)
        if (editorBack == null && tab <= 1 && tutorial < 0 &&
            (renderedAt.toLocalDate() != LocalDate.now() ||
                Duration.between(renderedAt, LocalDateTime.now()).seconds >= 60)) render(true)
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        media.result(requestCode, resultCode, data)
        transfer.result(requestCode, resultCode, data)
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        media.permission(requestCode, grantResults)
    }
    override fun onDestroy() {
        VoiceService.detach(this)
        super.onDestroy()
    }
    override fun onStop() {
        media.stop()
        super.onStop()
    }
}
