package ai.twolab.teum

import android.app.AlertDialog
import android.content.Context
import android.text.InputType
import android.view.*
import android.widget.*
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.time.temporal.TemporalAdjusters

private fun MainActivity.weekdays(): List<DayOfWeek> {
    val first = if (prefs.getBoolean("weekMonday", false)) DayOfWeek.MONDAY else DayOfWeek.SUNDAY
    return List(7) { first.plus(it.toLong()) }
}

internal fun Context.holiday(date: LocalDate): Boolean {
    val prefs = getSharedPreferences("teum", Context.MODE_PRIVATE)
    val n = date.monthValue * 100 + date.dayOfMonth
    if (n == 101) return true
    fun nth(month: Int, order: Int, weekday: DayOfWeek = DayOfWeek.MONDAY) =
        date.monthValue == month && date.with(TemporalAdjusters.dayOfWeekInMonth(order, weekday)) == date
    return when (prefs.getString("holidayCountry", "KR")) {
        "KR" -> n in listOf(301, 505, 606, 815, 1003, 1009, 1225)
        "US" -> n == 704 || n == 1225 || nth(1, 3) || nth(5, -1) || nth(9, 1) || nth(11, 4, DayOfWeek.THURSDAY)
        "JP" -> n in listOf(211, 223, 429, 503, 504, 505, 811, 1103, 1123) ||
            nth(1, 2) || nth(7, 3) || nth(9, 3) || nth(10, 2)
        else -> n == 1225
    }
}

internal fun MainActivity.monthGrid(all: List<Note>) {
    fun jump(day: LocalDate) {
        selected = day
        pageLimit = 40
        render()
    }
    val today = LocalDate.now()
    val first = selected.withDayOfMonth(1)
    val title = body.add(row(), top = 8)
    title.add(actionIcon("back", t("이전 달", "Previous month")) { jump(selected.minusMonths(1)) }, 48, 48)
    title.fill(label(first.format(DateTimeFormatter.ofPattern(t("yyyy년 M월", "MMM yyyy"), locale)),
        17, ink, true).apply { gravity = Gravity.CENTER }.pad(0, 10).tap { pickDate(selected, ::jump) })
    title.add(actionIcon("next", t("다음 달", "Next month")) { jump(selected.plusMonths(1)) }, 48, 48)
    title.add(label(t("오늘", "Today"), 14, ink, true).pad(6, 12).tap { jump(today) }, WRAP)
    val names = body.add(row())
    weekdays().forEach { day ->
        names.fill(label(day.getDisplayName(TextStyle.SHORT, locale), 12, muted).apply {
            gravity = Gravity.CENTER
        }.pad(0, 6))
    }
    val count = all.groupingBy { it.day }.eachCount()
    val dates = store.ddays().groupBy { it.day }
    val offset = Core.weekday(first.dayOfWeek.value % 7 + 1, if (prefs.getBoolean("weekMonday", false)) 2 else 1)
    repeat((offset + first.lengthOfMonth() + 6) / 7) { week ->
        val line = body.add(row())
        repeat(7) { index ->
            val day = first.plusDays((week * 7 + index - offset).toLong())
            if (day.month != first.month) line.fill(View(this))
            else {
                val active = day == selected
                val textColor = if (active) paper else if (day.dayOfWeek == DayOfWeek.SUNDAY || holiday(day)) muted else ink
                val cell = col().apply {
                    gravity = Gravity.CENTER
                    minimumHeight = dp(48)
                    isSelected = active
                    contentDescription = dayText(day) + " · " + (count[day] ?: 0)
                    if (active) background = shape(ink, 13)
                    else if (day == today) background = shape(paper, 13, ink)
                }.tap { jump(day) }
                cell.add(label(day.dayOfMonth.toString(), 14, textColor, active), WRAP)
                val marker = cell.add(row(), WRAP, 7, top = 2)
                if (day in count) marker.add(View(this).apply { background = shape(if (active) paper else ink) }, 5, 5)
                if (day in dates) marker.add(View(this).apply {
                    background = shape(if (active) ink else paper, 1, if (active) paper else ink)
                }, 6, 6, left = 3)
                line.fill(cell)
            }
        }
    }
    dates[selected]?.forEach { day -> item(body, day.title, day.label) { editDay(day) } }
    item(body, t("이 날짜에 노트 추가", "New note"), selected.toString()) { editNote() }
}

internal data class Filters(
    var query: String = "",
    val start: LocalDate? = null,
    val end: LocalDate? = null,
    val min: Int? = null,
    val max: Int? = null,
    val days: List<Int> = emptyList()
)

internal fun MainActivity.searchPage(f: Filters) {
    val input = body.add(field(t("노트 검색", "Search notes"), f.query))
    val filtered = f != Filters(query = f.query)
    val tools = body.add(row(), top = 8)
    tools.fill(button(if (filtered) t("필터 적용 중", "Filtered") else t("필터", "Filters"), filtered) {
        filterDialog(f)
    })
    val all = store.visible()
    val start = f.start?.startMillis()
    val end = f.end?.plusDays(1)?.startMillis()?.minus(1)
    val pool = if (filtered) all.filter { Core.matches(it, start, end, f.min, f.max, f.days) } else all
    var found = Core.search(pool, f.query)
    tools.fill(button(t("결과 내보내기", "Export results")) {
        if (found.isEmpty()) toast(t("내보낼 노트가 없어요.", "No results to export."))
        else transfer.export(found)
    }, 8)
    val result = body.add(col())
    fun display() {
        result.removeAllViews()
        val n = found.size
        val count = found.sumOf { it.charCount.toLong() }
        result.add(label(t("노트 ${n}개  ·  ${count}자", "$n notes  ·  $count characters"), 13, muted), top = 18)
        if (found.isEmpty()) result.add(label(t("일치하는 노트가 없어요.", "No matching notes.")), top = 28)
        else noteList(result, found)
    }
    display()
    input.watch {
        f.query = it
        pageLimit = 40
        found = Core.search(pool, it)
        display()
    }
    if (f == Filters() && pageLimit == 40) focus(input)
}

private fun MainActivity.filterDialog(f: Filters) {
    val form = col().pad(20, 12)
    var start = f.start
    var end = f.end
    val dates = form.add(row())
    val from = button(start?.toString() ?: t("시작일", "From")) {}
    from.tap { pickDate(start ?: LocalDate.now()) { start = it; from.text = it.toString() } }
    val to = button(end?.toString() ?: t("종료일", "To")) {}
    to.tap { pickDate(end ?: LocalDate.now()) { end = it; to.text = it.toString() } }
    dates.fill(from)
    dates.fill(to, 8)
    section(form, t("글자 수", "Characters"))
    val bounds = form.add(row(), top = 8)
    val low = field(t("최소", "Min"), f.min?.toString().orEmpty()).apply { inputType = InputType.TYPE_CLASS_NUMBER }
    val high = field(t("최대", "Max"), f.max?.toString().orEmpty()).apply { inputType = InputType.TYPE_CLASS_NUMBER }
    bounds.fill(low)
    bounds.fill(high, 8)
    section(form, t("요일", "Weekdays"))
    val week = form.add(row(), top = 8)
    val days = f.days.toMutableSet()
    weekdays().forEach { day ->
        val tile = label(day.getDisplayName(TextStyle.NARROW, locale), 14, ink, true).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
        }
        fun color() {
            val set = day.value in days
            tile.setTextColor(if (set) paper else ink)
            tile.background = shape(if (set) ink else panel, 10)
            tile.isSelected = set
        }
        color()
        week.fill(tile.tap { if (!days.add(day.value)) days.remove(day.value); color() }, 2)
    }
    fun apply(value: Filters) { search = value; pageLimit = 40; render() }
    val dialog = alert().setTitle(t("검색 필터", "Search filters"))
        .setView(ScrollView(this).apply { addView(form) })
        .setNegativeButton(t("취소", "Cancel"), null)
        .setNeutralButton(t("초기화", "Reset")) { _, _ -> apply(Filters(f.query)) }
        .setPositiveButton(t("적용", "Apply"), null).show()
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
        val min = low.text.toString().toIntOrNull()
        val max = high.text.toString().toIntOrNull()
        if ((min != null && max != null && min > max) || (start != null && end != null && start!! > end!!) ||
            (low.length() != 0 && min == null) || (high.length() != 0 && max == null)) {
            toast(t("범위를 다시 확인해 주세요.", "Check the filter range."))
        } else {
            dialog.dismiss()
            apply(Filters(f.query, start, end, min, max, days.toList()))
        }
    }
}

internal fun MainActivity.trashPage() {
    val removed = store.notes().filter { it.deletedAt != null }.sortedByDescending { it.deletedAt }
    if (removed.isEmpty()) {
        body.add(label(t("휴지통이 비어 있어요.", "Trash is empty."), 16, muted), top = 42)
        return
    }
    val empty = t("전체 비우기", "Empty trash")
    header.add(label(empty, 14, danger, true).pad(0, 14).tap {
        confirm(t("노트 ${removed.size}개를 영구 삭제할까요?", "Permanently delete ${removed.size} notes?"), empty) {
            if (store.purgeAll(removed.map { it.id }.toSet())) render()
        }
    }, WRAP)
    body.add(label(t("삭제한 노트는 30일이 지나면 정리돼요.", "Notes are removed after 30 days."), 14, muted))
    removed.take(pageLimit).forEach { note ->
        val card = body.add(card(), top = 14)
        card.add(label(dayText(note.day), 13, muted))
        card.add(label(note.text.ifBlank { t("첨부 파일", "Attachment") }).apply { maxLines = 6 }, top = 8)
        val actions = card.add(row(), top = 8)
        val purge = t("영구 삭제", "Delete forever")
        actions.fill(label(purge, 14, danger).pad(2, 13).tap {
            confirm(t("삭제하면 되돌릴 수 없어요.", "This cannot be undone."), purge) {
                if (store.purge(note.id)) render(true)
            }
        })
        actions.add(button(t("복원", "Restore"), true) { if (store.restore(note.id)) render(true) }, WRAP)
    }
    if (removed.size > pageLimit) body.add(button(t("더 보기", "Show more")) { pageLimit += 40; render(true) }, top = 16)
}
