package ai.twolab.teum

import android.app.AlertDialog
import android.content.*
import android.graphics.Color
import android.text.TextUtils
import android.text.util.Linkify
import android.view.*
import android.widget.*
import java.time.*
import java.time.format.DateTimeFormatter

internal fun MainActivity.notePage() {
    header.add(actionIcon("search", t("검색", "Search")) {
        search = Filters(); pageLimit = 40; render()
    }, 48, 48)
    header.add(actionIcon("add", t("노트 추가", "New note")) { editNote() }, 48, 48)
    fun append(list: List<Attachment>) {
        photos += list
        render()
    }
    val input = body.add(row().apply { background = shape(panel, 22) }.pad(5))
    val compose = field(t("지금 떠오른 생각", "Quick note"), draft, 5, ::append).apply {
        setPadding(dp(4), dp(12), dp(4), dp(12))
    }
    quick = compose
    input.add(actionIcon("photo", t("사진 추가", "Add photos")) {
        media.photos(::append)
    }.apply {
        setOnLongClickListener { media.paste(::append); true }
    }, 48, 48)
    input.add(actionIcon("paste", t("사진 붙여넣기", "Paste image")) { media.paste(::append) }, 48, 48)
    input.fill(compose)
    val trailing = input.add(row(), 48, 48)
    var showingSend: Boolean? = null
    fun update() {
        val send = draft.isNotBlank() || photos.isNotEmpty()
        if (send == showingSend) return
        showingSend = send
        trailing.removeAllViews()
        trailing.add(icon(if (send) "send" else "mic", paper).pad(11).apply {
            contentDescription = if (send) t("전송", "Send") else t("녹음", "Record")
            background = shape(ink, 24)
        }.tap {
            if (!send) quickRecord()
            else if (store.save(Note(text = draft.trim(), attachments = photos))) {
                draft = ""; photos = emptyList(); selected = LocalDate.now(); render()
            }
        }, 48, 48)
    }
    compose.watch { draft = it; update() }
    update()
    if (photos.isNotEmpty()) attachments(body, photos, remove = {
        photos = photos - it
        Media.delete(this, it)
        render()
    })
    val modes = body.add(row().apply { background = pill(panel, 24) }.pad(4, 0), top = 12)
    val names = listOf(t("목록", "List"), t("달력", "Calendar"), t("연간", "Year"))
    val size = rowSize(names, 14, (resources.configuration.screenWidthDp - 2 * sideInset - 8) / 3 - 12)
    names.forEachIndexed { i, title ->
        val active = if (!calendar) i == 0 else if (yearly) i == 2 else i == 1
        modes.fill(label(title, 14, if (active) paper else muted, active).oneLine(size).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
            isSelected = active
            if (active) background = pill(ink, 21)
        }.tap { calendar = i > 0; yearly = i == 2; pageLimit = 40; render() })
    }
    val all = store.visible()
    if (calendar) { if (yearly) yearGrid(all) else monthGrid(all) }
    val visible = if (calendar) all.filter { it.day == selected } else all
    if (visible.isEmpty()) {
        body.add(label(if (calendar) t("이날의 기록이 없어요.", "No notes on this day.")
            else t("첫 노트를 남겨 보세요.", "Write your first note."), 17, muted, true).apply {
            gravity = Gravity.CENTER
        }, top = 38)
        body.add(button(if (calendar) t("이 날짜에 쓰기", "Add a note for this date") else t("노트 쓰기", "Write a note")) {
            if (calendar) editNote() else focus(compose)
        }, top = 16)
    } else noteList(body, visible)
}

internal fun MainActivity.quickRecord() = media.record()

private fun MainActivity.attachments(parent: LinearLayout, files: List<Attachment>,
    remove: ((Attachment) -> Unit)? = null, status: String? = null, processing: String? = null,
    bodyText: String = "", recordAgain: (() -> Unit)? = null, transcribe: ((Attachment) -> Unit)? = null) {
    val visual = files.filter { it.kind != "audio" }
    if (visual.isNotEmpty()) {
        val strip = row()
        parent.add(HorizontalScrollView(this).apply { addView(strip) }, top = 10)
        for (file in visual) {
            val tile = strip.add(col(), 92, left = if (file == visual.first()) 0 else 8)
            tile.add(media.thumbnail(file).apply {
                contentDescription = t("첨부 보기", "View attachment")
            }.tap { media.view(file) }, 92, 92)
            file.textOverlay?.takeIf { it.isNotBlank() }?.let { caption ->
                tile.add(label(caption, 13, muted).apply {
                    maxLines = 3
                    ellipsize = TextUtils.TruncateAt.END
                }.tap { alert().setMessage(caption).setPositiveButton(android.R.string.ok, null).show() }, top = 6)
            }
            if (remove != null) tile.add(label(t("빼기", "Remove"), 13, danger).apply {
                gravity = Gravity.CENTER
            }.pad(4, 10).tap { remove(file) })
        }
    }
    files.filter { it.kind == "audio" }.forEach { file ->
        val line = parent.add(row(), top = 8)
        val play = label("", 15, ink, true).pad(2, 13).tap { media.play(file) }.voiceButton()
        line.fill(play)
        if (remove != null) line.add(label(t("빼기", "Remove"), 14, danger).pad(8, 14).tap { remove(file) }.voiceButton(), WRAP)
        val busy = file.id == processing || VoiceService.transcribing(file)
        val interrupted = !busy && status in listOf("pending", "processing")
        val fallback = status == "failed" || interrupted
        val partial = !file.transcription.isNullOrBlank() && (fallback || busy)
        val info = parent.add(col())
        val state = info.add(label("", 13, muted))
        val actions = info.add(row(), top = 6)
        var issue: CaptureIssue? = null
        val help = label("", 14, ink, true).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
        }.pad(4, 10).tap { media.settings(issue) }.voiceButton()
        val retry = label("", 14, ink, true).apply {
            gravity = Gravity.CENTER
            minHeight = dp(48)
        }.pad(4, 10).tap {
            if (issue == CaptureIssue.SILENT && recordAgain != null) recordAgain()
            else transcribe?.invoke(file)
        }.voiceButton()
        actions.fill(help)
        actions.fill(retry, 6)
        media.audioInfo(file, fallback) { millis, reason ->
            val time = if (millis > 0L) "  " + voiceTime(millis) else ""
            play.text = "▶  " + t("녹음", "Audio") + time
            issue = when {
                busy -> null
                interrupted -> CaptureIssue.INTERRUPTED
                status == "failed" -> reason ?: if (!OfflineSpeech.available(this)) CaptureIssue.UNAVAILABLE else CaptureIssue.FAILED
                else -> null
            }
            val problem = issue
            state.text = when {
                busy -> t("기기에서 전사 중…", "Transcribing on device…")
                problem != null -> issueText(problem) + if (partial) t(" · 임시 전사문", " · Preview") else ""
                !file.transcription.isNullOrBlank() -> t("전사 완료", "Transcribed")
                else -> t("기기 내 전사", "On-device transcription")
            }
            state.setTextColor(if (problem != null) danger else muted)
            info.visibility = if (transcribe != null || busy || fallback || !file.transcription.isNullOrBlank()) View.VISIBLE else View.GONE
            actions.visibility = if (!busy && transcribe != null && (fallback || remove != null || file.transcription.isNullOrBlank()))
                View.VISIBLE else View.GONE
            help.visibility = if (problem != null) View.VISIBLE else View.GONE
            help.text = if (problem in listOf(CaptureIssue.SILENT, CaptureIssue.WEAK, CaptureIssue.PERMISSION))
                t("마이크 확인", "Check mic") else t("기기 내 전사", "Voice settings")
            retry.text = when {
                problem == CaptureIssue.SILENT && recordAgain != null -> t("다시 녹음", "Record again")
                fallback -> t("다시 전사", "Retry")
                else -> t("전사", "Transcribe")
            }
            retry.background = shape(panel, 24)
        }
        val transcript = file.transcription.orEmpty()
        if (transcript.isNotBlank() && !bodyText.contains(transcript)) {
            info.add(label(transcript, 14, muted).apply {
                maxLines = 3
                ellipsize = TextUtils.TruncateAt.END
            }.tap {
                alert().setTitle(if (partial) t("임시 전사문", "Partial transcript") else t("전사문", "Transcript"))
                    .setMessage(transcript).setPositiveButton(t("닫기", "Close"), null).show()
            }, top = 4)
        }
    }
}

internal fun MainActivity.noteList(parent: LinearLayout, notes: List<Note>) {
    val page = notes.take(pageLimit)
    val groups = if (prefs.getBoolean("compact", true)) Core.groups(page,
        prefs.getInt("charLimit", 280), prefs.getInt("gap", 30)) else page.map { listOf(it) }
    var day: LocalDate? = null
    for (group in groups) {
        val date = group.first().day
        if (day != date) {
            day = date
            section(parent, dayText(date))
        }
        val box = parent.add(card().pad(16, 6), top = 8)
        group.forEachIndexed { index, note ->
            if (index > 0) separator(box, top = 12)
            val entry = box.add(col().tap { editNote(note) })
            val meta = entry.add(row())
            val clock = note.date.local().format(DateTimeFormatter.ofPattern("HH:mm"))
            meta.fill(label(clock, 13, muted, true))
            meta.add(actionIcon("photo", t("이미지 복사 및 공유", "Copy and share as image")) {
                copyNoteImage(note)
            }.pad(15), 48, 48)
            meta.add(actionIcon("more", t("노트 메뉴", "Note options")) { noteMenu(note) }.pad(15), 48, 48)
            if (note.text.isNotBlank()) {
                val text = entry.add(label(note.text, 16).apply {
                    maxLines = 12
                    ellipsize = TextUtils.TruncateAt.END
                    setLineSpacing(dp(4).toFloat(), 1f)
                })
                if (Linkify.addLinks(text, Linkify.WEB_URLS)) {
                    text.setLinkTextColor(ink)
                    text.setOnClickListener { if (text.selectionStart < 0) editNote(note) }
                }
            }
            attachments(entry, note.attachments, status = note.transcriptionStatus, bodyText = note.text,
                recordAgain = { quickRecord() }) { file ->
                VoiceService.retry(this, note, file)
            }
        }
    }
    if (notes.size > pageLimit) parent.add(button(t("더 보기", "Show more")) {
        pageLimit += 40; render(true)
    }, top = 16)
}

private fun MainActivity.noteMenu(note: Note) {
    val options = arrayOf(t("편집", "Edit"), t("복사", "Copy"), t("내보내기", "Export"),
        t("캘린더에 추가", "Add to Calendar"), t("휴지통으로 이동", "Move to trash"))
    alert().setItems(options) { _, i ->
        when (i) {
            0 -> editNote(note)
            1 -> {
                getSystemService(ClipboardManager::class.java)?.setPrimaryClip(ClipData.newPlainText("Teum", note.text))
                toast(t("복사했어요.", "Copied."))
            }
            2 -> transfer.export(listOf(note))
            3 -> addNoteToCalendar(note)
            4 -> deleted(note)
        }
    }.show()
}

internal fun MainActivity.editNote(note: Note? = null, pending: Note? = null) {
    val initial = (pending ?: note)?.date?.local() ?: LocalDateTime.now().let {
        if (calendar && search == null) LocalDateTime.of(selected, it.toLocalTime()) else it
    }
    var date = initial.toLocalDate()
    val form = col().pad(18, 10)
    val whenLabel = form.add(label(dayText(date), 14, muted, true).pad(2, 13))
    whenLabel.tap { pickDate(date) { date = it; whenLabel.text = dayText(it) } }
    lateinit var pasteFiles: (List<Attachment>) -> Unit
    val input = form.add(field(t("노트 작성", "Write a note"), (pending ?: note)?.text.orEmpty(), 12) {
        pasteFiles(it)
    }.apply {
        minLines = 5
        gravity = Gravity.TOP or Gravity.START
    })
    val options = form.add(row(), top = 8)
    val preview = form.add(col())
    var files = (pending ?: note)?.attachments.orEmpty()
    val created = files.filter { a -> note?.attachments?.none { it.id == a.id } != false }.toMutableList()
    var status = (pending ?: note)?.transcriptionStatus
    originalEdit = note
    val id = note?.id ?: pending?.id ?: uuid()
    fun snapshot(): Note {
        val time = if (note != null && date == note.day) note.date else
            date.atTime(initial.toLocalTime()).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
        return Note(id, time, input.text.toString(), files, transcriptionStatus =
            if (files.any { it.kind == "audio" }) status else null)
    }
    currentEdit = ::snapshot
    var saved = false
    var savedId = id
    var open = true
    var processing: String? = null
    lateinit var transcribe: (Attachment) -> Unit
    lateinit var recordAgain: () -> Unit
    fun draw() {
        preview.removeAllViews()
        attachments(preview, files, { files = files - it; draw() }, status, processing,
            input.text.toString(), recordAgain, transcribe)
    }
    transcribe = { file ->
        if (processing == null && !VoiceService.transcribing(file)) {
            val originalText = input.text.toString()
            processing = file.id
            status = "pending"
            draw()
            media.transcribe(file) { text ->
                processing = null
                if (open && !saved && file in files) {
                    status = if (text.isNullOrBlank()) "failed" else "completed"
                    if (!text.isNullOrBlank()) {
                        files = files.map { if (it == file) file.copy(transcription = text) else it }
                        if (originalText.isEmpty() && input.text.isEmpty()) input.setText(text)
                    }
                    draw()
                } else if (saved) {
                    val current = store.notes().firstOrNull { it.id == savedId }
                    current?.withRecognition(file, text)?.let { store.save(it, expected = current) }
                    if (editorBack == null) render(true)
                }
            }
        }
    }
    fun addFiles(list: List<Attachment>) {
        files += list
        created += list
        draw()
    }
    pasteFiles = ::addFiles
    options.add(actionIcon("photo", t("사진", "Photos")) { media.photos(::addFiles) }, 48, 48)
    options.add(actionIcon("paste", t("사진 붙여넣기", "Paste image")) { media.paste(::addFiles) }, 48, 48)
    recordAgain = {
        media.record { audio ->
            if (captureIssue(audio) == CaptureIssue.SILENT || !OfflineSpeech.available(this)) {
                status = "failed"
                addFiles(listOf(audio))
            } else {
                addFiles(listOf(audio))
                transcribe(audio)
            }
        }
    }
    options.add(actionIcon("mic", t("녹음", "Record"), recordAgain), 48, 48)
    options.fill(label(t("더 보기", "More"), 14, ink, true).apply { gravity = Gravity.END }.pad(6, 13).tap {
        alert().setItems(arrayOf(t("음성 파일", "Audio file"), t("받아쓰기", "Dictate"))) { _, i ->
            when (i) {
                0 -> media.audio { addFiles(listOf(it)) }
                1 -> media.dictate { input.append(it) }
            }
        }.show()
    })
    draw()
    val dialog = alert().setView(ScrollView(this).apply { addView(form) })
        .setPositiveButton(t("저장", "Save"), null)
        .setNegativeButton(t("취소", "Cancel"), null)
        .apply { if (note != null) setNeutralButton(t("삭제", "Delete"), null) }
        .setCancelable(false).show()
    fun cancel() {
        if (input.text.toString() == note?.text.orEmpty() && files == note?.attachments.orEmpty() &&
            date == (note?.day ?: initial.toLocalDate())) dialog.dismiss()
        else confirm(t("변경 사항을 버릴까요?", "Discard your changes?"), t("버리기", "Discard")) { dialog.dismiss() }
    }
    editorBack = ::cancel
    dialog.setOnDismissListener {
        open = false
        editorBack = null
        originalEdit = null
        currentEdit = null
        val (kept, dropped) = created.partition { file -> saved && files.any { it.id == file.id } }
        dropped.forEach { Media.delete(this, it) }
        // The saved note owns these takes now, so their copies for a crash can go.
        kept.filter { it.kind == "audio" }.forEach { CaptureJournal.remove(this, it.id) }
    }
    dialog.setOnKeyListener { _, code, event ->
        if (code != KeyEvent.KEYCODE_BACK) false
        else { if (event.action == KeyEvent.ACTION_UP) cancel(); true }
    }
    dialog.getButton(AlertDialog.BUTTON_NEGATIVE).setOnClickListener { cancel() }
    if (note != null) dialog.getButton(AlertDialog.BUTTON_NEUTRAL).setOnClickListener {
        dialog.dismiss()
        deleted(note)
    }
    dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener {
        val text = input.text.toString().trim()
        if (text.isEmpty() && files.isEmpty()) {
            input.error = t("내용이나 첨부를 추가해 주세요.", "Enter text or attach a file.")
            return@setOnClickListener
        }
        // A restored editor may hold an older copy than the current database.
        if (note != null && store.notes().firstOrNull { it.id == note.id } != note) {
            confirm(t("원래 노트가 바뀌었어요. 새 노트로 저장할까요?", "The original has changed. Save as a new note?"),
                t("새로 저장", "Save a copy")) {
                savedId = uuid()
                if (store.save(snapshot().copy(id = savedId, text = text))) {
                    saved = true
                    dialog.dismiss()
                    render(true)
                }
            }
        } else if (store.save(snapshot().copy(text = text), expected = note)) {
            saved = true
            dialog.dismiss()
            if (calendar && search == null) selected = date
            render(true)
        }
    }
    if (note == null) focus(input)
}
