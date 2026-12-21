package ai.twolab.teum

import android.app.*
import android.appwidget.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
import android.net.Uri
import android.os.Bundle
import android.text.TextPaint
import android.text.TextUtils
import android.util.Log
import android.view.View
import android.widget.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.temporal.WeekFields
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
                        val widget = WidgetImage(app, id, manager.getAppWidgetOptions(id), notes, events)
                        manager.updateAppWidget(id, widget.render(type))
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

// RemoteViews cannot host a custom View. Draw at most 600x600 pixels per instance,
// leaving the individual deep-link targets to native launcher views.
private class WidgetImage(
    val app: Context, id: Int, options: Bundle, val notes: List<Note>, val events: List<DDay>
) {
    private val settings = Store(app).prefs
    private val config = app.widgetPrefs(id)
    private val landscape = app.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
    private val width = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 150).coerceIn(120, 480).toFloat()
    private val height = options.getInt(if (landscape) AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 150).coerceIn(110, 480).toFloat()
    private val wide = width >= 220
    private val large = wide && height >= 210
    private val scale = min(2.5f, 600f / max(width, height))
    private val bitmap = Bitmap.createBitmap((width * scale).toInt(), (height * scale).toInt(), Bitmap.Config.ARGB_8888)
    private val canvas = Canvas(bitmap).apply { scale(scale, scale) }
    private val paint = TextPaint(Paint.ANTI_ALIAS_FLAG)
    private val views = RemoteViews(app.packageName, R.layout.teum_widget)
    private val now = ZonedDateTime.now()
    private val today = now.toLocalDate()
    private val slot = Core.slot(now.hour, now.minute)
    private val monday = settings.getBoolean("weekMonday", false)
    private val start = today.minusDays(Core.weekday(today.dayOfWeek.value % 7 + 1, if (monday) 2 else 1).toLong())
    private val week = List(7) { start.plusDays(it.toLong()) }
    private val weekFields = WeekFields.of(if (monday) DayOfWeek.MONDAY else DayOfWeek.SUNDAY, 1)
    private val dark = when (settings.getString("dark", "system")) {
        "dark" -> true
        "light" -> false
        else -> (app.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
    }
    private val bg = if (dark) 0xff101010.toInt() else Color.WHITE
    private val ink = if (dark) Color.WHITE else 0xff101010.toInt()
    private val muted = if (dark) 0xffababab.toInt() else 0xff686868.toInt()
    private val empty = if (dark) 0xff373737.toInt() else 0xffe2e2e2.toInt()
    private val green = 0xff21ba68.toInt()
    private val style = config.getString("style", "mono")
    private val accent = when (style) {
        "0" -> if (dark) 0xff69b2ff.toInt() else 0xff206ddd.toInt()
        "1" -> 0xff9361e9.toInt()
        "2" -> green
        "3" -> 0xffec8018.toInt()
        else -> ink
    }
    private val logged = if (style == "mono") ink else green
    private val actions = listOf(R.id.widget_left, R.id.widget_right, R.id.widget_left2, R.id.widget_right2, R.id.widget_extra)
    private val descriptions = mutableListOf<String>()
    private fun tr(ko: String, en: String) = app.local(ko, en)
    private fun enabled(key: String, default: Boolean = true) = config.getBoolean(key, default)
    private fun Note.time() = Instant.ofEpochMilli(date).atZone(now.zone)
    private fun Note.snippet() = text.trim().ifEmpty { if (attachments.any { it.kind == "audio" }) tr("음성 메모", "Voice note") else tr("첨부 파일", "Attachment") }
    private fun eventColor(event: DDay?) = event?.color?.let { runCatching { Color.parseColor(it) }.getOrNull() }
    private fun text(value: String, x: Float, y: Float, size: Float, color: Int = ink, bold: Boolean = false,
                     max: Float = width - 24f, align: Paint.Align = Paint.Align.CENTER) {
        paint.color = color
        paint.textAlign = align
        paint.textSize = size
        paint.typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        val shown = TextUtils.ellipsize(value.take(240).replace('\n',' '), paint, max, TextUtils.TruncateAt.END)
        canvas.drawText(shown.toString(), x, y - (paint.ascent() + paint.descent()) / 2, paint)
    }

    private fun dot(x: Float, y: Float, r: Float, color: Int, ring: Int? = null) {
        paint.color = color
        canvas.drawCircle(x, y, r, paint)
        if (ring != null) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = min(2f, r * .38f)
            paint.color = ring
            canvas.drawCircle(x, y, r, paint)
            paint.style = Paint.Style.FILL
        }
    }

    private fun link(route: String, target: Int = R.id.widget_single, title: String? = null) {
        val intent = if (route == "voicenote") app.voiceIntent() else Intent(app, MainActivity::class.java).setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse("teum://$route")).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (target == R.id.widget_single) views.setViewVisibility(target, View.VISIBLE)
        views.setOnClickPendingIntent(target, PendingIntent.getActivity(app, 0, intent, PendingIntent.FLAG_IMMUTABLE))
        if (title != null) views.setContentDescription(target, title)
    }

    private fun actionRows(count: Int) {
        views.setViewVisibility(R.id.widget_actions, View.VISIBLE)
        views.setViewVisibility(R.id.widget_bottom, if (count >= 4) View.VISIBLE else View.GONE)
        views.setViewVisibility(R.id.widget_extra, if (count == 5) View.VISIBLE else View.GONE)
    }

    fun render(type: Class<*>): RemoteViews {
        // Launchers may reapply a layout. Hide stale tap targets after resize or D-Day deletion.
        views.setViewVisibility(R.id.widget_single, View.GONE)
        views.setViewVisibility(R.id.widget_actions, View.GONE)
        paint.color = bg
        canvas.drawRoundRect(0f, 0f, width, height, 22f, 22f, paint)
        when (type) {
            DayWidget::class.java -> day()
            YearWidget::class.java -> year()
            QuickNoteWidget::class.java -> quick()
            DDayWidget::class.java -> dday()
            else -> weekly(type)
        }
        views.setContentDescription(R.id.widget_image, descriptions.joinToString(", "))
        views.setImageViewBitmap(R.id.widget_image, bitmap)
        return views
    }

    private fun day() {
        val todayNotes = notes.filter { it.day == today }
        val counts = IntArray(if (wide) 96 else 24)
        todayNotes.forEach { note ->
            val time = note.time()
            counts[Core.slot(time.hour, time.minute, if (wide) 15 else 60)]++
        }
        val filled = if (wide) slot else Core.slot(now.hour, now.minute, 60)
        val cols = if (wide) 16 else 6
        val rows = counts.size / cols
        val bottom = if (large) height * .58f else height - 27f
        val unit = min((width - 24) / cols, (bottom - 30) / rows)
        val percent = "${filled * 100 / counts.size}%"
        val heading = "${today.monthValue}.${today.dayOfMonth} · $percent"
        text(tr("하루", "Day"), 12f, 17f, 14f, bold = true, align = Paint.Align.LEFT)
        text(percent, width - 12f, 17f, 14f, bold = true, align = Paint.Align.RIGHT)
        text("${today.monthValue}.${today.dayOfMonth}", width / 2, 34f, 10f, muted)
        descriptions += "$heading, ${todayNotes.size} " + tr("건", "notes")
        counts.forEachIndexed { i, n ->
            val x = width / 2 + (i % cols - (cols - 1) * .5f) * unit
            val y = (39 + bottom) / 2 + (i / cols - (rows - 1) * .5f) * unit
            dot(x, y, unit * .34f, if (i < filled) ink else empty, if (n > 0) logged else null)
            if (n > 1) text(n.toString(), x, y, unit * .48f, if (i < filled) bg else ink, true)
        }
        if (large) todayNotes.take(2).forEachIndexed { i, n ->
            val stamp = n.time().format(DateTimeFormatter.ofPattern("HH:mm"))
            text("$stamp    ${n.snippet()}", 16f, bottom + 17 + i * 23, 13f, max = width - 32, align = Paint.Align.LEFT)
        }
        val write = tr("메모 쓰기", "Write a note")
        val voice = tr("음성 녹음", "Record")
        text(write, width * (if (wide) .25f else .5f), height - 16, 12f, accent, true)
        if (wide) {
            text(voice, width * .75f, height - 16, 12f, accent, true)
            actionRows(2)
            link("quicknote", actions[0], write)
            link("voicenote", actions[1], voice)
        } else link("quicknote", title = write)
    }

    private fun year() {
        val first = today.withDayOfYear(1)
        val total = today.lengthOfYear()
        val percent = "${(today.dayOfYear - 1) * 100 / total}%"
        val heading = "${today.year} · ${today.dayOfYear - 1} / $total · $percent"
        descriptions += heading
        text(tr("연도", "Year"), 12f, 20f, 15f, bold = true, align = Paint.Align.LEFT)
        text(percent, width - 12f, 20f, 13f, bold = true, align = Paint.Align.RIGHT)
        text("${today.year} · ${today.dayOfYear - 1} / $total", width / 2, 38f, 10f, muted)
        val dated = events.associateBy { it.day }
        val days = notes.mapTo(hashSetOf()) { it.day }
        val unit = min((width - 34) / 21, (height - 46) / 18)
        val x0 = width / 2 - unit * 10 + 5
        val y0 = (height + 26) / 2 - unit * 8.5f
        repeat(total) { i ->
            val date = first.plusDays(i.toLong())
            val x = x0 + i % 21 * unit
            val y = y0 + i / 21 * unit
            val sunday = date.dayOfWeek == DayOfWeek.SUNDAY
            val sat = date.dayOfWeek == DayOfWeek.SATURDAY
            val special = sunday || app.holiday(date)
            val base = when {
                date < today -> Color.argb(if (special) 204 else if (sat) 230 else 255,
                    Color.red(ink), Color.green(ink), Color.blue(ink))
                special && config.getString("sunday", "") == "2" -> 0x55df6b71
                special && config.getString("sunday", "") == "1" -> 0x55707070
                else -> empty
            }
            if (enabled("weekend", false) && ((sat && enabled("sat")) || (sunday && enabled("sun")))) {
                paint.color = if (enabled("redLine", false)) 0x66df6b71 else muted
                val line = x + unit * (if (sat) -.5f else .5f)
                if (enabled("dotted", false)) dot(line, y, .7f, paint.color)
                else canvas.drawLine(line, y - unit / 2, line, y + unit / 2, paint)
            }
            dot(x, y, unit * .32f, eventColor(dated[date]) ?: base, if (date in days) logged else null)
            if (date == today && enabled("today")) text("▼", x, y - unit * .57f, unit * .47f, accent)
            if (date.dayOfMonth == 1) {
                if (enabled("months", false)) text(date.monthValue.toString(), x0 - unit * 1.2f, y, unit * .74f, muted)
                if (enabled("first", false)) text(date.monthValue.toString(), x, y, unit * .44f, if (date < today) bg else ink)
            }
        }
    }

    private fun weekly(type: Class<*>) {
        val grouped = notes.groupBy { it.day }
        val counts = week.map { grouped[it]?.size ?: 0 }
        val chars = week.map { d -> grouped[d]?.sumOf { it.charCount } ?: 0 }
        val slots = type == WeekSlotsWidget::class.java
        val twoHourSlot = Core.slot(now.hour, now.minute, 120)
        val stats = type == WeekWidget::class.java
        val label = "${today.get(weekFields.weekBasedYear())} · W${today.get(weekFields.weekOfWeekBasedYear())}"
        val count = "${counts.sum()}" + tr("건", " notes")
        descriptions += "$label, $count"
        if (stats) {
            text(tr("주간 진행도", "Week Progress"), 12f, 18f, 14f, bold = true, align = Paint.Align.LEFT)
            text(count, width - 12f, 18f, 11f, muted, align = Paint.Align.RIGHT)
        } else text(label, width / 2, 18f, 14f, bold = true)
        if (!stats && !slots) {
            val from = start.atStartOfDay(now.zone).toEpochSecond()
            val until = start.plusDays(7).atStartOfDay(now.zone).toEpochSecond()
            val fraction = (now.toEpochSecond() - from).toFloat() / (until - from)
            val percent = "${(fraction * 100).toInt()}%"
            descriptions += percent
            text(percent, width / 2, height * .41f, min(43f, height * .23f), accent, true)
            paint.color = empty
            canvas.drawRoundRect(15f, height * .59f, width - 15, height * .59f + 7, 4f, 4f, paint)
            paint.color = accent
            canvas.drawRoundRect(15f, height * .59f, 15 + (width - 30) * fraction, height * .59f + 7, 4f, 4f, paint)
            if (wide && enabled("count")) text(count, width / 2, height * .70f, 11f, muted)

            // Match iOS WeekProgressWidget's seven per-day indicators. The
            // current day uses the real local-day fraction, which remains
            // correct across daylight-saving transitions.
            val dayStep = (width - 20f) / 7f
            val miniY = height * .78f
            val miniHeight = min(6f, height * .045f)
            week.forEachIndexed { index, date ->
                val x = 10f + dayStep * (index + .5f)
                val progress = widgetDayProgress(now, date)
                paint.color = empty
                canvas.drawRoundRect(x - dayStep * .34f, miniY, x + dayStep * .34f,
                    miniY + miniHeight, miniHeight / 2, miniHeight / 2, paint)
                if (progress > 0f) {
                    paint.color = if (date == today) accent else ink
                    canvas.drawRoundRect(x - dayStep * .34f, miniY,
                        x - dayStep * .34f + dayStep * .68f * progress,
                        miniY + miniHeight, miniHeight / 2, miniHeight / 2, paint)
                }
                val name = tr("월화수목금토일", "MTWTFSS")[date.dayOfWeek.value - 1].toString()
                text(name, x, height * .91f, if (wide) 10f else 9f,
                    if (date == today) accent else muted, date == today)
            }
        }
        val step = (width - 20) / 7
        val baseline = if (stats && wide) height - 37 else height - 17
        week.forEachIndexed { i, date ->
            val x = 10 + step * (i + .5f)
            val name = tr("월화수목금토일", "MTWTFSS")[date.dayOfWeek.value - 1].toString()
            text(name, x, baseline, if (wide) 13f else 10f, if (today == date) accent else muted, today == date)
            if (slots) {
                val u = min(step / 3.8f, (height - 65) / 4)
                repeat(12) { j ->
                    val color = when {
                        date < today || (today == date && j < twoHourSlot) -> accent
                        today == date && j == twoHourSlot -> logged
                        else -> empty
                    }
                    dot(x + (j % 3 - 1) * u, height / 2 + (j / 3 - 1.5f) * u, u * .36f, color,
                        if (date == today && j == twoHourSlot) ink else null)
                }
                if (large && enabled("count")) text(counts[i].toString(), x, 44f, 12f, muted)
            } else if (stats) {
                val shades = if (style == "mono") listOf(empty, if (dark) 0xff606060.toInt() else 0xffbcbcbc.toInt(), muted, ink)
                    else listOf(empty, 0xffa4dbc1.toInt(), 0xff50bf87.toInt(), 0xff187949.toInt())
                val color = shades[Core.intensity(chars[i]).coerceIn(0, 3)]
                if (wide) {
                    val bar = max(3f, (baseline - 54) * min(4, counts[i]) / 4)
                    paint.color = color
                    canvas.drawRoundRect(x - step / 4, baseline - 12 - bar, x + step / 4, baseline - 12, 4f, 4f, paint)
                    text(counts[i].toString(), x, baseline - 22 - bar, 11f, muted)
                } else dot(x, height / 2, step * .34f, color, if (today == date) accent else null)
            }
        }
        if (stats && wide) text("${chars.sum()}" + tr("자", " characters"), width / 2, height - 14, 11f, muted)
        link("week")
    }

    private fun quick() {
        val write = tr("메모 쓰기", "Write a note")
        val tint = if (style == "1") accent else ink
        if (wide) text(tr("빠른 메모", "Quick note"), 12f, 17f, 15f, tint, true, align = Paint.Align.LEFT)
        if (wide && enabled("templates")) {
            val labels = listOf(tr("감사한 일", "Grateful for"), tr("해낸 일", "Accomplished"), tr("배운 점", "Learned"), tr("지금 기분", "Feeling"))
            val keys = listOf("grateful", "accomplished", "learned", "feeling")
            val symbols = listOf("♥", "✓", "✦", "☺")
            actionRows(if (large) 5 else 4)
            val step = height / (if (large) 2.55f else 2f)
            labels.forEachIndexed { i, title ->
                val x = width * (.25f + .5f * (i % 2))
                val y = step * (.5f + i / 2)
                paint.color = (tint and 0x00ffffff) or 0x17000000
                canvas.drawRoundRect(x - width / 4 + 7, y - step / 2 + 7, x + width / 4 - 7, y + step / 2 - 7, 14f, 14f, paint)
                text(symbols[i], x, y - 12f, 17f, tint, true, width / 2 - 20)
                text(title, x, y + 12f, 12f, tint, true, width / 2 - 20)
                link("quicknote?template=${keys[i]}", actions[i], title)
            }
            if (large) {
                text(write, width / 2, height - step * .275f, 15f, tint, true)
                link("quicknote", actions[4], write)
            }
        } else {
            val note = if (wide) notes.firstOrNull() else null
            if (note != null) {
                var rest = note.snippet().take(400).replace('\n', ' ')
                paint.textSize = 15f
                repeat(3) { index ->
                    val end = paint.breakText(rest, true, width - 32, null)
                    text(if (index == 2) rest else rest.take(end), 16f, 35 + index * 20f, 15f, max = width - 32, align = Paint.Align.LEFT)
                    rest = rest.drop(end)
                }
                descriptions += note.snippet().take(180)
            } else text("+", width / 2, height * .38f, 38f, tint)
            if (note == null || large) {
                text(write, width / 2, height * .72f, 15f, tint, true)
                link("quicknote", title = write)
            }
        }
    }

    private fun dday() {
        val event = events.find { it.id == config.getString("event", "") }
        if (event == null) {
            val none = tr("D-Day 없음", "No D-Day")
            descriptions += none
            text(none, width / 2, height / 2, 14f, muted)
            return
        }
        descriptions += "${event.title} ${event.label} ${event.day}"
        eventColor(event)?.let { dot(width / 2 - 50f, height * .22f, 5f, it) }
        text(event.title, width / 2, height * .22f, 14f, bold = true)
        text(event.label, width / 2, height / 2, 28f, eventColor(event) ?: ink, true)
        text(event.day.toString().replace('-', '.'), width / 2, height * .78f, 12f, muted)
        link("dday?id=${event.id}")
    }
}
