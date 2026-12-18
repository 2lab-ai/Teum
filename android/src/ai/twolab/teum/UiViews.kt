package ai.twolab.teum

import android.app.AlertDialog
import android.app.DatePickerDialog
import android.content.Context
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.RippleDrawable
import android.content.res.ColorStateList
import android.text.*
import android.view.*
import android.view.inputmethod.InputMethodManager
import android.widget.*
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

internal const val MATCH = ViewGroup.LayoutParams.MATCH_PARENT
internal const val WRAP = ViewGroup.LayoutParams.WRAP_CONTENT
internal fun Context.dp(n: Int) = (n * resources.displayMetrics.density).roundToInt()
internal fun MainActivity.t(ko: String, en: String) = if (english) en else ko
internal val MainActivity.locale get() = if (english) Locale.US else Locale.KOREA
internal fun MainActivity.dayText(day: LocalDate) =
    day.format(DateTimeFormatter.ofPattern(t("yyyy년 M월 d일 EEEE", "EEE, MMM d, yyyy"), locale))

internal fun MainActivity.shape(color: Int, radius: Int = 16, border: Int? = null) =
    GradientDrawable().apply {
        cornerRadius = dp(radius).toFloat()
        setColor(color)
        if (border != null) setStroke(dp(1), border)
    }

internal fun <T : View> T.pad(x: Int, y: Int = x) = apply {
    val dx = context.dp(x)
    val dy = context.dp(y)
    setPadding(dx, dy, dx, dy)
}

internal fun <T : View> T.tap(block: () -> Unit) = apply {
    isFocusable = true
    setOnClickListener { block() }
    foreground = RippleDrawable(ColorStateList.valueOf(0x337d7d7d), null,
        GradientDrawable().apply {
            cornerRadius = context.dp(14).toFloat()
            setColor(Color.WHITE)
        })
}

internal fun <T : View> LinearLayout.add(view: T, w: Int = MATCH, h: Int = WRAP,
    weight: Float = 0f, top: Int = 0, left: Int = 0): T {
    fun dim(size: Int) = if (size > 0) context.dp(size) else size
    addView(view, LinearLayout.LayoutParams(dim(w), dim(h), weight).apply {
        topMargin = context.dp(top)
        marginStart = context.dp(left)
    })
    return view
}

internal fun LinearLayout.fill(view: View, left: Int = 0) = add(view, 0, weight = 1f, left = left)
internal fun MainActivity.col() = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
internal fun MainActivity.row() = LinearLayout(this).apply { gravity = Gravity.CENTER_VERTICAL }
internal fun MainActivity.card() = col().apply { background = shape(panel) }.pad(16, 14)
internal fun MainActivity.label(value: String, size: Int = 15, color: Int = ink, bold: Boolean = false) =
    TextView(this).apply {
        text = value
        textSize = size.toFloat()
        setTextColor(color)
        includeFontPadding = false
        setLineSpacing(dp(2).toFloat(), 1f)
        if (bold) setTypeface(Typeface.DEFAULT, Typeface.BOLD)
    }

internal fun MainActivity.button(title: String, primary: Boolean = false, action: () -> Unit) =
    label(title, 15, if (primary) paper else ink, true).apply {
        gravity = Gravity.CENTER
        background = shape(if (primary) ink else panel, 14)
        minHeight = dp(48)
    }.pad(14, 12).tap(action)

internal fun MainActivity.field(hint: String, body: String = "", lines: Int = 1) =
    EditText(this).apply {
        this.hint = hint
        setText(body)
        textSize = 16f
        setTextColor(ink)
        setHintTextColor(muted)
        background = shape(panel)
        if (lines == 1) setSingleLine(true) else {
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
                InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
            maxLines = lines
        }
        minHeight = dp(50)
        setSelection(body.length)
    }.pad(14, 12)

internal fun EditText.watch(block: (String) -> Unit) {
    addTextChangedListener(object : TextWatcher {
        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) {}
        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) {}
        override fun afterTextChanged(s: Editable?) { block(s.toString()) }
    })
}

internal fun MainActivity.focus(field: EditText) {
    field.requestFocus()
    field.postDelayed({
        if (field.isAttachedToWindow && field.hasFocus()) {
            getSystemService(InputMethodManager::class.java)?.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT)
        }
    }, 150)
}

internal fun MainActivity.alert() = AlertDialog.Builder(this, dialogTheme)
internal fun MainActivity.toast(text: String) = Toast.makeText(this, text, Toast.LENGTH_SHORT).show()
internal fun MainActivity.confirm(title: String, action: String, yes: () -> Unit) {
    alert().setMessage(title).setPositiveButton(action) { _, _ -> yes() }
        .setNegativeButton(t("취소", "Cancel"), null).show()
}
internal fun MainActivity.choose(title: String, values: List<String>, selected: Int, onPick: (Int) -> Unit) {
    alert().setTitle(title).setSingleChoiceItems(values.toTypedArray(), selected) { d, i ->
        d.dismiss()
        onPick(i)
    }.setNegativeButton(t("취소", "Cancel"), null).show()
}
internal fun MainActivity.pickDate(day: LocalDate, onPick: (LocalDate) -> Unit) {
    DatePickerDialog(this, dialogTheme, { _, y, m, d -> onPick(LocalDate.of(y, m + 1, d)) },
        day.year, day.monthValue - 1, day.dayOfMonth).show()
}
internal fun MainActivity.section(parent: LinearLayout, title: String) {
    parent.add(label(title, 13, muted, true), top = 24)
}
internal fun MainActivity.item(parent: LinearLayout, title: String, value: String = "", action: () -> Unit) {
    val line = row().pad(0, 13)
    line.minimumHeight = dp(52)
    line.fill(label(title))
    if (value.isNotEmpty()) line.add(label(value, 14, muted).apply {
        maxWidth = dp(136)
        maxLines = 2
        ellipsize = TextUtils.TruncateAt.END
    }, WRAP, left = 8)
    line.add(icon("next", muted), 18, 20, left = 6)
    parent.add(line.tap(action))
    parent.add(View(this).apply { setBackgroundColor(rule) }, h = 1)
}

internal fun MainActivity.actionIcon(name: String, title: String, action: () -> Unit) =
    icon(name, ink).apply { contentDescription = title }.pad(11).tap(action)

internal fun MainActivity.icon(name: String, tint: Int): View = object : View(this) {
    val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = tint
        strokeWidth = 1.85f
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
        style = Paint.Style.STROKE
    }
    override fun onDraw(canvas: Canvas) = with(canvas) {
        val s = minOf(width - paddingLeft - paddingRight, height - paddingTop - paddingBottom) / 24f
        translate((width - s * 24) / 2, (height - s * 24) / 2)
        scale(s, s)
        fun path(vararg points: Int) {
            drawPath(Path().apply {
                moveTo(points[0].toFloat(), points[1].toFloat())
                for (i in 2 until points.size step 2) lineTo(points[i].toFloat(), points[i+1].toFloat())
            }, pen)
        }
        when (name) {
            "home" -> path(2,10,12,2,22,10,21,10,21,21,15,21,15,14,9,14,9,21,3,21,3,10,2,10)
            "day" -> {
                drawRoundRect(3f,5f,21f,21f,3f,3f,pen)
                path(7,3,7,7); path(17,3,17,7); path(3,10,21,10); path(10,15,14,15)
            }
            "notes" -> {
                drawRoundRect(4f,2f,20f,22f,3f,3f,pen)
                path(8,8,16,8); path(8,12,16,12); path(8,16,13,16)
            }
            "settings" -> {
                drawCircle(12f,12f,7.5f,pen); drawCircle(12f,12f,3f,pen)
                repeat(8) { path(12,2,12,4); rotate(45f,12f,12f) }
            }
            "mic" -> {
                drawRoundRect(9f,2f,15f,14f,3f,3f,pen)
                drawArc(5f,4f,19f,18f,0f,180f,false,pen); path(12,18,12,22)
            }
            "photo" -> {
                drawRoundRect(2f,3f,22f,21f,3f,3f,pen)
                drawCircle(8f,9f,2f,pen); path(4,20,15,10,22,17)
            }
            "search" -> { drawCircle(10f,10f,7f,pen); path(15,15,21,21) }
            "add" -> { path(3,12,21,12); path(12,3,12,21) }
            "send" -> { path(5,11,12,4,19,11); path(12,4,12,20) }
            "back" -> path(15,5,8,12,15,19)
            "next" -> path(9,5,16,12,9,19)
            "more" -> { pen.style = Paint.Style.FILL; repeat(3) { drawCircle(5f+it*7,12f,1.6f,pen) } }
            "flag" -> path(5,22,5,3,20,3,16,8,20,13,5,13)
        }
        Unit
    }
}
