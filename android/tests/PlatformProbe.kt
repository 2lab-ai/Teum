package ai.twolab.teum

import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime

// Host JVM test. After aapt2 link and javac generate R classes in $work/r:
// source tools/android-env.sh
// "$KOTLIN_HOME/bin/kotlinc" android/src android/tests/PlatformProbe.kt -jvm-target 1.8 -cp "$ANDROID_JAR:$work/r" -include-runtime -d "$work/platform.jar"
// java -cp "$work/platform.jar:$ANDROID_JAR:$work/r" ai.twolab.teum.PlatformProbeKt
// No Android API calls or JNI loads. Notification delivery still requires a device.

private fun schedules() {
    val now = ZonedDateTime.of(2026, 3, 1, 7, 0, 0, 0, ZoneId.of("Asia/Seoul"))
    for (day in 1..7) {
        val next = Instant.ofEpochMilli(nextAlarm(now, day, 7, 0)).atZone(now.zone)
        check(next == now.plusDays(if (day == 1) 7L else day - 1L))
        check(next.dayOfWeek.value % 7 + 1 == day)
    }
    check(nextAlarm(now, 1, 7, 1) == now.plusMinutes(1).toInstant().toEpochMilli())
    for ((month, day, hours) in listOf(Triple(3, 1, 167L), Triple(10, 25, 169L))) {
        val sunday = ZonedDateTime.of(2026, month, day, 7, 0, 0, 0, ZoneId.of("America/New_York"))
        val next = Instant.ofEpochMilli(nextAlarm(sunday, 1, 7, 0)).atZone(sunday.zone)
        check(next == sunday.plusWeeks(1) && Duration.between(sunday, next).toHours() == hours)
    }
}

private fun queens() {
    for (level in 0..2) repeat(200) { seed ->
        val g = Queens(level, seed)
        check(!g.solved())
        check(g.size == listOf(6, 8, 10)[level])
        check(g.fixed.size == if (level == 0) 2 else 1)
        check(g.regions.all { it in 0 until g.size })
        g.queens.addAll(g.solution)
        check(g.solved())
        val first = g.solution.first()
        g.queens.remove(first)
        g.queens.add((first + 1) % g.size)
        check(!g.solved())
    }
}

private fun tsumego() {
    val paths = listOf(listOf(3), listOf(9, 3, 1), listOf(54, 63, 74, 73))
    check(Tsumego.restore("invalid snapshot") == null)
    paths.forEachIndexed { level, moves ->
        var g = Tsumego(level)
        check(!g.play(g.board.indexOf('w')))
        check(g.hint() != null && g.hints == 2)
        for (cell in moves) {
            check(!g.alive() && !g.lost())
            check(g.play(cell))
            val saved = g.snapshot()
            g = checkNotNull(Tsumego.restore(saved))
            check(saved == g.snapshot())
        }
        check(g.alive() && !g.lost() && !g.play(0))
    }
}

private fun widgetProgress() {
    val zone = ZoneId.of("America/New_York")
    val day = java.time.LocalDate.of(2026, 3, 8)
    val before = ZonedDateTime.of(2026, 3, 7, 23, 59, 0, 0, zone)
    val during = ZonedDateTime.of(2026, 3, 8, 13, 0, 0, 0, zone)
    val after = ZonedDateTime.of(2026, 3, 9, 0, 0, 0, 0, zone)
    check(widgetDayProgress(before, day) == 0f)
    check(widgetDayProgress(after, day) == 1f)
    // March 8, 2026 is a 23-hour local day. 13:00 is 12 elapsed hours.
    check(kotlin.math.abs(widgetDayProgress(during, day) - 12f / 23f) < .0001f)
}

fun main() {
    schedules()
    queens()
    tsumego()
    widgetProgress()
    println("PlatformProbe OK · 7 weekdays, two DST transitions, 600 Queens boards, 3 Go puzzles, widget progress and snapshots")
}
