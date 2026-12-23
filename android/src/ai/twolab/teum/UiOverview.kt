package ai.twolab.teum

import android.app.AlertDialog
import android.graphics.*
import android.text.TextUtils
import android.view.*
import android.widget.*
import java.time.*
import java.time.format.DateTimeFormatter

private fun MainActivity.dotGrid(filled: Int, marked: Set<Int>): View = object : View(this) {
    val pen = Paint(Paint.ANTI_ALIAS_FLAG)
    override fun onDraw(canvas: Canvas) {
        val dx = width / 16f
        val dy = height / 6f
        val r = minOf(dx, dy) * .26f
        for (i in 0 until 96) {
            val x = (i % 16 + .5f) * dx
            val y = (i / 16 + .5f) * dy
            pen.color = if (i in marked) ink else if (i < filled) elapsed else rule
            pen.style = Paint.Style.FILL
            canvas.drawCircle(x, y, r, pen)
            if (i in marked || i == filled) {
                pen.style = Paint.Style.STROKE
                pen.strokeWidth = dp(2).toFloat()
                pen.color = ink
                canvas.drawCircle(x, y, r * 1.45f, pen)
            }
        }
    }
}

internal fun MainActivity.homePage() {
    val now = LocalDateTime.now()
    val today = now.toLocalDate()
    val all = store.visible()
    val notes = all.filter { it.day == today }
    val streak = Core.streak(all)
    val voiceNotes = all.filter { note -> note.attachments.any { it.kind == "audio" } }
    val voiceStreak = Core.streak(voiceNotes)
    val recordedToday = voiceNotes.any { it.day == today }
    val recorded = all.mapTo(mutableSetOf()) { it.day }
    val days = store.ddays()
    val nextDay = days.filter { it.day >= today }.minByOrNull { it.day }
        ?: days.maxByOrNull { it.day }

    yearMap(body, today.withDayOfYear(1), recorded, days.map { it.day }.toSet()) { showDay(it, true) }
    // One caption may need two lines. The numbers still start on one line.
    val metrics = body.add(row().apply { gravity = Gravity.TOP }.tap { showDay(today, true) }, top = 21)
    fun metric(count: Int, caption: String) {
        val stat = col()
        stat.add(label(count.toString(), 31, ink, true))
        stat.add(label(caption, 13, muted), top = 3)
        metrics.fill(stat)
    }
    metric(today.lengthOfYear() - today.dayOfYear, t("남은 날", "Days left"))
    metric(recorded.count { it.year == today.year }, t("기록한 날", "Logged"))
    metric(streak.current, t("연속 기록", "Day streak"))

    separator(body, top = 19)
    val event = body.add(row().pad(0, 16).tap { if (nextDay == null) editDay() else open(1) })
    event.add(icon("flag", ink), 21, 21)
    event.fill(label(nextDay?.title ?: t("D-Day 추가", "Add D-Day"), 16, ink, true).apply {
        maxLines = 1
        ellipsize = TextUtils.TruncateAt.END
    }, 12)
    if (nextDay != null) event.add(label(nextDay.label, 16, ink, true), WRAP, left = 8)
    event.add(icon(if (nextDay == null) "add" else "next", muted), 18, 18, left = 8)
    separator(body)
    val voice = body.add(row().pad(0, 15).tap { quickRecord() })
    voice.add(icon("wave", ink), 21, 21)
    voice.fill(label(t("연속 녹음 ${voiceStreak.current}일", "Voice streak  ${voiceStreak.current}"), 15, ink, true), 12)
    voice.add(label(if (recordedToday) t("오늘 녹음 완료", "Recorded today")
        else t("최장 ${voiceStreak.longest}일", "Best  ${voiceStreak.longest}"), 13, muted), WRAP)
    separator(body)
    val todayRow = body.add(row().tap { showDay(today) }, top = 18)
    todayRow.fill(label(now.format(DateTimeFormatter.ofPattern("HH:mm")), 24, ink, true))
    todayRow.add(label(t("오늘 노트 ${notes.size}개", "${notes.size} notes today"), 14, muted), WRAP)
    val slots = notes.map {
        val local = it.date.local()
        Core.slot(local.hour, local.minute)
    }.toSet()
    val progress = Core.slot(now.hour, now.minute)
    body.add(dotGrid(progress, slots).apply {
        contentDescription = t("하루 96칸 중 ${progress}칸 지남", "$progress of 96 slots elapsed")
    }.tap { showDay(today) }, h = 102, top = 10)
    body.add(label(t("한 점은 15분  ·  ${progress * 100 / 96}% 지남",
        "15 minutes per dot  ·  ${progress * 100 / 96}% elapsed"), 13, muted), top = 6)
    val weekly = body.add(row(), top = 24)
    weekly.fill(label(t("최근 7일", "Last 7 days"), 16, ink, true))
    weekly.add(label(t("최장 ${streak.longest}일", "Best  ${streak.longest} days"), 13, muted), WRAP)
    val week = body.add(row(), top = 12)
    repeat(7) {
        val date = today.minusDays((6 - it).toLong())
        val active = date in recorded
        val cell = label(date.format(DateTimeFormatter.ofPattern(t("E", "EEEEE"), locale)), 13,
            if (active) paper else ink, true).apply {
            background = shape(if (active) ink else paper, 24, if (date == today) ink else null)
            gravity = Gravity.CENTER
            minHeight = dp(48)
            contentDescription = dayText(date)
        }.tap { showDay(date) }
        week.fill(cell, if (it == 0) 0 else 5)
    }
    streak.next?.let { next ->
        body.add(label(t("다음 목표는 ${next}일이에요.", "Next milestone  ·  $next days"), 13, muted), top = 12)
    }
}

internal fun MainActivity.homeActions(parent: LinearLayout) {
    val names = listOf(t("바로 녹음", "Record"), t("빠른 메모", "Quick note"))
    val room = (resources.configuration.screenWidthDp - 2 * sideInset - 10) / 2 - 38
    val wide = names.any { label(it, 15, ink, true).run { paint.measureText(it) } > dp(room) }
    val actions = parent.add((if (wide) col() else row()).pad(sideInset, 12))
    fun action(symbol: String, title: String, primary: Boolean, run: () -> Unit) {
        val tone = if (primary) paper else ink
        val control = row().apply {
            gravity = Gravity.CENTER
            minimumHeight = dp(if (wide) 48 else 54)
            contentDescription = title
            background = if (primary) shape(ink, 28) else shape(paper, 28, elapsed)
        }.tap(run)
        control.add(icon(symbol, tone), 21, 21)
        control.add(label(title, 15, tone, true), WRAP, left = 9)
        if (wide) actions.add(control, top = if (primary) 0 else 8)
        else actions.fill(control, if (primary) 0 else 10)
    }
    action("wave", names[0], true) { quickRecord() }
    action("pen", names[1], false) { openQuick() }
}

internal fun MainActivity.widgetGuide() {
    alert().setTitle(t("위젯 추가 방법", "How to add widgets"))
        .setMessage(t("1. 휴대폰 홈 화면의 빈 곳을 길게 누르세요.\n\n2. 위젯을 누른 뒤 Teum을 찾으세요.\n\n3. 원하는 위젯을 홈 화면에 놓고 표시 옵션을 선택하세요.",
            "1. Touch and hold an empty space on your home screen.\n\n2. Open Widgets and find Teum.\n\n3. Place a widget on your home screen and choose its options."))
        .setPositiveButton(t("위젯 설정", "Widget settings")) { _, _ -> Widgets.settings(this) }
        .setNegativeButton(t("닫기", "Close"), null).show()
}

private const val TUTORIAL_PAGES = 5

internal fun MainActivity.tutorialPage(index: Int) {
    val pages = listOf(
        t("지금, 하루의 어디쯤인가요?", "Where are you in your day?") to
            t("점 하나가 15분이에요. 지나간 시간은 회색, 노트를 남긴 시간은 테두리로 표시돼요.",
                "Each dot is 15 minutes. Gray dots show elapsed time. Rings mark your notes."),
        t("생각이 떠오른 순간에", "Capture a thought") to
            t("노트 탭에서 글을 보내거나 마이크를 눌러 보세요. 같은 날에도 여러 번 기록할 수 있어요.",
                "Send a note or tap the microphone. Each entry has its own time, even on the same day."),
        t("홈 화면에서 바로 쓰기", "Write from your home screen") to
            t("홈 화면을 길게 눌러 Teum 위젯을 추가하세요. 자주 쓰는 문구로 메모를 시작할 수 있어요.",
                "Touch and hold the home screen to add a Teum widget. Start a note with a favorite prompt."),
        t("기억하고 싶은 날", "Days to remember") to
            t("D-Day에 일정을 추가하면 중요한 날까지 얼마나 남았는지 한눈에 볼 수 있어요.",
                "Add an event in D-Day to count down to a special date."),
        t("기록은 이 기기에", "Your notes stay here") to
            t("설정에서 파일로 내보내거나 GitHub 백업을 선택할 수 있어요. 첫 노트를 남겨 보세요.",
                "Use Settings to export a file or back up to GitHub. Write your first note to begin.")
    )
    check(pages.size == TUTORIAL_PAGES)
    val p = pages[index]
    body.add(label("0${index + 1}    /    0${pages.size}", 13, muted, true), top = 14)
    val art = body.add(card(), top = 16)
    val now = LocalTime.now()
    art.add(dotGrid(Core.slot(now.hour, now.minute), setOf(9, 24, 41)), h = 124)
    body.add(label(p.first, 25, ink, true), top = 24)
    body.add(label(p.second, 17, muted).apply { setLineSpacing(dp(6).toFloat(), 1f) }, top = 14)
    if (index == 2) body.add(button(t("위젯 추가 방법", "How to add widgets")) { widgetGuide() }, top = 22)
}

/** Below the scrolling page, so the way on is on screen on every phone and text size. */
internal fun MainActivity.tutorialActions(parent: LinearLayout, index: Int, move: (Int) -> Unit, finish: () -> Unit) {
    val next = parent.add(row().pad(sideInset, 12))
    if (index > 0) next.add(button(t("이전", "Back")) { move(-1) }, WRAP)
    next.fill(if (index == TUTORIAL_PAGES - 1) button(t("시작하기", "Get started"), true, finish)
        else button(t("다음", "Next"), true) { move(1) }, if (index > 0) 10 else 0)
}

internal fun MainActivity.dayPage() {
    val days = store.ddays()
    val title = t("D-Day 추가", "Add D-Day")
    header.add(actionIcon("add", title) { editDay() }, 48, 48)
    if (days.isEmpty()) {
        body.gravity = Gravity.CENTER
        body.add(icon("flag", muted), 62, 62)
        body.add(label(t("아직 D-Day가 없어요", "No dates yet"), 21, ink, true), WRAP, top = 18)
        body.add(label(t("기억하고 싶은 날을 등록해 보세요.", "Choose a day to remember."), 15, muted), WRAP, top = 10)
        body.add(button(title, true) { editDay() }, WRAP, top = 24)
    }
    days.forEach { day ->
        val line = body.add(row().apply { background = shape(panel) }.pad(16).tap { editDay(day) }, top = 10)
        day.color?.let { hex ->
            val tint = runCatching { Color.parseColor(hex) }.getOrDefault(muted)
            line.add(View(this).apply { background = shape(tint, 4) }, 5, 42)
        }
        val details = col()
        line.fill(details, if (day.color == null) 0 else 12)
        details.add(label(day.title, 18, ink, true).apply { maxLines = 2; ellipsize = TextUtils.TruncateAt.END })
        details.add(label(dayText(day.day), 13, muted), top = 6)
        line.add(label(day.label, 21, ink, true), WRAP, left = 8)
    }
}

internal fun MainActivity.editDay(day: DDay? = null) {
    var date = day?.day ?: LocalDate.now()
    val form = col().pad(20, 12)
    val title = form.add(field(t("제목", "Title"), day?.title.orEmpty()))
    val dateButton = form.add(label(dayText(date), 16, ink, true).pad(4, 16))
    dateButton.tap { pickDate(date) { date = it; dateButton.text = dayText(it) } }
    val hex = form.add(field(t("색상 코드  #RRGGBB", "Color  #RRGGBB"), day?.color.orEmpty()))
    val swatches = form.add(row(), top = 10)
    listOf("", "#E5E5E5", "#CACACA", "#A9A9A9", "#848484", "#565656", "#222222").forEachIndexed { i, value ->
        val swatch = label(if (i == 0) "×" else "", 18).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
            contentDescription = value.ifEmpty { t("색상 없음", "No color") }
            background = shape(if (i == 0) panel else Color.parseColor(value), 10)
        }.tap { hex.setText(value) }
        swatches.fill(swatch, if (i == 0) 0 else 4)
    }
    val dialog = alert().setTitle(if (day == null) t("D-Day 추가", "Add D-Day") else t("D-Day 편집", "Edit D-Day"))
        .setView(ScrollView(this).apply { addView(form) })
        .setNegativeButton(t("취소", "Cancel"), null)
        .setPositiveButton(t("저장", "Save"), null)
        .apply { if (day != null) setNeutralButton(t("삭제", "Delete"), null) }.show()
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
        val name = title.text.toString().trim()
        val color = hex.text.toString().trim().ifEmpty { null }
        if (name.isBlank()) title.error = t("제목을 입력하세요.", "Enter a title.")
        else if (color != null && !color.matches(Regex("#[0-9a-fA-F]{6}"))) hex.error = "#RRGGBB"
        else if (store.save(DDay(day?.id ?: uuid(), name, date.startMillis(), color))) {
            dialog.dismiss()
            render(true)
        }
    }
    if (day != null) dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener {
        confirm(t("이 D-Day를 삭제할까요?", "Delete this D-Day?"), t("삭제", "Delete")) {
            if (store.deleteDay(day.id)) { dialog.dismiss(); render(true) }
        }
    }
}

internal fun Long.local(): LocalDateTime = Instant.ofEpochMilli(this).atZone(ZoneId.systemDefault()).toLocalDateTime()
internal fun LocalDate.startMillis(): Long = atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
