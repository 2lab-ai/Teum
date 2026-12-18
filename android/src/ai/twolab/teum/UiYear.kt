package ai.twolab.teum

import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.view.MotionEvent
import android.view.View
import java.time.LocalDate

/** The same 21-column day layout as the year widget, with a native date picker alternative. */
internal fun MainActivity.yearGrid(all: List<Note>) {
    fun jump(date: LocalDate) {
        selected = date
        pageLimit = 40
        render()
    }
    val first = selected.withDayOfYear(1)
    val today = LocalDate.now()
    val title = body.add(row(), top = 8)
    title.add(actionIcon("back", t("이전 해", "Previous year")) { jump(selected.minusYears(1)) }, 44, 44)
    title.fill(label(selected.year.toString(), 19, ink, true).apply {
        gravity = android.view.Gravity.CENTER
    }.pad(0, 10).tap { pickDate(selected, ::jump) })
    title.add(actionIcon("next", t("다음 해", "Next year")) { jump(selected.plusYears(1)) }, 44, 44)
    title.add(label(t("오늘", "Today"), 14, ink, true).pad(6, 12).tap { jump(today) }, WRAP)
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
    val regular = ink
    val upcoming = rule
    val chosen = selected.dayOfYear - 1
    val stroke = dp(1).toFloat()
    val days = List(first.lengthOfYear()) { first.plusDays(it.toLong()) }
    val fills = days.map { if (it < today) regular else upcoming }
    val rings = days.map { date ->
        val day = events[date]?.firstOrNull()
        when {
            day != null -> day.color?.let { runCatching { Color.parseColor(it) }.getOrNull() } ?: danger
            date in notes -> 0xff27aa77.toInt()
            else -> null
        }
    }
    body.add(object : View(this) {
        val brush = Paint(Paint.ANTI_ALIAS_FLAG)
        var touched = -1
        init {
            isFocusable = true
            isClickable = true
            contentDescription = t("연간 기록, 날짜 선택", "Year in review, pick a date")
        }
        override fun onDraw(canvas: Canvas) {
            val dx = width / 21f
            val dy = height / 18f
            val radius = minOf(dx, dy) * .26f
            for (i in days.indices) {
                val x = (i % 21 + .5f) * dx
                val y = (i / 21 + .5f) * dy
                brush.style = Paint.Style.FILL
                brush.color = fills[i]
                canvas.drawCircle(x, y, radius, brush)
                val ring = rings[i]
                if (ring != null || i == chosen) {
                    brush.style = Paint.Style.STROKE
                    brush.strokeWidth = stroke * if (i == chosen) 2 else 1
                    brush.color = if (i == chosen) regular else ring!!
                    canvas.drawCircle(x, y, radius * 1.45f, brush)
                }
            }
        }
        override fun onTouchEvent(event: MotionEvent): Boolean {
            if (event.action == MotionEvent.ACTION_UP && event.x >= 0 && event.x < width &&
                event.y >= 0 && event.y < height) {
                touched = (event.y * 18 / height).toInt() * 21 + (event.x * 21 / width).toInt()
                performClick()
            }
            return true
        }
        override fun performClick(): Boolean {
            super.performClick()
            if (touched in days.indices) jump(days[touched])
            else pickDate(selected, ::jump)
            return true
        }
    }, h = minOf(((resources.configuration.screenWidthDp - 40) * 18 / 21).coerceIn(190, 420),
        (resources.configuration.screenHeightDp - 390).coerceAtLeast(190)))
    body.add(label(t("한 점은 하루  ·  초록색은 기록한 날", "One dot per day  ·  Green rings mark notes"), 13, muted), top = 8)
    val next = events.keys.filter { it >= today && it.year == selected.year }.minOrNull()
    if (next != null && next != selected) {
        val day = events.getValue(next).first()
        item(body, day.title, day.label) { jump(next) }
    }
    events[selected]?.forEach { day -> item(body, day.title, day.label) { editDay(day) } }
    item(body, t("이 날짜에 노트 추가", "New note"), selected.toString()) { editNote() }
}
