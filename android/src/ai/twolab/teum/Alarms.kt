@file:Suppress("DEPRECATION")
package ai.twolab.teum

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.text.InputType
import android.view.Gravity
import android.view.View
import android.view.WindowInsets
import android.view.inputmethod.EditorInfo
import android.widget.*
import org.json.JSONArray
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.ZonedDateTime
import java.time.temporal.TemporalAdjusters
import java.util.Locale
import java.util.UUID
import kotlin.math.abs

private const val CHANNEL = "talkAlarm"
private const val FIRE = "ai.twolab.teum.TALK_ALARM"
private const val VOICE_TAP = "ai.twolab.teum.VOICE_TAP"
private const val LIMIT = 8
private const val SNAPSHOT = "TalkAlarm.TsumegoChallengeSnapshot"
private val games = listOf("", "multiplication", "color_queens", "go_tsumego")
private val levels = listOf("easy", "medium", "hard")
internal fun Context.local(ko: String, en: String) =
    if (getSharedPreferences("teum", Context.MODE_PRIVATE).getString("language", "ko") == "en") en else ko

// MainActivity is exported for deep links. Only a tap target we issued can carry
// this exact immutable, app-owned capability. Its receiver intentionally does nothing.
private fun Context.voiceToken() = PendingIntent.getBroadcast(this, 0,
    Intent(this, AlarmReceiver::class.java).setAction(VOICE_TAP), PendingIntent.FLAG_IMMUTABLE)

internal fun Context.voiceIntent(): Intent = Intent(this, MainActivity::class.java)
    .setAction(Intent.ACTION_VIEW).setData(Uri.parse("teum://voicenote"))
    .putExtra(VOICE_TAP, voiceToken())
    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)

internal fun Context.isVoiceTap(intent: Intent): Boolean = runCatching {
    val token = intent.getParcelableExtra<PendingIntent>(VOICE_TAP)
    token != null && token.creatorUid == android.os.Process.myUid() && token == voiceToken()
}.getOrDefault(false)

private data class Reminder(
    val id: String = uuid(), val hour: Int = 7, val minute: Int = 0, val mask: Int = 127,
    val evening: Boolean = false, val game: String = "", val level: Int = 1, val enabled: Boolean = true
) {
    val time get() = String.format(Locale.ROOT, "%02d:%02d", hour, minute)
    val days get() = (1..7).filter { (mask and (1 shl (it - 1))) != 0 }
    fun prompt(c: Context) = if (evening) c.local("오늘 하루는 어땠나요?", "How was your day?")
        else c.local("오늘 가장 중요한 한 가지는 무엇인가요?", "What's the most important thing today?")

    fun encode() = JSONObject().apply {
        put("id", id)
        put("hour", hour)
        put("minute", minute)
        put("weekdays", JSONArray(days))
        put("question", if (evening) "evening" else "morning")
        put("isEnabled", enabled)
        if (game.isNotEmpty()) put("game", JSONObject().put("kind", game).put("difficulty", levels[level]))
    }

    companion object {
        fun read(context: Context): List<Reminder> {
            val data = JSONArray(Store(context).prefs.getString("talkAlarms", "[]") ?: "[]")
            return List(data.length()) { i ->
                val item = data.getJSONObject(i)
                val hours = item.getInt("hour")
                val minutes = item.getInt("minute")
                val weekdays = item.getJSONArray("weekdays")
                var mask = 0
                repeat(weekdays.length()) {
                    val day = weekdays.getInt(it)
                    require(day in 1..7)
                    mask = mask or (1 shl (day - 1))
                }
                require(Core.alarmValid(hours, minutes, mask))
                val game = item.optJSONObject("game")
                val level = levels.indexOf(game?.optString("difficulty")).takeIf { it >= 0 } ?: 1
                val evening = when (item.optString("question")) {
                    "morning" -> false
                    "evening" -> true
                    else -> Core.evening(hours)
                }
                val id = item.getString("id")
                require(UUID.fromString(id).toString().equals(id, true))
                Reminder(id, hours, minutes, mask, evening,
                    game?.optString("kind")?.takeIf { it in games }.orEmpty(), level, item.getBoolean("isEnabled"))
            }
        }
    }
}

// Recompute from local calendar components on every delivery and zone change.
// Repeating a fixed duration would shift wall time at daylight-saving boundaries.
internal fun nextAlarm(now: ZonedDateTime, weekday: Int, hour: Int, minute: Int): Long {
    val target = DayOfWeek.of(if (weekday == 1) 7 else weekday - 1)
    val date = now.toLocalDate().with(TemporalAdjusters.nextOrSame(target))
    val time = date.atTime(hour, minute)
    val candidate = time.atZone(now.zone)
    return (if (candidate > now) candidate else time.plusWeeks(1).atZone(now.zone)).toInstant().toEpochMilli()
}

private fun Context.alarmManager() = getSystemService(AlarmManager::class.java)!!
private fun Context.notifications() = getSystemService(NotificationManager::class.java)!!
private fun Context.exact() = Build.VERSION.SDK_INT < 31 || alarmManager().canScheduleExactAlarms()
private fun Context.allowed() = notifications().areNotificationsEnabled() &&
    notifications().getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE

private fun Context.request(key: String, alarm: Reminder? = null): PendingIntent {
    val intent = Intent(this, AlarmReceiver::class.java).setAction(FIRE).setData(Uri.parse("teum-alarm://fire/$key"))
    if (alarm != null) intent.putExtra("time", alarm.time)
    return PendingIntent.getBroadcast(this, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
}

private fun Context.schedule(alarm: Reminder, day: Int) {
    val operation = request("${alarm.id}/$day", alarm)
    val whenMs = nextAlarm(ZonedDateTime.now(), day, alarm.hour, alarm.minute)
    if (exact()) {
        try {
            alarmManager().setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, operation)
            return
        } catch (_: SecurityException) {
            // App access may be revoked between the permission check and scheduling.
        }
    }
    alarmManager().setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMs, operation)
}

object Alarms {
    fun open(activity: Activity) = activity.startActivity(Intent(activity, AlarmActivity::class.java))

    @Synchronized
    fun reschedule(context: Context) {
        val prefs = Store(context).prefs
        context.notifications().createNotificationChannel(NotificationChannel(CHANNEL, "Talk Alarm", NotificationManager.IMPORTANCE_HIGH))
        val alarms = try { Reminder.read(context) } catch (e: Exception) {
            prefs.edit().putString("alarmError", context.local("저장한 알람을 읽을 수 없어요.", "Unable to read saved alarms.")).apply()
            return
        }
        val current = alarms.filter { it.enabled }.flatMap { a -> a.days.map { "${a.id}/$it" } }.toSet()
        val removed = prefs.getStringSet("alarmKeys", emptySet()).orEmpty() - current
        removed.forEach { key ->
            context.alarmManager().cancel(context.request(key))
            context.notifications().cancel(key, 1)
        }
        var error: String? = null
        for (alarm in alarms.filter { it.enabled }) {
            alarm.days.forEach { day ->
                try { context.schedule(alarm, day) }
                catch (e: RuntimeException) { error = e.message ?: e.javaClass.simpleName }
            }
        }
        prefs.edit().putStringSet("alarmKeys", current).putString("alarmError", error).apply()
    }
}

class AlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == VOICE_TAP) return
        if (intent.action != FIRE) {
            Alarms.reschedule(context)
            Widgets.refresh(context)
            return
        }
        val key = intent.data?.pathSegments ?: return
        if (key.size != 2) return
        val day = key[1].toIntOrNull() ?: return
        val alarm = runCatching { Reminder.read(context) }.getOrNull()?.find {
            it.id == key[0] && it.enabled && day in it.days && it.time == intent.getStringExtra("time")
        } ?: return
        try { context.schedule(alarm, day) }
        catch (e: RuntimeException) { Store(context).prefs.edit().putString("alarmError", e.toString()).apply() }
        if (!context.allowed()) return
        val tap = Intent(context, ChallengeActivity::class.java)
            .setData(Uri.parse("teum-alarm://tap/${alarm.id}/$day"))
            .putExtra("kind", alarm.game).putExtra("level", alarm.level)
        val content = PendingIntent.getActivity(context, 0, tap,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val message = Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_teum)
            .setCategory(Notification.CATEGORY_REMINDER).setAutoCancel(true)
            .setContentTitle("Teum · Talk Alarm").setContentText(alarm.prompt(context))
            .setContentIntent(content).build()
        try { context.notifications().notify("${alarm.id}/$day", 1, message) }
        catch (_: SecurityException) { /* Permission was withdrawn during delivery. */ }
    }
}

private fun Activity.page(title: String): LinearLayout {
    val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.pad(20)
    val scroll = ScrollView(this).apply {
        addView(body)
        if (Build.VERSION.SDK_INT >= 30) setOnApplyWindowInsetsListener { v, insets ->
            val safe = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout() or WindowInsets.Type.ime())
            v.setPadding(safe.left, safe.top, safe.right, safe.bottom)
            insets
        }
    }
    setContentView(scroll)
    body.add(TextView(this).apply {
        text = title
        textSize = 25f
        setTypeface(Typeface.DEFAULT, Typeface.BOLD)
    }, top = 18)
    return body
}

private fun LinearLayout.caption(value: String, size: Int = 15) =
    add(TextView(context).apply { text = value; textSize = size.toFloat() }, top = 12)
private fun LinearLayout.action(value: String, block: () -> Unit) =
    add(Button(context).apply { text = value; isAllCaps = false }.tap(block), top = 8)

class AlarmActivity : Activity() {
    private val prefs by lazy { Store(this).prefs }
    private val dayNames get() = local("일월화수목금토", "SMTWTFS")
    private val gameNames get() = listOf(local("게임 없음", "No game"), local("곱셈", "Multiply"), "Color Queens", local("바둑 생사", "Go tsumego"))
    private val difficulties get() = listOf(local("쉬움", "Easy"), local("보통", "Medium"), local("어려움", "Hard"))

    override fun onResume() {
        super.onResume()
        showList()
    }

    private fun showList() {
        val body = page("Talk Alarm")
        body.caption(local("알림을 누르면 질문에 음성으로 답할 수 있어요.", "Tap a reminder to answer by voice."))
        val list = try { Reminder.read(this) } catch (_: Exception) {
            body.caption(local("저장한 알람을 읽을 수 없어요.", "Unable to read saved alarms."))
            return
        }
        if (!allowed()) body.action(local("알림 허용하기", "Allow notifications")) {
            startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
        }
        if (Build.VERSION.SDK_INT >= 31 && !exact()) {
            body.action(local("알림이 늦을 수 있어요 · 정확한 알람 허용", "Reminders may run late · Allow exact alarms")) {
                runCatching { startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName"))) }
                    .onFailure { startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))) }
            }
        }
        prefs.getString("alarmError", null)?.let { body.caption(it) }
        list.forEach { alarm ->
            val row = body.add(LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }, top = 20)
            val col = row.add(LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.tap { edit(alarm, list) }, 0, weight = 1f)
            col.caption(alarm.time, 27)
            val schedule = if (alarm.mask == 127) local("매일", "Every day") else alarm.days.joinToString(" ") { dayNames[it - 1].toString() }
            col.caption("$schedule   ·   ${gameNames[games.indexOf(alarm.game)]}", 14)
            col.caption(alarm.prompt(this), 14)
            row.add(Switch(this).apply {
                contentDescription = alarm.time
                isChecked = alarm.enabled
                setOnCheckedChangeListener { _, on ->
                    save(list.map { if (it.id == alarm.id) it.copy(enabled = on) else it }, on)
                }
            }, WRAP)
        }
        if (list.size < LIMIT) body.action(local("＋ 알람 추가", "＋ Add alarm")) { edit(null, list) }
        else body.caption(local("알람은 최대 8개까지 만들 수 있어요.", "Up to eight alarms are supported."))
        body.action(local("닫기", "Close")) { finish() }
    }

    private fun save(list: List<Reminder>, enable: Boolean) {
        check(list.size <= LIMIT)
        val data = JSONArray(list.map { it.encode() })
        if (!prefs.edit().putString("talkAlarms", data.toString()).commit()) {
            Toast.makeText(this, local("알람 저장 실패", "Unable to save alarm"), Toast.LENGTH_LONG).show()
            return
        }
        Alarms.reschedule(this)
        showList()
        if (enable && Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 71)
        }
    }

    private fun edit(previous: Reminder?, list: List<Reminder>) {
        var draft = (previous ?: Reminder()).copy(enabled = true)
        val body = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }.pad(16)
        val time = body.add(Button(this).apply { text = draft.time; textSize = 24f })
        time.setOnClickListener {
            TimePickerDialog(this, { _, hour, minute ->
                draft = draft.copy(hour = hour, minute = minute)
                time.text = draft.time
            }, draft.hour, draft.minute, true).show()
        }
        body.caption(local("반복 요일", "Repeat on"))
        val row = body.add(LinearLayout(this))
        val days = dayNames.mapIndexed { i, name ->
            row.add(ToggleButton(this).apply {
                textOn = name.toString()
                textOff = textOn
                text = textOn
                setPadding(0, 0, 0, 0)
                isChecked = draft.mask and (1 shl i) != 0
            }, 0, weight = 1f)
        }
        fun spinner(title: String, labels: List<String>, index: Int): Spinner {
            body.caption(title)
            return body.add(Spinner(this).apply {
                adapter = ArrayAdapter(this@AlarmActivity, android.R.layout.simple_spinner_dropdown_item, labels)
                setSelection(index)
            }, h = 48)
        }
        val question = spinner(local("질문", "Question"), listOf(draft.copy(evening = false).prompt(this),
            draft.copy(evening = true).prompt(this)), if (draft.evening) 1 else 0)
        val game = spinner(local("게임", "Game"), gameNames, games.indexOf(draft.game))
        val level = spinner(local("난이도", "Difficulty"), difficulties, draft.level)
        game.onItemSelectedListener = object : AdapterView.OnItemSelectedListener {
            override fun onItemSelected(p: AdapterView<*>?, v: View?, index: Int, id: Long) { level.isEnabled = index != 0 }
            override fun onNothingSelected(p: AdapterView<*>?) {}
        }
        val builder = AlertDialog.Builder(this).setTitle(local("알람", "Alarm"))
            .setView(ScrollView(this).apply { addView(body) })
            .setNegativeButton(android.R.string.cancel, null)
            .setPositiveButton(local("저장", "Save")) { _, _ ->
                draft = draft.copy(evening = question.selectedItemPosition == 1,
                    game = games[game.selectedItemPosition], level = level.selectedItemPosition)
                save(if (previous == null) list + draft else list.map { if (it.id == draft.id) draft else it }, true)
            }
        if (previous != null) builder.setNeutralButton(local("삭제", "Delete")) { _, _ ->
            save(list.filterNot { it.id == draft.id }, false)
        }
        val dialog = builder.show()
        days.forEach { button ->
            button.setOnCheckedChangeListener { _, _ ->
                draft = draft.copy(mask = days.indices.sumOf { if (days[it].isChecked) 1 shl it else 0 })
                dialog.getButton(AlertDialog.BUTTON_POSITIVE).isEnabled = Core.alarmValid(draft.hour, draft.minute, draft.mask)
            }
        }
    }
}

// Each region starts at one known non-attacking queen. Expand through shared edges
// so a puzzle always has a solution, while accepting every valid placement.
internal class Queens(level: Int, seed: Int) {
    val size = listOf(6, 8, 10)[level]
    val regions = IntArray(size * size) { -1 }
    val solution: List<Int>
    val fixed: Set<Int>
    val queens = mutableSetOf<Int>()
    val marks = mutableSetOf<Int>()
    var hints = listOf(99, 3, 1)[level]

    init {
        val random = kotlin.random.Random(seed)
        val cols = (0 until size).toList()
        var order = cols.shuffled(random)
        while (order.zipWithNext().any { (a, b) -> abs(a - b) == 1 }) order = cols.shuffled(random)
        solution = order.mapIndexed { row, col -> row * size + col }
        solution.forEachIndexed { i, cell -> regions[cell] = i }
        val frontier = solution.toMutableList()
        while (frontier.isNotEmpty()) {
            val cell = frontier.random(random)
            val adjacent = neighbours(cell, size).filter { regions[it] < 0 }
            if (adjacent.isEmpty()) frontier.remove(cell)
            else {
                val next = adjacent.random(random)
                regions[next] = regions[cell]
                frontier.add(next)
            }
        }
        fixed = solution.shuffled(random).take(if (level == 0) 2 else 1).toSet()
        queens.addAll(fixed)
    }

    fun conflict(cell: Int) = queens.any { other ->
        val dx = abs(cell % size - other % size)
        val dy = abs(cell / size - other / size)
        other != cell && (dx == 0 || dy == 0 || (dx == 1 && dy == 1) || regions[other] == regions[cell])
    }
    fun solved() = queens.size == size && queens.none { conflict(it) }
}

private fun neighbours(i: Int, n: Int) = buildList {
    if (i >= n) add(i - n)
    if (i + n < n * n) add(i + n)
    if (i % n > 0) add(i - 1)
    if (i % n < n - 1) add(i + 1)
}

// Tsumego uses the same seed positions, move limits, capture rules and greedy
// white reply as BrainGames. The tracked group must retain an original stone.
internal class Tsumego(val level: Int) {
    val size = if (level == 0) 5 else 9
    val limit = listOf(3, 5, 8)[level]
    private val seeds = listOf(listOf(1, 5, 7), listOf(10, 11, 19), listOf(55, 65, 56))[level]
    private val whites = listOf(listOf(2, 10, 12), listOf(1, 2, 12, 28), listOf(46, 47, 57, 64))[level]
    private val adjacent = List(size * size) { neighbours(it, size) }
    var board = CharArray(size * size) { if (it in seeds) 'b' else if (it in whites) 'w' else '.' }.concatToString()
    var previous = ""
    var moves = 0
    var hints = 3

    private class Group(val stones: Set<Int>, val liberties: Set<Int>)
    private fun group(b: CharSequence, start: Int): Group {
        val visited = mutableSetOf(start)
        val stack = mutableListOf(start)
        val liberties = mutableSetOf<Int>()
        while (stack.isNotEmpty()) {
            val i = stack.removeAt(stack.lastIndex)
            for (j in adjacent[i]) {
                if (b[j] == '.') liberties.add(j)
                else if (b[j] == b[start] && visited.add(j)) stack.add(j)
            }
        }
        return Group(visited, liberties)
    }

    private fun mainGroup(b: String) = seeds.filter { b[it] == 'b' }.map { group(b, it) }.maxByOrNull { it.stones.size }
    private fun simulate(cell: Int, color: Char): String? {
        if (board[cell] != '.') return null
        val b = StringBuilder(board)
        b[cell] = color
        for (n in adjacent[cell]) {
            if (b[n] == '.' || b[n] == color) continue
            val g = group(b, n)
            if (g.liberties.isEmpty()) g.stones.forEach { b[it] = '.' }
        }
        if (group(b, cell).liberties.isEmpty()) return null
        return b.toString().takeIf { it != previous }
    }

    private fun best(color: Char): Int? {
        var best: Int? = null
        var score = Int.MIN_VALUE
        board.indices.forEach { i ->
            val b = simulate(i, color) ?: return@forEach
            val liberties = mainGroup(b)?.liberties?.size ?: 0
            val value = if (color == 'b') liberties else -liberties
            if (value > score) { best = i; score = value }
        }
        return best
    }
    fun hint() = if (hints > 0) best('b')?.also { hints-- } else null

    fun alive(): Boolean {
        val group = mainGroup(board) ?: return false
        return group.liberties.count { i -> adjacent[i].all { board[it] == 'b' } } >= 2
    }
    fun lost() = !alive() && (moves >= limit || mainGroup(board) == null)
    fun play(cell: Int): Boolean {
        if (alive() || lost()) return false
        val black = simulate(cell, 'b') ?: return false
        previous = board
        board = black
        moves++
        if (!alive() && !lost()) {
            val white = best('w')?.let { simulate(it, 'w') }
            if (white != null) { previous = board; board = white }
        }
        return true
    }

    fun snapshot() = "$level:$board:$previous:$moves:$hints"
    companion object {
        fun restore(text: String?): Tsumego? = runCatching {
            val parts = requireNotNull(text).split(':')
            Tsumego(parts[0].toInt()).apply {
                require(parts[1].length == size * size && parts[1].all { it in ".bw" })
                board = parts[1]
                previous = parts[2]
                moves = parts[3].toInt()
                hints = parts[4].toInt()
                require(moves in 0..limit && hints in 0..3)
            }
        }.getOrNull()
    }
}

class ChallengeActivity : Activity() {
    private var solved = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val id = intent.data?.pathSegments?.firstOrNull()
        if (!runCatching { UUID.fromString(id).toString().equals(id, true) }.getOrDefault(false)) return finish()
        val level = intent.getIntExtra("level", 1).takeIf { it in 0..2 } ?: 1
        val body = page(local("문제를 풀고 녹음하세요", "Solve to start recording"))
        when (intent.getStringExtra("kind")) {
            "multiplication" -> multiply(body, level)
            "color_queens" -> queens(body, level)
            "go_tsumego" -> go(body, level)
            else -> record()
        }
    }

    private fun record() {
        if (solved) return
        solved = true
        startActivity(voiceIntent())
        finish()
    }

    private fun multiply(body: LinearLayout, level: Int) {
        val range = listOf(2..9, 10..50, 20..99)[level]
        val a = range.random()
        val b = range.random()
        body.caption("$a × $b", 42).gravity = Gravity.CENTER
        val field = body.add(EditText(this).apply {
            inputType = InputType.TYPE_CLASS_NUMBER
            imeOptions = EditorInfo.IME_ACTION_DONE
            gravity = Gravity.CENTER
            textSize = 26f
            hint = local("정답", "Answer")
        }, top = 16)
        fun check() {
            if (field.text.toString().toIntOrNull() == a * b) record()
            else {
                field.text.clear()
                field.error = local("다시 풀어 보세요.", "Try again.")
            }
        }
        body.action(local("확인", "Check")) { check() }
        field.setOnEditorActionListener { _, _, _ -> check(); true }
        field.requestFocus()
    }

    private fun grid(body: LinearLayout, size: Int): List<TextView> {
        val side = (resources.configuration.screenWidthDp - 40).coerceIn(200, 500) / size
        val board = body.add(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
        }, top = 20)
        val rows = List(size) { board.add(LinearLayout(this), WRAP) }
        return List(size * size) { i ->
            rows[i / size].add(TextView(this).apply {
                gravity = Gravity.CENTER
                textSize = side * .62f
                includeFontPadding = false
                setTextColor(Color.BLACK)
                contentDescription = "${i / size + 1}, ${i % size + 1}"
            }, side, side)
        }
    }

    private fun queens(body: LinearLayout, level: Int) {
        val game = Queens(level, kotlin.random.Random.nextInt())
        val colors = listOf("#d4d1ff", "#ffd796", "#a0e5ce", "#ffa7a7", "#add4ff",
            "#ffc4f1", "#e9ec93", "#ceb098", "#90e9ed", "#cfd4d9").map { Color.parseColor(it) }
        body.caption(local("행·열·색마다 퀸 한 개를 놓으세요. 대각선으로 붙일 수 없어요. 길게 누르면 ×로 표시해요.",
            "One queen per row, column and color. No adjacent diagonals. Long press to mark ×."))
        val cells = grid(body, game.size)
        val status = body.caption("")
        fun draw(hint: Int? = null) {
            cells.forEachIndexed { i, v ->
                v.background = GradientDrawable().apply {
                    setColor(colors[game.regions[i]])
                    setStroke(if (hint == i) dp(3) else 1, if (hint == i) Color.BLUE else 0x44707070)
                }
                v.text = when (i) {
                    in game.fixed -> "♛"
                    in game.queens -> "♕"
                    in game.marks -> "×"
                    else -> ""
                }
                v.setTextColor(if (game.conflict(i)) 0xffac0017.toInt() else Color.BLACK)
            }
            status.text = "${game.queens.size} / ${game.size}    ·    " + local("힌트", "Hints") + "  ${game.hints}"
            if (game.solved()) record()
        }
        cells.forEachIndexed { i, v ->
            if (i !in game.fixed) {
                v.setOnClickListener {
                    game.marks.remove(i)
                    if (!game.queens.add(i)) game.queens.remove(i)
                    draw()
                }
                v.setOnLongClickListener {
                    if (i !in game.queens && !game.marks.add(i)) game.marks.remove(i)
                    draw()
                    true
                }
            }
        }
        body.action(local("힌트", "Hint")) {
            if (game.hints > 0) {
                game.hints--
                draw(game.solution.find { it !in game.queens })
            }
        }
        body.action(local("처음부터", "Reset")) {
            game.queens.retainAll(game.fixed)
            game.marks.clear()
            draw()
        }
        draw()
    }

    private fun go(body: LinearLayout, level: Int) {
        val prefs = Store(this).prefs
        var game = Tsumego.restore(prefs.getString(SNAPSHOT, null)) ?: Tsumego(level)
        val history = mutableListOf<String>()
        body.caption(local("흑을 두어 두 집을 만드세요. 백이 자동으로 응수해요.", "Play black and form two eyes. White replies automatically."))
        val cells = grid(body, game.size)
        val status = body.caption("")
        fun draw(hint: Int? = null) {
            if (game.alive()) {
                prefs.edit().remove(SNAPSHOT).apply()
                return record()
            }
            prefs.edit().putString(SNAPSHOT, game.snapshot()).apply()
            cells.forEachIndexed { i, v ->
                v.background = GradientDrawable().apply {
                    setColor(if (hint == i) 0xff7fe9b2.toInt() else 0xffedc486.toInt())
                    setStroke(1, 0xff9a753c.toInt())
                }
                v.setTextColor(if (game.board[i] == 'w') Color.WHITE else Color.BLACK)
                v.text = if (game.board[i] == '.') "·" else "●"
            }
            status.text = if (game.lost()) local("두 집을 만들지 못했어요. 다시 도전하세요.", "Try again to make two eyes.")
                else "${game.moves} / ${game.limit}    ·    " + local("힌트", "Hints") + "  ${game.hints}"
        }
        cells.forEachIndexed { i, v ->
            v.setOnClickListener {
                val before = game.snapshot()
                if (game.play(i)) { history.add(before); draw() }
                else if (!game.lost()) status.text = local("여기에는 둘 수 없어요.", "Illegal move.")
            }
        }
        body.action(local("힌트", "Hint")) { if (!game.lost()) draw(game.hint()) }
        body.action(local("무르기", "Undo")) {
            if (history.isNotEmpty()) {
                game = Tsumego.restore(history.removeAt(history.lastIndex)) ?: game
                draw()
            }
        }
        body.action(local("다시 도전", "Retry")) {
            game = Tsumego(game.level)
            history.clear()
            draw()
        }
        draw()
    }
}
