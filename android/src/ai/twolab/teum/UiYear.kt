package ai.twolab.teum

import android.graphics.Canvas
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import android.view.ViewConfiguration
import android.widget.LinearLayout
import java.time.LocalDate

internal fun MainActivity.showDay(date: LocalDate, annual: Boolean = false) {
    selected = date
    calendar = true
    yearly = annual
    open(2)
}

/** Identical geometry on Home and Notes. Keyboard navigation opens the native picker. */
internal fun MainActivity.yearMap(parent: LinearLayout, first: LocalDate, written: Set<LocalDate>,
    events: Set<LocalDate>, selectedDay: LocalDate? = null, jump: (LocalDate) -> Unit) {
    val today = LocalDate.now()
    val dates = List(first.lengthOfYear()) { first.plusDays(it.toLong()) }
    val widthDp = resources.configuration.screenWidthDp - sideInset * 2
    fun heightFor(cols: Int) = widthDp * ((dates.size + cols - 1) / cols) / cols
    // On a short phone use smaller dots, so the numbers under the year stay above the buttons.
    val room = (resources.configuration.screenHeightDp - 475).coerceIn(130, 290)
    val cols = listOf(if (widthDp < 316) 23 else 25, 27, 29, 31).let { all ->
        all.firstOrNull { heightFor(it) <= room } ?: all.last() }
    val rows = (dates.size + cols - 1) / cols
    val heightDp = heightFor(cols)
    val recordedInk = ink
    val past = elapsed
    val empty = rule
    val subtle = muted
    val stroke = resources.displayMetrics.density
    val slop = ViewConfiguration.get(this).scaledTouchSlop
    parent.add(object : View(this) {
        private val brush = Paint(Paint.ANTI_ALIAS_FLAG)
        private var touched = -1
        private var startX = 0f
        private var startY = 0f
        init {
            isFocusable = true
            isClickable = true
            contentDescription = t("연간 기록, 날짜 선택", "Year in review, pick a date")
        }
        override fun onDraw(canvas: Canvas) {
            val dx = width.toFloat() / cols
            val dy = height.toFloat() / rows
            val size = minOf(dx, dy)
            dates.forEachIndexed { i, date ->
                val x = (i % cols + .5f) * dx
                val y = (i / cols + .5f) * dy
                val marked = date in written
                brush.style = Paint.Style.FILL
                brush.color = if (marked) recordedInk else if (date < today) past else empty
                canvas.drawCircle(x, y, size * if (marked) .26f else .205f, brush)
                brush.style = Paint.Style.STROKE
                brush.strokeWidth = stroke
                brush.color = recordedInk
                if (date in events) {
                    val half = size * .425f
                    canvas.drawRoundRect(x-half, y-half, x+half, y+half, stroke, stroke, brush)
                }
                if (date == today || date == selectedDay) {
                    brush.strokeWidth = stroke * if (date == selectedDay) 1.55f else 1.2f
                    if (date == today && selectedDay != null && date != selectedDay) brush.color = subtle
                    val radius = size * if (date in events) .30f else .395f
                    canvas.drawCircle(x, y, radius, brush)
                }
            }
        }
        override fun onTouchEvent(event: MotionEvent): Boolean {
            when (event.actionMasked) {
                MotionEvent.ACTION_DOWN -> {
                    startX = event.x
                    startY = event.y
                }
                MotionEvent.ACTION_UP -> {
                    if (event.x >= 0 && event.x < width && event.y >= 0 && event.y < height &&
                        kotlin.math.abs(event.x - startX) <= slop && kotlin.math.abs(event.y - startY) <= slop) {
                        touched = (event.y * rows / height).toInt() * cols + (event.x * cols / width).toInt()
                        if (touched in dates.indices) performClick()
                        touched = -1
                    }
                }
            }
            return true
        }
        override fun performClick(): Boolean {
            super.performClick()
            if (touched in dates.indices) jump(dates[touched])
            else pickDate(selectedDay ?: today, jump)
            return true
        }
    }, h = heightDp.coerceIn(130, 290))
    val legend = parent.add(row(), top = 8)
    val names = listOf(t("기록", "Logged"), t("오늘", "Today"), "D-Day")
    val size = rowSize(names, 12, (widthDp - 38 - 3 * 14) / 3)
    fun key(text: String, fill: Int, border: Int?, radius: Int, start: Int) {
        legend.add(View(this).apply { background = shape(fill, radius, border) }, 9, 9, left = start)
        legend.add(label(text, 12, muted).oneLine(size), WRAP, left = 5)
    }
    key(names[0], recordedInk, null, 5, 2)
    key(names[1], paper, recordedInk, 5, 18)
    key(names[2], paper, recordedInk, 1, 18)
}

internal fun MainActivity.yearGrid(all: List<Note>) {
    fun jump(date: LocalDate) {
        selected = date
        pageLimit = 40
        render()
    }
    val first = selected.withDayOfYear(1)
    val today = LocalDate.now()
    val title = body.add(row(), top = 8)
    title.add(actionIcon("back", t("이전 해", "Previous year")) { jump(selected.minusYears(1)) }, 48, 48)
    title.fill(label(selected.year.toString(), 19, ink, true).apply {
        gravity = android.view.Gravity.CENTER
    }.pad(0, 10).tap { pickDate(selected, ::jump) })
    title.add(actionIcon("next", t("다음 해", "Next year")) { jump(selected.plusYears(1)) }, 48, 48)
    title.add(label(t("오늘", "Today"), 14, ink, true).pad(6, 16).tap { jump(today) }, WRAP)
    val notes = all.groupBy { it.day }
    val events = store.ddays().groupBy { it.day }
    val daysWritten = notes.keys.count { it.year == selected.year }
    val remaining = when {
        selected.year < today.year -> 0
        selected.year > today.year -> selected.lengthOfYear()
        else -> selected.lengthOfYear() - today.dayOfYear
    }
    body.add(label(t("남은 날 ${remaining}일   ·   기록한 날 ${daysWritten}일",
        "$remaining days left   ·   $daysWritten days with notes"), 14, ink, true), top = 6)
    yearMap(body, first, notes.keys, events.keys, selected, ::jump)
    val next = events.keys.filter { it >= today && it.year == selected.year }.minOrNull()
    if (next != null && next != selected) {
        val day = events.getValue(next).first()
        item(body, day.title, day.label) { jump(next) }
    }
    events[selected]?.forEach { day -> item(body, day.title, day.label) { editDay(day) } }
    item(body, t("이 날짜에 노트 추가", "New note"), selected.toString()) { editNote() }
}
