package ai.twolab.teum

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.res.ColorStateList
import android.net.Uri
import android.widget.Switch
import java.util.Locale

internal fun MainActivity.settingsPage() {
    fun refresh() {
        Widgets.refresh(this)
        render(true)
    }
    fun option(key: String, title: String, keys: List<String>, values: List<String>, default: String) {
        val current = keys.indexOf(prefs.getString(key, default)).coerceAtLeast(0)
        item(body, title, values[current]) {
            choose(title, values, current) {
                prefs.edit().putString(key, keys[it]).apply()
                if (key == "dark") {
                    Widgets.refresh(this)
                    recreate()
                } else refresh()
            }
        }
    }
    fun toggle(key: String, title: String, default: Boolean) {
        val line = body.add(row().pad(0, 8))
        line.fill(label(title))
        val control = line.add(Switch(this).apply {
            isChecked = prefs.getBoolean(key, default)
            contentDescription = title
            thumbTintList = ColorStateList.valueOf(ink)
            trackTintList = ColorStateList.valueOf(if (isChecked) muted else rule)
            setOnCheckedChangeListener { _, value ->
                prefs.edit().putBoolean(key, value).apply()
                refresh()
            }
        }, WRAP, 42)
        line.tap { control.toggle() }
    }
    fun range(key: String, title: String, default: Int, steps: IntProgression, unit: String) {
        val current = prefs.getInt(key, default)
        val values = steps.map { "$it$unit" }
        item(body, title, "$current$unit") {
            choose(title, values, steps.indexOf(current)) {
                prefs.edit().putInt(key, steps.elementAt(it)).apply()
                render(true)
            }
        }
    }
    val sync = getSharedPreferences("teum-sync", android.content.Context.MODE_PRIVATE)
    val title = t("GitHub 백업", "GitHub backup")
    val status = when {
        !sync.contains("repo") -> t("계정 만들기 · 백업 찾기 · 기기 연결", "Set up, find a backup or link a device")
        sync.getBoolean("error", false) -> t("동기화 실패 · 다시 시도", "Sync failed · Retry")
        !sync.getBoolean("auto", true) -> t("자동 동기화 꺼짐", "Automatic sync is off")
        sync.contains("pending") -> t("동기화 대기 중", "Sync pending")
        else -> t("자동 동기화 켜짐", "Automatic sync is on")
    }
    val backup = body.add(row().apply {
        background = shape(panel, 18)
        contentDescription = title
    }.pad(16, 18).tap { transfer.github() })
    backup.add(icon("sync", ink), 24, 24)
    val detail = col()
    detail.add(label(title, 17, ink, true))
    detail.add(label(status, 13, muted), top = 6)
    backup.fill(detail, 14)
    backup.add(icon("next", muted), 20, 20, left = 8)
    section(body, t("일반", "General"))
    option("language", t("언어", "Language"), listOf("ko", "en"), listOf("한국어", "English"), "ko")
    option("dark", t("화면 테마", "Appearance"), listOf("system", "light", "dark"),
        listOf(t("시스템 설정", "System"), t("밝게", "Light"), t("어둡게", "Dark")), "system")
    section(body, t("음성 메모", "Voice notes"))
    item(body, t("말하기 알람", "Talk Alarm")) { Alarms.open(this) }
    item(body, t("홈 화면에 바로 녹음 추가", "Pin recording shortcut")) { pinRecorder() }
    item(body, t("빠른 설정에 녹음 버튼 추가", "Add recording tile")) { addRecordTile() }
    item(body, t("기기 내 전사", "On-device transcription")) { media.settings() }
    section(body, t("달력 및 위젯", "Calendar and widgets"))
    toggle("weekMonday", t("월요일부터 시작", "Start week on Monday"), false)
    val countries = listOf("KR", "US", "JP", "CN", "GB", "DE", "FR", "CA", "AU", "BR")
    option("holidayCountry", t("주요 공휴일", "Key holidays"), countries,
        countries.map { Locale.Builder().setRegion(it).build().getDisplayCountry(locale) }, "KR")
    item(body, t("위젯 표시 설정", "Widget options")) { Widgets.settings(this) }
    item(body, t("위젯 추가 방법", "How to add widgets")) { widgetGuide() }
    section(body, t("노트 표시", "Notes"))
    toggle("compact", t("짧은 글 묶어 보기", "Group short notes"), true)
    if (prefs.getBoolean("compact", true)) {
        range("charLimit", t("글자 수 제한", "Character limit"), 280, 100..500 step 20, t("자", ""))
        range("gap", t("기록 간격", "Time between notes"), 30, 5..120 step 5, t("분", " min"))
    }
    section(body, t("데이터 관리", "Data"))
    item(body, t("파일로 내보내기", "Export notes")) { transfer.export() }
    item(body, t("파일에서 가져오기", "Import notes")) { transfer.importFile() }
    item(body, t("휴지통", "Trash"), store.notes().count { it.deletedAt != null }.toString()) {
        trash = true
        pageLimit = 40
        render()
    }
    section(body, "Teum")
    item(body, t("튜토리얼 다시 보기", "View tutorial")) { review() }
    item(body, t("데이터와 개인정보", "Data and privacy")) {
        alert().setTitle(t("데이터와 개인정보", "Data and privacy"))
            .setMessage(t("노트와 첨부 파일은 기기에 저장돼요. 파일 백업은 선택한 위치에 만들어져요. 전사와 받아쓰기는 기기에서만 실행돼요. GitHub 동기화를 켜면 메모와 녹음이 저장소로 전송돼요.",
                "Notes and attachments are stored on this device. Exports go to a destination you choose. Transcription and dictation run on device. If enabled, GitHub sync sends notes and recordings to your repository."))
            .setPositiveButton(t("확인", "OK"), null).show()
    }
    fun website(page: String) {
        val uri = Uri.parse("https://github.com/2lab-ai/Teum/blob/main/store/site/$page.md")
        try {
            startActivity(Intent(Intent.ACTION_VIEW, uri))
        } catch (_: ActivityNotFoundException) {
            alert().setMessage(uri.toString()).setPositiveButton(android.R.string.ok, null).show()
        }
    }
    item(body, t("개인정보 처리방침", "Privacy policy")) { website("PRIVACY") }
    item(body, t("도움말 및 문의", "Help and support")) { website("SUPPORT") }
    @Suppress("DEPRECATION")
    val version = packageManager.getPackageInfo(packageName, 0).versionName.orEmpty()
    body.add(label("Teum  ·  $version", 13, muted), top = 18)
}
