package ai.twolab.teum

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.CalendarContract
import android.provider.CalendarContract.Events
import java.util.UUID

/** The editor receives a stable reference only. Never send text, files or transcripts. */
internal object CalendarEvent {
    const val DURATION = 30L * 60 * 1000

    fun noteId(raw: String?): String? {
        if (raw == null || raw.length != 36) return null
        val id = runCatching { UUID.fromString(raw).toString() }.getOrNull() ?: return null
        return id.takeIf { it.equals(raw, ignoreCase = true) }?.uppercase()
    }

    fun url(id: String) = "teum://note?id=" + requireNotNull(noteId(id))
    fun start(date: Long, now: Long) = if (date > now) date else now + DURATION
}

internal fun MainActivity.addNoteToCalendar(note: Note) {
    val start = CalendarEvent.start(note.date, System.currentTimeMillis())
    val intent = Intent(Intent.ACTION_INSERT, Events.CONTENT_URI).apply {
        putExtra(Events.TITLE, t("Teum 메모", "Teum note"))
        putExtra(Events.DESCRIPTION, CalendarEvent.url(note.id))
        putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, start)
        putExtra(CalendarContract.EXTRA_EVENT_END_TIME, start + CalendarEvent.DURATION)
    }
    try {
        startActivity(intent)
    } catch (_: ActivityNotFoundException) {
        toast(t("일정을 추가할 캘린더 앱이 없어요.", "No calendar app is available."))
    } catch (_: SecurityException) {
        toast(t("캘린더 편집기를 열 수 없어요.", "Could not open the calendar editor."))
    }
}
