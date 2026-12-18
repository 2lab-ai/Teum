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
            pen.color = if (i < filled) ink else if (ink == 0xff171719.toInt()) 0xffd6d6d9.toInt() else 0xff474749.toInt()
            pen.style = Paint.Style.FILL
            canvas.drawCircle(x, y, r, pen)
            if (i in marked || i == filled) {
                pen.style = Paint.Style.STROKE
                pen.strokeWidth = dp(2).toFloat()
                pen.color = if (i in marked) 0xff27aa77.toInt() else ink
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
    val slots = notes.map {
        val local = it.date.local()
        Core.slot(local.hour, local.minute)
    }.toSet()
    val progress = Core.slot(now.hour, now.minute)
    val todayCard = card().tap {
        calendar = true
        selected = today
        open(2)
    }
    todayCard.add(label(dayText(today), 14, muted))
    val title = todayCard.add(row(), top = 6)
    title.fill(label(now.format(DateTimeFormatter.ofPattern("HH:mm")), 38, ink, true))
    title.add(label("${progress * 100 / 96}%", 22, muted), WRAP)
    todayCard.add(dotGrid(progress, slots).apply {
        contentDescription = t("하루 96칸 중 ${progress}칸 지남", "$progress of 96 slots elapsed")
    }, h = 120, top = 12)
    val legend = todayCard.add(row(), top = 12)
    legend.fill(label(t("한 칸은 15분", "15 minutes per dot"), 13, muted))
    legend.add(label(t("오늘 노트 ${notes.size}개", "${notes.size} notes today"), 13, ink, true), WRAP)
    body.add(todayCard)
    val actions = body.add(row(), top = 12)
    actions.fill(button(t("빠른 메모", "Quick note"), true) { openQuick() })
    actions.add(actionIcon("mic", t("음성 메모", "Voice note")) { open(2); quickRecord() }.apply {
        background = shape(panel, 14)
    }, 52, 50, left = 10)
    val voiceCard = body.add(card().tap { quickRecord() }, top = 12)
    voiceCard.add(label(t("연속 녹음 ${voiceStreak.current}일  ·  최장 ${voiceStreak.longest}일",
        "Voice streak  ${voiceStreak.current} days  ·  Best  ${voiceStreak.longest}"), 16, ink, true))
    voiceCard.add(label(if (recordedToday) t("오늘도 목소리를 남겼어요.", "Recorded today.")
        else t("오늘의 목소리 남기기  →", "Record today’s voice note  →"), 14, muted), top = 7)
    item(body, t("한눈에 보는 올해", "Year at a glance"),
        t("기록 ${all.map { it.day }.distinct().count { it.year == today.year }}일", "Year view")) {
        selected = today
        calendar = true
        yearly = true
        open(2)
    }
    section(body, t("연속 기록", "Writing streak"))
    val stats = body.add(card().tap { selected = today; calendar = true; open(2) }, top = 8)
    val counts = stats.add(row())
    counts.fill(label(t("${streak.current}일째", "${streak.current} days"), 24, ink, true))
    counts.add(label(t("최장 ${streak.longest}일", "Best  ${streak.longest} days"), 14, muted), WRAP)
    val days = stats.add(row(), top = 14)
    val recorded = all.map { it.day }.toSet()
    repeat(7) {
        val date = today.minusDays((6 - it).toLong())
        val active = date in recorded
        val cell = label(date.format(DateTimeFormatter.ofPattern(t("E", "EEEEE"), locale)), 13,
            if (active) paper else ink, true).apply {
            background = shape(if (active) ink else paper, 12, if (date == today) ink else null)
            gravity = Gravity.CENTER
            minHeight = dp(36)
        }.tap { selected = date; calendar = true; open(2) }
        days.fill(cell, if (it == 0) 0 else 5)
    }
    streak.next?.let { next ->
        stats.add(label(t("다음 목표는 ${next}일이에요.", "Next milestone  ·  $next days"), 13, muted), top = 12)
    }
    section(body, t("Teum 사용법", "Using Teum"))
    item(body, t("위젯 추가 방법", "How to add widgets")) { widgetGuide() }
    item(body, t("튜토리얼 다시 보기", "View tutorial")) { review() }
}

internal fun MainActivity.widgetGuide() {
    alert().setTitle(t("위젯 추가 방법", "How to add widgets"))
        .setMessage(t("1. 휴대폰 홈 화면의 빈 곳을 길게 누르세요.\n\n2. 위젯을 누른 뒤 Teum을 찾으세요.\n\n3. 원하는 위젯을 홈 화면에 놓고 표시 옵션을 선택하세요.",
            "1. Touch and hold an empty space on your home screen.\n\n2. Open Widgets and find Teum.\n\n3. Place a widget on your home screen and choose its options."))
        .setPositiveButton(t("위젯 설정", "Widget settings")) { _, _ -> Widgets.settings(this) }
        .setNegativeButton(t("닫기", "Close"), null).show()
}

internal fun MainActivity.tutorialPage(index: Int, move: (Int) -> Unit, finish: () -> Unit) {
    val pages = listOf(
        t("지금, 하루의 어디쯤인가요?", "Where are you in your day?") to
            t("점 하나가 15분이에요. 지나간 시간은 채워지고, 노트를 남긴 시간은 초록색으로 표시돼요.",
                "Each dot is 15 minutes. Filled dots show elapsed time. Green rings mark your notes."),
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
    val p = pages[index]
    body.add(label("0${index + 1}    /    0${pages.size}", 13, muted, true), top = 26)
    val art = body.add(card(), top = 16)
    val now = LocalTime.now()
    art.add(dotGrid(Core.slot(now.hour, now.minute), setOf(9, 24, 41)), h = 124)
    body.add(label(p.first, 25, ink, true), top = 28)
    body.add(label(p.second, 17, muted).apply { setLineSpacing(dp(6).toFloat(), 1f) }, top = 14)
    val next = body.add(row(), top = 30)
    if (index > 0) next.add(button(t("이전", "Back")) { move(-1) }, WRAP)
    next.fill(if (index == pages.lastIndex) button(t("시작하기", "Get started"), true, finish)
        else button(t("다음", "Next"), true) { move(1) }, if (index > 0) 10 else 0)
    if (index == 2) item(body, t("위젯 추가 방법", "How to add widgets")) { widgetGuide() }
}

internal fun MainActivity.dayPage() {
    val days = store.ddays()
    val title = t("D-Day 추가", "Add D-Day")
    header.add(actionIcon("add", title) { editDay() }, 46, 46)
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
    listOf("", "#E5E5EA", "#FFD6D6", "#FFD182", "#8CCDB9", "#9ABDF0", "#C1A6E8").forEachIndexed { i, value ->
        val swatch = label(if (i == 0) "×" else "", 18).apply {
            gravity = Gravity.CENTER
            minHeight = dp(38)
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
