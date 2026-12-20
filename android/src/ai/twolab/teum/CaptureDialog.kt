package ai.twolab.teum

import android.app.AlertDialog
import android.app.Dialog
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.drawable.ColorDrawable
import android.view.Gravity
import android.view.View
import android.view.Window
import android.widget.ScrollView
import android.view.accessibility.AccessibilityNodeInfo

internal fun MainActivity.voicePanel(content: View, cancelable: Boolean) = Dialog(this, dialogTheme).apply {
    requestWindowFeature(Window.FEATURE_NO_TITLE)
    setCancelable(cancelable)
    setContentView(ScrollView(this@voicePanel).apply {
        background = shape(paper, 24)
        clipToOutline = true
        addView(content)
    })
    window?.setBackgroundDrawable(ColorDrawable(Color.TRANSPARENT))
    show()
    window?.setLayout(minOf(dp(420), resources.displayMetrics.widthPixels - dp(32)), WRAP)
}

internal fun <V : View> V.voiceButton() = apply {
    accessibilityDelegate = object : View.AccessibilityDelegate() {
        override fun onInitializeAccessibilityNodeInfo(host: View, info: AccessibilityNodeInfo) {
            super.onInitializeAccessibilityNodeInfo(host, info)
            info.className = android.widget.Button::class.java.name
        }
    }
}

private class CaptureWaveform(private val host: MainActivity) : View(host) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = host.ink
        strokeCap = Paint.Cap.ROUND
    }
    private val levels = FloatArray(48)

    init { importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO }

    fun push(level: Float) {
        levels.copyInto(levels, 0, 1)
        levels[levels.lastIndex] = level
        postInvalidateOnAnimation()
    }

    override fun onDraw(canvas: Canvas) {
        val dx = width / levels.size.toFloat()
        val middle = height / 2f
        paint.strokeWidth = minOf(dx * .52f, host.dp(3).toFloat())
        for (i in levels.indices) {
            val x = dx * (i + .5f)
            val half = maxOf(.5f, (middle - paint.strokeWidth) * levels[i])
            paint.alpha = 90 + 165 * i / levels.lastIndex
            canvas.drawLine(x, middle - half, x, middle + half, paint)
        }
    }
}

/** Progress only repaints the waveform and changed text. Stable controls stay below the preview. */
internal class CaptureDialog(
    private val a: MainActivity,
    toggle: () -> Unit,
    stop: (Boolean) -> Unit
) {
    private val dialog: Dialog
    private val dot = View(a)
    private val status = a.label("", 16, a.ink, true)
    private val timer = a.label("00:00", 25, a.ink, true).apply { fontFeatureSettings = "tnum" }
    private val waveform = CaptureWaveform(a)
    private val detail = a.label("", 13, a.muted, true)
    private val caption = a.label("", 17).apply {
        setLines(3)
        setLineSpacing(a.dp(4).toFloat(), 1f)
    }
    private val pause = a.button(a.t("일시정지", "Pause"), action = toggle)
    private val save = a.button(a.t("중지하고 저장", "Stop and save"), true) { stop(true) }
    private var confirm: AlertDialog? = null
    private val discard = a.label(a.t("버리기", "Discard"), 14, a.muted).apply {
        minHeight = a.dp(48)
        gravity = Gravity.CENTER
    }.pad(8, 8).tap {
        confirm = a.alert().setMessage(a.t("녹음을 버릴까요?", "Discard this recording?"))
            .setPositiveButton(a.t("버리기", "Discard")) { _, _ -> stop(false) }
            .setNegativeButton(a.t("취소", "Cancel"), null).show()
    }
    private var micIssue: CaptureIssue? = null
    private var canPause = false
    private val help = a.label(a.t("기기 내 전사", "Voice settings"), 14, a.ink, true).apply {
        minHeight = a.dp(48)
        gravity = Gravity.CENTER
    }.pad(4, 8).tap {
        if (canPause) toggle()
        a.media.settings(micIssue)
    }
    private var lastSecond = -1L

    init {
        val body = a.col().pad(20, 16)
        val top = body.add(a.row())
        top.add(dot, 9, 9)
        top.fill(status, 8)
        top.add(timer, WRAP, left = 8)
        body.add(waveform, h = 65, top = 16)
        body.add(detail, top = 14)
        body.add(caption, top = 8)
        val buttons = body.add(a.row(), top = 20)
        buttons.add(pause, 0, weight = 1f)
        buttons.add(save, 0, weight = 1.45f, left = 10)
        val footer = body.add(a.row(), top = 4)
        footer.fill(help)
        footer.fill(discard, 8)
        listOf(pause, save, help, discard).forEach { it.voiceButton() }
        dialog = a.voicePanel(body, cancelable = false)
    }

    fun phase(ready: Boolean, paused: Boolean, closing: Boolean) {
        canPause = ready && !paused && !closing
        status.text = when {
            closing -> a.t("마치는 중", "Finishing")
            !ready -> a.t("마이크 준비 중", "Preparing mic")
            paused -> a.t("일시정지", "Paused")
            else -> a.t("녹음 중", "Recording")
        }
        dot.background = a.shape(if (ready && !paused && !closing) a.danger else a.muted, 5)
        pause.text = if (paused) a.t("계속 녹음", "Resume") else a.t("일시정지", "Pause")
        for (control in listOf(pause, save, help, discard)) {
            control.isEnabled = !closing && (ready || control === discard)
            control.alpha = if (control.isEnabled) 1f else .45f
        }
        if (closing) confirm?.dismiss()
    }

    fun sample(level: Float, millis: Long) {
        waveform.push(level)
        val seconds = millis / 1000
        if (lastSecond != seconds) {
            lastSecond = seconds
            timer.text = voiceTime(millis)
        }
    }

    fun preview(text: String, input: CaptureIssue?, engine: CaptureIssue?) {
        micIssue = input ?: engine
        help.text = if (input != null) a.t("마이크 확인", "Check mic") else a.t("기기 내 전사", "Voice settings")
        detail.text = micIssue?.let { a.issueText(it) } ?: a.t("실시간 전사 · 미리보기", "Live transcript · Preview")
        caption.setTextColor(if (text.isBlank()) a.muted else a.ink)
        caption.text = when {
            text.isNotBlank() -> text.takeLast(240)
            input != null -> a.t("마이크 음소거와 입력 장치를 확인하세요.", "Check the mute switch and microphone source.")
            engine != null -> a.t("녹음은 저장할 수 있어요. 음성 설정을 확인하세요.", "You can save the audio. Check voice settings.")
            else -> a.t("말하면 여기에 글이 나타나요.", "Your words will appear here.")
        }
        caption.post {
            val lines = caption.layout ?: return@post
            caption.scrollTo(0, lines.getLineTop((lines.lineCount - 3).coerceAtLeast(0)))
        }
    }

    fun dismiss() {
        confirm?.dismiss()
        dialog.dismiss()
    }
}
