package ai.twolab.teum

import android.app.*
import android.appwidget.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.util.Log
import android.view.View
import android.widget.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.time.temporal.WeekFields
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.*

class DayWidget : TeumWidget()
class YearWidget : TeumWidget()
class WeekWidget : TeumWidget()
class WeekProgressWidget : TeumWidget()
class WeekSlotsWidget : TeumWidget()
class QuickNoteWidget : TeumWidget()
class DDayWidget : TeumWidget()

private const val TICK = "ai.twolab.teum.WIDGET_TICK"
private const val WIDGET_ID = AppWidgetManager.EXTRA_APPWIDGET_ID

/** Progress for one local calendar day, with DST-safe elapsed seconds. */
internal fun widgetDayProgress(now: ZonedDateTime, day: LocalDate): Float {
    val start = day.atStartOfDay(now.zone).toEpochSecond()
    val end = day.plusDays(1).atStartOfDay(now.zone).toEpochSecond()
    return when {
        now.toLocalDate().isAfter(day) -> 1f
        now.toLocalDate().isBefore(day) -> 0f
        end <= start -> 0f
        else -> ((now.toEpochSecond() - start).toDouble() / (end - start)).toFloat().coerceIn(0f, 1f)
    }
}

abstract class TeumWidget : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == TICK) update(context) else super.onReceive(context, intent)
    }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = update(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) =
        update(context)
    override fun onDeleted(context: Context, ids: IntArray) {
        ids.forEach { context.widgetPrefs(it).edit().clear().apply() }
        update(context)
    }
    private fun update(context: Context) {
        val token = goAsync()
        Widgets.renderAsync(context) { token?.finish() }
    }
}

private fun Context.widgetPrefs(id: Int) = getSharedPreferences("widget-$id", Context.MODE_PRIVATE)
private val types = listOf(DayWidget::class.java, YearWidget::class.java, WeekWidget::class.java,
    WeekProgressWidget::class.java, WeekSlotsWidget::class.java, QuickNoteWidget::class.java, DDayWidget::class.java)

object Widgets {
    private val worker = Executors.newSingleThreadExecutor()
    private fun installed(context: Context) = types.flatMap { type ->
        AppWidgetManager.getInstance(context).getAppWidgetIds(ComponentName(context, type)).map { it to type }
    }

    fun settings(activity: Activity) {
        val entries = installed(activity).filter { it.second != DayWidget::class.java && it.second != WeekWidget::class.java }
        val dialog = AlertDialog.Builder(activity).setTitle(activity.local("위젯 설정", "Widget settings"))
        if (entries.isEmpty()) {
            dialog.setMessage(activity.local("홈 화면을 길게 누르고 위젯에서 Teum을 선택하세요. 추가한 위젯의 옵션을 여기서 바꿀 수 있어요.",
                "Long press the Home screen and choose Teum in Widgets. Configurable widgets will appear here."))
        } else {
            val manager = AppWidgetManager.getInstance(activity)
            val names = entries.map { (id, _) -> "${manager.getAppWidgetInfo(id)?.loadLabel(activity.packageManager)}  ·  $id" }
            dialog.setItems(names.toTypedArray()) { _, i ->
                activity.startActivity(Intent(activity, WidgetSetupActivity::class.java).putExtra(WIDGET_ID, entries[i].first))
            }
        }
        dialog.setNegativeButton(android.R.string.cancel, null).show()
    }

    fun refresh(context: Context) = renderAsync(context) {}

    internal fun renderAsync(context: Context, done: () -> Unit) {
        val app = context.applicationContext
        worker.execute {
            try {
                val all = installed(app)
                val manager = AppWidgetManager.getInstance(app)
                val alarms = app.getSystemService(AlarmManager::class.java)!!
                // The system's widget timer has a 30 minute floor. Only Day needs a faster tick.
                val tick = PendingIntent.getBroadcast(app, 0, Intent(app, DayWidget::class.java).setAction(TICK),
                    PendingIntent.FLAG_IMMUTABLE)
                if (all.any { it.second == DayWidget::class.java }) {
                    val step = AlarmManager.INTERVAL_FIFTEEN_MINUTES
                    val next = (System.currentTimeMillis() / step + 1) * step
                    alarms.setInexactRepeating(AlarmManager.RTC, next, step, tick)
                } else alarms.cancel(tick)
                if (all.isEmpty()) return@execute
                val store = Store(app)
                val notes = store.visible()
                val events = store.ddays()
                for ((id, type) in all) {
                    try {
                        val widget = WidgetImage(app, id, type, manager.getAppWidgetOptions(id), notes, events)
                        manager.updateAppWidget(id, widget.render())
                    } catch (e: Exception) {
                        Log.w("Teum", "Unable to update widget $id", e)
                    }
                }
            } finally {
                done()
            }
        }
    }
}

class WidgetSetupActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)
        val id = intent.getIntExtra(WIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val info = AppWidgetManager.getInstance(this).getAppWidgetInfo(id)
        if (info == null || info.provider.packageName != packageName) return finish()
        val prefs = widgetPrefs(id)
        val draft = prefs.edit()
        val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.pad(20)
        fun toggle(key: String, ko: String, en: String, default: Boolean = true) {
            body.add(CheckBox(this).apply {
                text = local(ko, en)
                isChecked = prefs.getBoolean(key, default)
                setOnCheckedChangeListener { _, value -> draft.putBoolean(key, value) }
            })
        }
        fun choices(key: String, labels: List<String>, values: List<String> = labels.indices.map { it.toString() }) {
            val group = RadioGroup(this)
            labels.forEachIndexed { i, label ->
                group.addView(RadioButton(this).apply {
                    this.id = View.generateViewId()
                    text = label
                    isChecked = prefs.getString(key, values.first()) == values[i]
                    setOnClickListener { draft.putString(key, values[i]) }
                })
            }
            body.add(group)
        }
        when (info.provider.className) {
            DDayWidget::class.java.name -> {
                val events = Store(this).ddays()
                choices("event", listOf(local("선택 안 함", "None")) + events.map { "${it.title} · ${it.day}" },
                    listOf("") + events.map { it.id })
            }
            YearWidget::class.java.name -> {
                toggle("today", "오늘 삼각형", "Mark today")
                toggle("months", "월 표시", "Show months", false)
                toggle("first", "매월 첫날 표시", "Label first days", false)
                toggle("weekend", "주말 구분선", "Weekend separators", false)
                toggle("sat", "토요일 왼쪽 선", "Before Saturday")
                toggle("sun", "일요일 오른쪽 선", "After Sunday")
                toggle("dotted", "점선", "Dotted line", false)
                toggle("redLine", "연한 빨간 구분선", "Pale red separators", false)
                choices("sunday", listOf(local("일요일 기본색", "Default Sundays"), local("회색", "Gray"), local("연한 빨강", "Pale red")))
            }
            QuickNoteWidget::class.java.name -> {
                toggle("templates", "템플릿 사용", "Use templates")
                choices("style", listOf(local("미니멀", "Minimal"), local("컬러풀", "Colorful"), local("클래식", "Elegant")))
            }
            else -> {
                toggle("count", "메모 수 표시", "Show note counts")
                choices("style", listOf(local("모노", "Mono"), local("파랑", "Blue"), local("보라", "Purple"),
                    local("초록", "Green"), local("주황", "Orange")), listOf("mono", "0", "1", "2", "3"))
            }
        }
        AlertDialog.Builder(this).setTitle(info.loadLabel(packageManager))
            .setView(ScrollView(this).apply { addView(body) })
            .setNegativeButton(android.R.string.cancel) { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .setPositiveButton(android.R.string.ok) { _, _ ->
                draft.apply()
                Widgets.refresh(this)
                setResult(RESULT_OK, Intent().putExtra(WIDGET_ID, id))
                finish()
            }.show()
    }
}

/** The iOS widget families in points, as an iPhone 17 Pro lays them out. */
private enum class Family(val width: Float, val height: Float) {
    SMALL(164f, 164f), MEDIUM(350f, 164f), LARGE(350f, 365f);
    fun fit(w: Float, h: Float) = min(w / width, h / height)
}

// RemoteViews cannot host a custom View. Draw the iOS family's picture in its own points, scale it
// to the launcher's cell, and leave the deep-link targets to native launcher views on top.
private class WidgetImage(
    val app: Context, id: Int, val type: Class<*>, options: Bundle, val notes: List<Note>, val events: List<DDay>
) {
    private val settings = Store(app).prefs
    private val config = app.widgetPrefs(id)
    private val landscape = app.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    private val width = cell(options, if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
    private val height = cell(options, if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
    private val family = when {
        type == DDayWidget::class.java -> Family.SMALL
        type == YearWidget::class.java -> Family.LARGE
        type != WeekWidget::class.java && Family.LARGE.fit(width, height) >= .72f -> Family.LARGE
        width >= height * 1.2f || (type == WeekWidget::class.java && width >= 260) -> Family.MEDIUM
        else -> Family.SMALL
    }
    private val small = family == Family.SMALL
    private val large = family == Family.LARGE
    private val fit = family.fit(width, height)
    private val left = (width - family.width * fit) / 2
    private val top = (height - family.height * fit) / 2
    private val density = app.resources.displayMetrics.density
    private val scale = min(density, 1440f / max(width, height))
    private val bitmap = Bitmap.createBitmap((width * scale).toInt(), (height * scale).toInt(), Bitmap.Config.ARGB_8888)
    private val canvas = Canvas(bitmap).apply { scale(scale, scale) }
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val views = RemoteViews(app.packageName, R.layout.teum_widget)
    private val now = ZonedDateTime.now()
    private val today = now.toLocalDate()
    private val monday = settings.getBoolean("weekMonday", false)
    private val start = today.minusDays(Core.weekday(today.dayOfWeek.value % 7 + 1, if (monday) 2 else 1).toLong())
    private val week = List(7) { start.plusDays(it.toLong()) }
    private val weekFields = WeekFields.of(if (monday) DayOfWeek.MONDAY else DayOfWeek.SUNDAY, 1)
    private val dark = when (settings.getString("dark", "system")) {
        "dark" -> true
        "light" -> false
        else -> (app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }
    // iOS semantic colours: label, secondaryLabel, systemGray at its fill opacity, and the widget background.
    private val bg = if (dark) 0xff2f2f31.toInt() else Color.WHITE
    private val ink = if (dark) Color.WHITE else Color.BLACK
    private val muted = if (dark) 0x99ebebf5.toInt() else 0x993c3c43.toInt()
    private val empty = gray(if (dark) .3f else .2f)
    private val style = config.getString("style", "mono")
    private val theme = when (style) {
        "0" -> 0xff0088ff.toInt() to 0xff5856d6.toInt()
        "1" -> 0xff5856d6.toInt() to 0xffbf5af2.toInt()
        "2" -> 0xff34c759.toInt() to 0xff30d158.toInt()
        "3" -> 0xffff9500.toInt() to 0xffff6b35.toInt()
        else -> ink(.77f) to ink
    }
    private val mono = theme.second == ink
    private val accent = if (mono) ink else theme.first
    private val areas = listOf(R.id.widget_area0, R.id.widget_area1, R.id.widget_area2, R.id.widget_area3, R.id.widget_area4, R.id.widget_area5)
    private val taps = listOf(R.id.widget_tap0, R.id.widget_tap1, R.id.widget_tap2, R.id.widget_tap3, R.id.widget_tap4, R.id.widget_tap5)
    private var links = 0
    private val descriptions = mutableListOf<String>()
    private val locale = Locale.forLanguageTag(tr("ko", "en"))

    /** The cell's size in dp. Some launchers report nothing, or zero, until the first resize. */
    private fun cell(options: Bundle, key: String) = (options.getInt(key).takeIf { it > 0 } ?: 164).coerceIn(80, 1200).toFloat()
    private fun tr(ko: String, en: String) = app.local(ko, en)
    private fun ink(alpha: Float) = ink and 0xffffff or ((alpha * 255).toInt() shl 24)
    private fun gray(alpha: Float) = 0x8e8e93 or ((alpha * 255).toInt() shl 24)
    private fun enabled(key: String, default: Boolean = true) = config.getBoolean(key, default)
    private fun Note.time() = Instant.ofEpochMilli(date).atZone(now.zone)
    private fun Note.audio() = attachments.any { it.kind == "audio" }
    private fun Note.snippet() = text.trim().ifEmpty { if (audio()) tr("음성 메모", "Voice note") else tr("첨부 파일", "Attachment") }
    private fun weekday(date: LocalDate) = tr("월화수목금토일", "MTWTFSS")[date.dayOfWeek.value - 1].toString()
    private fun format(pattern: String) = now.format(DateTimeFormatter.ofPattern(pattern, locale))
    private fun eventColor(event: DDay?) = event?.color?.let { runCatching { Color.parseColor(it) }.getOrNull() }

    private fun font(size: Float, color: Int, weight: Int) {
        paint.color = color
        paint.textSize = size
        paint.typeface = if (Build.VERSION.SDK_INT >= 28) Typeface.create(Typeface.DEFAULT, weight, false)
            else if (weight >= 600) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }

    /** One line on [baseline]. A label that nearly fits shrinks to fit; anything longer truncates. Returns its width. */
    private fun text(value: String, x: Float, baseline: Float, size: Float, color: Int = ink, weight: Int = 400,
                     max: Float = 290f, align: Paint.Align = Paint.Align.LEFT, shrink: Boolean = true): Float {
        font(size, color, weight)
        val line = value.take(240).replace('\n', ' ')
        val room = max / paint.measureText(line)
        if (shrink && room >= .8f && room < 1f) paint.textSize = size * room
        val shown = TextUtils.ellipsize(line, paint, max, TextUtils.TruncateAt.END).toString()
        paint.textAlign = align
        canvas.drawText(shown, x, baseline, paint)
        paint.textAlign = Paint.Align.LEFT
        return paint.measureText(shown)
    }
    private fun right(value: String, x: Float, baseline: Float, size: Float, color: Int = ink, weight: Int = 400, max: Float = 200f) =
        text(value, x, baseline, size, color, weight, max, Paint.Align.RIGHT)
    private fun center(value: String, x: Float, baseline: Float, size: Float, color: Int = ink, weight: Int = 400, max: Float = 290f) =
        text(value, x, baseline, size, color, weight, max, Paint.Align.CENTER)

    private fun paragraph(value: String, x: Float, y: Float, width: Float, size: Float, lines: Int) {
        font(size, ink, 400)
        val body = value.take(400)
        val layout = StaticLayout.Builder.obtain(body, 0, body.length, paint, width.toInt()).setMaxLines(lines)
            .setEllipsize(TextUtils.TruncateAt.END).setIncludePad(false).build()
        canvas.save()
        canvas.translate(x, y)
        layout.draw(canvas)
        canvas.restore()
    }

    private fun dot(x: Float, y: Float, r: Float, color: Int) {
        paint.color = color
        canvas.drawCircle(x, y, r, paint)
    }
    private fun ring(x: Float, y: Float, r: Float, color: Int, stroke: Float) {
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = stroke
        dot(x, y, r, color)
        paint.style = Paint.Style.FILL
    }
    private fun box(l: Float, t: Float, r: Float, b: Float, radius: Float, color: Int) {
        paint.color = color
        canvas.drawRoundRect(l, t, r, b, radius, radius, paint)
    }
    private fun outline(l: Float, t: Float, r: Float, b: Float, radius: Float, color: Int) {
        paint.style = Paint.Style.STROKE
        paint.strokeWidth = 1f
        box(l, t, r, b, radius, color)
        paint.style = Paint.Style.FILL
    }
    /** Runs [draw] with the theme's left-to-right gradient instead of a flat colour. */
    private fun themed(l: Float, r: Float, draw: () -> Unit) {
        paint.shader = LinearGradient(l, 0f, r, 0f, theme.first, theme.second, Shader.TileMode.CLAMP)
        draw()
        paint.shader = null
    }
    private fun bar(l: Float, t: Float, r: Float, b: Float, radius: Float, fraction: Float) {
        box(l, t, r, b, radius, empty)
        val end = l + (r - l) * fraction
        if (fraction > 0) themed(l, end) { box(l, t, end, b, min(radius, (end - l) / 2), ink) }
    }
    private fun icon(id: Int, x: Float, y: Float, size: Float, color: Int = ink) {
        val drawable = app.getDrawable(id)!!.mutate()
        drawable.setTint(color)
        drawable.setBounds(0, 0, 24, 24)
        canvas.save()
        canvas.translate(x - size / 2, y - size / 2)
        canvas.scale(size / 24, size / 24)
        drawable.draw(canvas)
        canvas.restore()
    }

    /** Opens [route] from a rectangle of the picture, in points. Without one, the whole widget is the target. */
    private fun link(route: String, title: String? = null, area: RectF? = null) {
        val intent = if (route == "voicenote") app.voiceIntent() else Intent(app, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse("teum://$route")).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = taps[links]
        val frame = areas[links++]
        views.setViewVisibility(frame, View.VISIBLE)
        if (area == null) views.setViewPadding(frame, 0, 0, 0, 0) else {
            fun px(dp: Float) = (max(0f, dp) * density).toInt()
            views.setViewPadding(frame, px(left + area.left * fit), px(top + area.top * fit),
                px(width - left - area.right * fit), px(height - top - area.bottom * fit))
        }
        views.setOnClickPendingIntent(tap, PendingIntent.getActivity(app, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        if (title != null) views.setContentDescription(tap, title)
    }

    fun render(): RemoteViews {
        // Launchers may reapply a layout. Hide stale tap targets after resize or D-Day deletion.
        areas.forEach { views.setViewVisibility(it, View.GONE) }
        val quick = type == QuickNoteWidget::class.java
        if (dark && !quick) paint.shader = LinearGradient(0f, 0f, 0f, height, 0xff373739.toInt(), 0xff282829.toInt(), Shader.TileMode.CLAMP)
        box(0f, 0f, width, height, 28f, if (quick && dark) 0xff141415.toInt() else bg)
        paint.shader = null
        if (quick) quickStyle()
        canvas.translate(left, top)
        canvas.scale(fit, fit)
        when (type) {
            DayWidget::class.java -> day()
            YearWidget::class.java -> year()
            WeekWidget::class.java -> weekRecord()
            WeekProgressWidget::class.java -> weekProgress()
            WeekSlotsWidget::class.java -> weekSlots()
            QuickNoteWidget::class.java -> quick()
            else -> dday()
        }
        views.setContentDescription(R.id.widget_image, descriptions.joinToString(", "))
        views.setImageViewBitmap(R.id.widget_image, bitmap)
        return views
    }

    private fun day() {
        val todayNotes = notes.filter { it.day == today }
        val counts = IntArray(if (small) 24 else 96)
        val minutes = if (small) 60 else 15
        todayNotes.forEach { note -> note.time().let { counts[Core.slot(it.hour, it.minute, minutes)]++ } }
        val filled = Core.slot(now.hour, now.minute, minutes)
        val percent = "${filled * 100 / counts.size}%"
        val edge = if (small) 134.3f else 319.7f
        val size = if (large) 20f else 16f
        val head = if (large) 49f else 45f
        descriptions += "${today.monthValue}.${today.dayOfMonth} · $percent, ${todayNotes.size} " + tr("건", "notes")
        val titleEnd = 30 + text(tr("하루", "Day"), 30f, head, size, weight = 600)
        right(percent, edge, head, size, muted)
        val streak = if (small) 0 else Core.streak(notes, today).current
        if (streak > 0) {
            font(size * .8f, ink, 700)
            val flame = paint.measureText("🔥")
            val l = titleEnd + 8
            box(l, head - size * .94f, l + 16 + flame + paint.measureText("$streak"), head + size * .27f, 6f, ink(.1f))
            text("🔥", l + 6, head - size * .05f, size * .8f)
            text("$streak", l + 10 + flame, head - size * .05f, size * .8f, weight = 700)
        }

        val columns = if (small) 6 else 16
        val dot = if (small) 12.4f else if (large) 12.5f else 10f
        val step = if (small) 18.4f else if (large) 18.47f else 13f
        val x0 = if (small) 36.2f else if (large) 36.3f else 77.3f
        val y0 = if (small) 63.5f else if (large) 68.3f else 58.3f
        counts.forEachIndexed { i, n ->
            val x = x0 + i % columns * step
            val y = y0 + i / columns * step
            dot(x, y, dot / 2, if (i < filled || n > 0) ink else empty)
            if (n > 0) {
                val inner = max(.75f, dot * .08f)
                ring(x, y, (dot - inner) / 2, bg, inner)
                ring(x, y, dot / 2, ink, max(1f, dot * .1f))
                if (n > 1) center("$n", x, y + dot * .145f, dot * .4f, bg, 700)
            }
        }

        if (large && todayNotes.isNotEmpty()) {
            text(tr("최근 노트", "Recent Notes"), 34f, 190f, 12f, muted)
            var y = 201.3f
            todayNotes.take(2).forEach { note ->
                val end = y + if (note.audio()) 39.3f else 26.4f
                box(30f, y, 319.7f, end, 6f, ink(.05f))
                text(note.time().format(DateTimeFormatter.ofPattern("HH:mm")), 34f, y + 16.6f, 11f, muted)
                text(note.snippet(), 82f, y + 17f, 12f, max = 230f, shrink = false)
                if (note.audio()) {
                    icon(R.drawable.ic_mic, 86f, y + 28.7f, 9.5f)
                    text(tr("오디오", "Audio"), 94f, y + 32f, 9f)
                }
                y = end + 6
            }
            if (todayNotes.size > 2) text(tr("+ ${todayNotes.size - 2}개 더", "+ ${todayNotes.size - 2} more"), 34f, y + 10, 11f, muted)
        }

        val foot = if (small) 143.7f else if (large) 332.5f else 143.2f
        text(tr(" ${todayNotes.size}개 노트", if (todayNotes.size == 1) " 1 note" else " ${todayNotes.size} notes"), 30 + text("📝", 30f, foot, 11f), foot, 11f, muted)
        val voices = todayNotes.count { it.audio() }
        right("🎙️", edge - 4 - right("$voices", edge, foot, 11f, if (voices > 0) ink else muted), foot, 11f)

        val write = tr("메모 쓰기", "Write a note")
        if (small) link("quicknote", write) else {
            link("quicknote", write, RectF(-left / fit, -top / fit, 175f, family.height + top / fit))
            link("voicenote", tr("음성 녹음", "Record"), RectF(175f, -top / fit, family.width + left / fit, family.height + top / fit))
        }
    }

    private fun year() {
        val first = today.withDayOfYear(1)
        val total = today.lengthOfYear()
        val percent = "${(today.dayOfYear - 1) * 100 / total}%"
        descriptions += "${today.year} · ${today.dayOfYear - 1} / $total · $percent"
        text(tr("${today.year}년", "${today.year} Year"), 30.5f, 46f, 17f, weight = 600)
        right(percent, 319f, 44f, 12f)
        val dated = events.associateBy { it.day }
        val days = notes.mapTo(hashSetOf()) { it.day }
        val step = 14.08f
        val dot = 8.05f
        repeat(total) { i ->
            val date = first.plusDays(i.toLong())
            val x = 34f + i % 21 * step
            val y = 77.2f + i / 21 * step
            val sunday = date.dayOfWeek == DayOfWeek.SUNDAY
            val sat = date.dayOfWeek == DayOfWeek.SATURDAY
            val tint = when (config.getString("sunday", "")) { "1" -> 0x8e8e93 to 1f; "2" -> 0xff383c to .3f; else -> null }
            val base = when {
                date < today -> ink(.36f)
                tint != null && (sunday || app.holiday(date)) -> tint.first or ((tint.second * 255).toInt() shl 24)
                tint != null && sat -> tint.first or ((tint.second * 127).toInt() shl 24)
                else -> empty
            }
            if (enabled("weekend", false) && ((sat && i % 21 > 0 && enabled("sat")) || (sunday && i % 21 < 20 && enabled("sun")))) {
                val line = x + step * (if (sat) -.5f else .5f)
                val color = if (enabled("redLine", false)) 0x4dff383c else gray(if (dark) .4f else .6f)
                if (enabled("dotted", false)) for (k in -1..1) dot(line, y + k * dot / 3, .6f, color)
                else box(line - .5f, y - dot / 2, line + .5f, y + dot / 2, 0f, color)
            }
            val noted = date in days
            val event = dated[date]
            val color = eventColor(event)
            dot(x, y, dot / 2 * if (noted) 1f else .84f, color ?: base)
            if (noted) dot(x, y, dot / 2 * if (color == null) 1f else .66f, ink)
            if (event != null) (dot * .575f).let { outline(x - it, y - it, x + it, y + it, dot * .15f, ink) }
            if (date == today && enabled("today")) {
                paint.color = ink
                canvas.drawPath(Path().apply {
                    moveTo(x, y - dot * .575f)
                    lineTo(x - dot * .225f, y - dot * .925f)
                    lineTo(x + dot * .225f, y - dot * .925f)
                    close()
                }, paint)
            }
            if (date.dayOfMonth == 1) {
                if (enabled("months", false)) center(date.monthValue.toString(), 23f, y + 2.8f, 8f, muted)
                if (enabled("first", false)) {
                    dot(x + dot * .35f, y - dot * .35f, dot * .3f, ink)
                    center("1", x + dot * .35f, y - dot * .2f, dot * .4f, bg, 700)
                }
            }
        }
        if (today !in days) text(tr("오늘 하루를 기록해보세요", "Record today's moments"), 30f, 338f, 9f, muted)
    }

    private val grouped by lazy { notes.groupBy { it.day } }
    private val counts by lazy { week.map { grouped[it]?.size ?: 0 } }
    private val weekNumber = today.get(weekFields.weekOfWeekBasedYear())
    private val weekTitle get() = today.get(weekFields.weekBasedYear()).let { tr("${it}년 ${weekNumber}주차", "$it Week $weekNumber") }
    private fun noteCount(count: Int) = tr("노트 ${count}개", if (count == 1) "1 note" else "$count notes")
    private val weekNotes get() = noteCount(counts.sum())
    private val weekElapsed by lazy {
        val from = start.atStartOfDay(now.zone).toEpochSecond()
        val until = start.plusDays(7).atStartOfDay(now.zone).toEpochSecond()
        (now.toEpochSecond() - from).toFloat() / (until - from)
    }
    private val weekLeft get() = ((1 - weekElapsed) * 168).toInt().let {
        if (it < 24) tr("${it}시간 남음", "$it hours left") else tr("${it / 24}일 ${it % 24}시간 남음", "${it / 24}d ${it % 24}h left")
    }

    private fun weekRecord() {
        val chars = week.map { d -> grouped[d]?.sumOf { it.charCount } ?: 0 }
        descriptions += "$weekTitle, $weekNotes"
        fun strength(i: Int) = ink(floatArrayOf(.75f, .78f, .89f, 1f)[Core.intensity(chars[i]).coerceIn(0, 3)])
        val title = tr("주간 진행도", "Week Progress")
        if (small) {
            title.split(' ').forEachIndexed { i, word -> text(word, 34f, 49.9f + i * 20.3f, 17f, weight = 600, max = 62f) }
            right(weekNotes, 130.3f, 58.7f, 12f, muted, max = 44f)
            week.forEachIndexed { i, date ->
                val x = 39.2f + i * 14.33f
                dot(x, 87.5f, 5.15f, if (counts[i] > 0) strength(i) else gray(if (date <= today) .3f else .1f))
                if (date == today) ring(x, 87.5f, 6.65f, ink, 1f)
                center(weekday(date), x, 106.2f, 10f, if (date.dayOfWeek == DayOfWeek.SUNDAY) ink else muted)
            }
        } else {
            text(title, 34f, 44.5f, 17f, weight = 600)
            right(weekNotes, 315.7f, 44f, 12f, muted)
            week.forEachIndexed { i, date ->
                val l = 34 + i * 41.4f
                box(l, 56f, l + 33.4f, 116f, 4f, empty)
                if (counts[i] > 0) {
                    box(l, 116f - min(60f, counts[i] * 15f), l + 33.4f, 116f, 4f, if (date == today) ink else strength(i))
                    center("${counts[i]}", l + 16.7f, 108.8f, 12f, bg, 700)
                }
                center(weekday(date), l + 16.7f, 131.6f, 12f, if (date == today || date.dayOfWeek == DayOfWeek.SUNDAY) ink else muted,
                    if (date == today) 700 else 400)
            }
            text(tr("이번 주 ${chars.sum()}자", "${chars.sum()} characters this week"), 34f, 150f, 11f, muted)
        }
        link("week")
    }

    private fun weekProgress() {
        val percent = "${(weekElapsed * 100).toInt()}%"
        descriptions += "$weekTitle, $weekNotes, $percent"
        val title = tr("${weekNumber}주차", "Week $weekNumber")
        when (family) {
            Family.SMALL -> {
                text(title, 34f, 67.2f, 16f, weight = 700, max = 58f)
                right(percent, 130f, 67.2f, 16f, weight = 700)
                bar(34f, 79.3f, 130.3f, 87.3f, 4f, weekElapsed)
                text(format("EEE HH:mm"), 34f, 108.2f, 14f, muted, 500, 96f)
            }
            Family.MEDIUM -> {
                text(title, 24f, 57.7f, 17f, weight = 600)
                right(tr("$percent 완료", "$percent complete"), 326.3f, 57.3f, 15f, muted)
                week.forEachIndexed { i, date ->
                    val x = 43 + i * 44f
                    center(weekday(date), x, 84f, 11f, muted)
                    if (date < today) box(x - 20, 91f, x + 20, 97f, 3f, ink)
                    else bar(x - 20, 91f, x + 20, 97f, 3f, widgetDayProgress(now, date))
                }
                text(weekLeft, 24f, 120.2f, 12f, muted)
                if (enabled("count")) right(weekNotes, 326.3f, 120.2f, 12f, muted)
            }
            Family.LARGE -> {
                text(weekTitle, 24f, 50.3f, 22f, weight = 700)
                var x = 23f
                week.forEach { date ->
                    val r = if (date == today) 20f else 18f
                    x += r
                    center(weekday(date), x, 88.7f, 12f, muted, 700)
                    dot(x, 118.3f, 18f, if (date < today) ink else if (date == today) accent else gray(.3f))
                    if (date == today) themed(x - 22, x + 22) { ring(x, 118.3f, 21.5f, ink, 2f) }
                    center("${date.dayOfMonth}", x, 123.3f, 14f,
                        if (date > today) ink else if (date < today || mono) bg else Color.WHITE, 500)
                    x += r + 8
                }
                bar(23f, 158.3f, 327f, 170.3f, 6f, weekElapsed)
                text(percent, 24f, 201.7f, 24f, weight = 700)
                val stamp = format(tr("M월 d일 EEEE, a h:mm", "EEEE, MMMM d, h:mm a"))
                font(17f, ink, 600)
                val l = 175 - min(300f, paint.measureText(stamp)) / 2
                text(stamp, l, 244f, 17f, weight = 600, max = 300f)
                text(weekLeft, l, 265.6f, 15f, muted)
                if (enabled("count")) {
                    icon(R.drawable.widget_notes, 33.3f, 298.3f, 19f, muted)
                    text(tr("이번 주 노트: ${counts.sum()}개", "This week's notes: ${counts.sum()}"), 52f, 302.8f, 12f, muted)
                }
            }
        }
        link("week")
    }

    // iOS lays these seven days out wider than the widget and clips both ends. Here all seven fit.
    private fun weekSlots() {
        descriptions += "$weekTitle, $weekNotes"
        val current = Core.slot(now.hour, now.minute, 120)
        val step = if (small) 21.1f else 46f
        val x0 = if (small) 18.7f else 37f
        val y = if (small) 81f else 92f
        val dot = if (small) 4f else 8f
        val pitch = if (small) 4.6f else 10f
        text(weekTitle, if (small) 10f else 18f, if (small) 57f else 49f, if (small) 12f else 20f, weight = 700)
        week.forEachIndexed { i, date ->
            val x = x0 + i * step
            val isToday = date == today
            if (isToday) {
                val w = step / 2
                val h = if (small) 11f else 23f
                val radius = if (small) 4f else 8f
                box(x - w, y - h, x + w, y + h, radius, ink(.05f))
                outline(x - w, y - h, x + w, y + h, radius, ink(.4f))
            }
            repeat(12) { j ->
                val dx = x + (j % 4 - 1.5f) * pitch
                val dy = y + (j / 4 - 1) * pitch
                if (date > today || (isToday && j > current)) dot(dx, dy, dot / 2, empty)
                else if (isToday && j == current) dot(dx, dy, dot / 2 + if (small) .5f else 1f, accent)
                else themed(dx - dot / 2, dx + dot / 2) { dot(dx, dy, dot / 2, ink) }
            }
            val color = if (isToday) ink else muted
            val weight = if (isToday) 700 else 400
            if (small) center(weekday(date), x, 104f, 9f, color, weight) else {
                center("${weekday(date)} ${date.dayOfMonth}", x, 134f, 11f, color, weight, step)
                if (enabled("count")) center(noteCount(counts[i]), x, 152f, 10f, muted, max = step - 4)
            }
        }
        if (small) text("${weekday(today)} ${today.dayOfMonth} • $weekLeft", 10f, 120f, 10f, muted, max = 144f)
        link("week")
    }

    private fun quickStyle() {
        when (style) {
            "1" -> {
                paint.shader = LinearGradient(0f, 0f, width, height, 0x1acb30e0, 0x1a0088ff, Shader.TileMode.CLAMP)
                box(0f, 0f, width, height, 28f, ink)
                paint.shader = null
            }
            "2" -> box(0f, 0f, width, height, 28f, 0x0d000000)
        }
    }

    private fun quick() {
        val write = tr("메모 쓰기", "Write a note")
        val note = notes.firstOrNull()
        // As on iOS: a medium widget offers plain writing only when it has neither templates nor a note to show.
        if (small || (!large && note == null && !enabled("templates"))) link("quicknote", write)
        if (small) {
            if (!dark) paint.setShadowLayer(3f, 0f, 2f, 0x1a000000)
            box(14f, 14f, 150f, 150f, 24f, if (dark) 0xff262626.toInt() else Color.WHITE)
            paint.clearShadowLayer()
            text(tr("한 줄 쓰기…", "Tap to write…"), 28f, 87.4f, 15f, if (dark) 0xff999999.toInt() else 0xff666666.toInt(), max = 86f)
            icon(R.drawable.widget_write, 128f, 81.5f, 20f, if (dark) 0xffb3b3b3.toInt() else 0xff4d4d4d.toInt())
            return
        }
        val length = note?.let { tr("${it.charCount}자", "${it.charCount} chars") }
        val title = tr("빠른 노트", "Quick Note")
        val templates = listOf("grateful", "accomplished", "learned", "feeling")
        val icons = listOf(R.drawable.widget_grateful, R.drawable.widget_done, R.drawable.widget_learned,
            if (dark) R.drawable.widget_feeling_dark else R.drawable.widget_feeling)
        val soft = if (dark) 0x0febebf5 else 0x0f3c3c43
        if (!large) {
            text(title, 34f, if (note == null) 50f else 43.5f, 17f, weight = 600)
            if (note != null) {
                val stamp = note.time().format((if (note.day == today) DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)
                    else DateTimeFormatter.ofLocalizedDateTime(FormatStyle.SHORT)).withLocale(locale))
                val end = 34 + text("$length • ", 34f, 62.8f, 12f, muted)
                if (note.audio()) icon(R.drawable.ic_mic, end + 5, 58.5f, 11f, muted)
                text(if (note.audio()) "• $stamp" else stamp, end + if (note.audio()) 13 else 0, 62.8f, 12f, muted, max = 180f)
            }
            icon(R.drawable.widget_write, 303f, 47f, 27f)
            if (enabled("templates")) {
                val labels = listOf(tr("감사", "Grateful"), tr("완료", "Done"), tr("배움", "Learned"), tr("기분", "Feeling"))
                labels.forEachIndexed { i, label ->
                    val l = 34 + i * 72.43f
                    box(l, 79f, l + 64.4f, 136f, 8f, soft)
                    icon(icons[i], l + 32.2f, 98f, 24f)
                    center(label, l + 32.2f, 124f, 11f, muted, max = 58f)
                    link("quicknote?template=${templates[i]}", label, RectF(l, 79f, l + 64.4f, 136f))
                }
            } else if (note != null) {
                paragraph(note.snippet(), 34f, 78f, 282f, 12f, 3)
                descriptions += note.snippet().take(180)
            } else {
                box(34f, 79f, 315.7f, 132f, 8f, soft)
                text(tr("쓰기를 시작하려면 탭하세요", "Tap to start writing"), 50f, 111.5f, 17f, muted, max = 215f)
                icon(R.drawable.widget_go, 290f, 105.5f, 20f)
            }
            return
        }
        // iOS overflows here: its title and write button are cut off. Tighter rows show every part.
        text(title, 34f, 45f, 22f, weight = 700)
        text(now.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(locale)), 34f, 62f, 12f, muted)
        icon(R.drawable.widget_write, 300f, 45f, 34f)
        var y = 74f
        if (enabled("templates")) {
            val labels = listOf(tr("감사한 일", "What I'm grateful for"), tr("오늘 한 일", "What I accomplished"),
                tr("오늘 배운 것", "What I learned today"), tr("지금 기분", "How I'm feeling"))
            labels.forEachIndexed { i, label ->
                box(34f, y, 315.7f, y + 40, 10f, soft)
                icon(icons[i], 64f, y + 20, 23f)
                text(label, 87f, y + 26, 17f, max = 195f)
                icon(R.drawable.widget_open, 296f, y + 20, 12f, muted)
                link("quicknote?template=${templates[i]}", label, RectF(34f, y, 315.7f, y + 40))
                y += 46
            }
        }
        if (note != null) {
            text(tr("마지막 노트", "Last note"), 34f, y + 12, 12f, muted)
            right(length!!, 315.7f, y + 12, 12f, muted)
            val lines = if (enabled("templates")) 1 else 4
            box(34f, y + 18, 315.7f, y + 34 + lines * 14, 8f, soft and 0xffffff or 0x08000000)
            paragraph(note.snippet(), 46f, y + 26, 258f, 12f, lines)
            descriptions += note.snippet().take(180)
        }
        box(34f, 314f, 315.7f, 350f, 12f, ink)
        val label = tr("지금 작성", "Write now")
        font(17f, bg, 500)
        val w = paint.measureText(label)
        text(label, 175 - (w + 28) / 2, 338f, 17f, bg, 500)
        icon(R.drawable.widget_go, 175 + (w + 28) / 2 - 10, 332f, 20f, bg)
        link("quicknote", write, RectF(34f, 314f, 315.7f, 350f))
    }

    private fun dday() {
        val event = events.find { it.id == config.getString("event", "") }
        val title = event?.title ?: tr("제목 없음", "No Title")
        val label = event?.label ?: tr("D-day 없음", "No D-day")
        descriptions += if (event == null) label else "$title $label ${event.day}"
        eventColor(event)?.let { dot(25f, 36.7f, 7f, it) }
        center(title, 82f, 59.2f, 17f, weight = 600, max = 116f)
        center(label, 82f, 94.3f, 24f, weight = 700, max = 132f)
        center(event?.day?.toString()?.replace('-', '.') ?: "--.--.--", 82f, 119.3f, 12f, muted)
        if (event != null) link("dday?id=${event.id}")
    }
}
