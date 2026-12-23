# 06 · 시간 위젯과 D-Day

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · [백업](03-backup-contract.md) · [검증](04-verification.md) · [메모](05-notes.md) · **위젯** · [알람](07-talk-alarm.md) · [모바일](08-mobile.md) · [아일랜드](09-islands.md)

Android에도 동일한 7종을 등록한다. 홈 화면 배치와 갱신은 각 런처가 관리한다. Android는 반복 갱신 요청의 시각과 실제 표시 시각이 다를 수 있다. 아래에서는 iOS 화면과 동작을 설명한다. [두 앱 대조](08-mobile.md)

실제 홈 화면의 탭 인식과 갱신 시각은 기기에서 별도로 확인한다.

사용자는 홈 화면에서 하루가 얼마나 지났는지, 언제 기록을 남겼는지 확인하고 입력창으로 바로 들어간다. D-Day 위젯에는 사용자가 고른 일정 하나를 표시한다.

## 한 화면에서 한 해를 읽는 법

하루에 점 하나를 배정해 평년에는 365개, 윤년에는 366개를 그린다. 올해 남은 날은 연말까지 오늘을 제외하고 센다. 같은 날 메모가 여러 건이어도 기록한 날은 한 번만 센다. D-Day는 해당 날짜와 오늘의 차이로 계산한다.

- [iOS 홈](../ios/App/Views/Home/HomeView.swift)은 올해를 24열로 그린다. 기록한 날은 진한 점, D-Day는 둥근 사각 테두리, 오늘은 원 테두리로 표시한다. 색을 쓰지 않는다. 가까운 일정을 열거나 새 일정을 추가한다.
- [Android 연간 보기](../android/src/ai/twolab/teum/UiYear.kt)는 홈의 **한눈에 보는 올해**에서 연다. 연도를 바꾸고 점을 눌러 날짜를 고를 수 있다. 선택한 해의 기록일을 세므로 미래 날짜에 메모가 있으면 iOS 홈과 다를 수 있다. [홈](../android/src/ai/twolab/teum/UiOverview.kt)에서 연속 녹음과 전체 연속 기록을 따로 확인한다.
- [데스크톱 패널](../desktop/ui/app.js)에서도 연간 점과 남은 날, 연속 녹음을 확인한다. 앱을 열었을 때의 계산과 홈 화면 위젯의 타임라인 갱신은 시점이 다를 수 있다.

## 홈 화면에서 고를 수 있는 위젯

확장 프로그램이 등록한 위젯은 7종이다. 빠른 메모는 설정 가능한 `ConfigurableQuickNoteWidget` 한 종만 등록한다. [WidgetBundle](../ios/Widget/WidgetBundle.swift)

| 위젯 | 크기 | 표시 내용과 탭 대상 | 구현 |
|---|---|---|---|
| 하루 | 소·중·대 | 소형은 1시간씩 24개 점과 글 입력 링크. 중·대형은 15분씩 96개 점, 왼쪽은 글 입력, 오른쪽은 음성 녹음. 대형은 오늘의 최신 기록을 최대 두 건까지 표시한다. | [DayWidget](../ios/Widget/DayWidget.swift) |
| 한 해 | 대 | 21열에 하루 한 점씩 365개 또는 366개를 그린다. 지나간 날짜만 채우며 오늘 표시는 삼각형 설정을 따른다. 날짜별 링크는 없다. | [YearWidget](../ios/Widget/YearWidget.swift) |
| 주간 기록 | 소·중 | 소형은 요일별 점, 중형은 기록 수에 따른 막대와 개수다. 두 크기 모두 주간 합계를 보여주고 `week`로 연결한다. | [WeekWidget](../ios/Widget/WeekWidget.swift) |
| 주간 진행률 | 소·중·대 | 한 주 중 경과한 비율을 표시하고 `week`로 연결한다. 중형은 설정에 따라 기록 수도 표시한다. | [WeekProgressWidget](../ios/Widget/WeekProgressWidget.swift) |
| 주간 시간대 | 소·대 | 하루 2시간씩 12칸, 한 주 84칸을 경과·현재·예정으로 구분한다. 대형은 날짜별 개수를 표시할 수 있다. 두 크기 모두 `week`로 연결한다. | [WeekSlotsWidget](../ios/Widget/WeekSlotsWidget.swift) |
| 빠른 메모 | 소·중·대 | 소형은 일반 입력으로 연결한다. 중형은 템플릿을 켜면 네 개의 문구 링크를 표시한다. 끄면 최신 메모 본문을 최대 세 줄 표시하며 기록이 없을 때만 쓰기 링크를 제공한다. 대형은 템플릿을 켜도 일반 쓰기 링크가 따로 있다. | [QuickNoteIntent](../ios/Widget/QuickNoteIntent.swift) [QuickNoteWidget](../ios/Widget/QuickNoteWidget.swift) |
| D-Day | 소 | 설정에서 고른 UUID의 제목·일수·날짜를 표시한다. 일정이 없으면 빈 상태를 표시하고 상세 링크를 만들지 않는다. | [DDayWidget](../ios/Widget/DDayWidget.swift) |

## 점과 기록을 세는 기준

- **시각**은 기기 시간대와 그레고리력을 사용한다. 시간대 칸 번호는 현지 자정부터 시계에 표시된 분을 칸 길이로 나눈 몫이다. 하루는 현지 자정 이상, 다음 날 자정 미만이다. 일광 절약 시간으로 하루가 23시간이어도 15분 칸은 96개다. 주간 진행률은 두 주 시작 시각 사이에서 실제 경과한 초의 비율이다. [TimeGrid+Device](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/TimeGrid+Device.swift) [TimeGrid](../ios/Packages/TeumCore/Sources/TeumCore/Time/TimeGrid.swift) [WeekProgressWidget](../ios/Widget/WeekProgressWidget.swift)
- **주 시작일**은 기본 일요일이다. 월요일 시작을 켜면 앱이 공유 설정을 저장하고 전체 타임라인 갱신을 요청한다. 1월 1일이 속하는 주가 첫 주다. [SharedSettings](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/SharedSettings.swift) [WidgetSection](../ios/App/Views/Settings/Sections/WidgetSection.swift) [TimeGrid](../ios/Packages/TeumCore/Sources/TeumCore/Time/TimeGrid.swift) [TimeGridTests](../ios/Packages/TeumCore/Tests/TeumCoreTests/TimeGridTests.swift)
- **메모가 있는 시간**에는 진한 점과 테두리를 그린다. 하루 위젯은 현재 칸 직전까지만 채운다. 한 칸에 메모가 두 건 이상이면 개수를 넣는다. 소형의 한 점은 연속된 15분 칸 네 개를 합산한다. [DayWidget](../ios/Widget/DayWidget.swift)
- **주간 기록의 강도**는 날짜별로 각 메모 앞뒤 공백을 뺀 글자 수를 합산한다. 0자, 1–50자, 51–150자, 151자 이상을 구분한다. 음성만 있는 메모도 개수에는 들어간다. 중형 막대 높이는 네 건부터 같지만 숫자는 실제 개수다. [WeekWidget](../ios/Widget/WeekWidget.swift) [NoteIntensity](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteIntensity.swift) [DayNote](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DayNote.swift)

## 앱과 위젯이 함께 읽는 데이터

앱은 메모와 D-Day를 App Group의 `dayNotes`, `ddays`에 각각 JSON으로 저장한다. 두 저장소에 기본값으로 지정한 공유 환경이 없으면 각 프로세스의 `.standard`를 쓴다. [AppConfig](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/AppConfig.swift) [SharedSettings](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/SharedSettings.swift) [NoteStore](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/NoteStore.swift) [DDayStore](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/DDayStore.swift)

위젯은 타임라인을 만들 때 저장소를 읽는다. 휴지통에 없고 본문·녹음 ID·미디어 ID 중 하나라도 있는 메모만 포함한다. 최신 메모는 날짜가 가장 큰 항목이다. 읽기에 실패하면 빈 배열을 사용하므로 **위젯이 비어 있다는 사실만으로 데이터 삭제를 판단할 수 없다.** [WidgetData](../ios/Widget/WidgetData.swift) [NoteBook](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteBook.swift) [DayNote](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DayNote.swift)

앱의 루트 화면이 나타나거나 메모·D-Day 변경을 저장하면 전체 갱신을 요청한다. 아래 시간은 WidgetKit에 전달한 정책이다. [TeumApp](../ios/App/TeumApp.swift) [DayNoteManager](../ios/App/Services/DayNoteManager.swift) [DDayManager](../ios/Packages/TeumApple/Sources/TeumApple/Screens/DDayManager.swift)

| 대상 | 다음 갱신 요청 또는 미리 만든 항목 | 구현 |
|---|---|---|
| 하루 | 생성 시각에서 15분 후. 14시 37분 생성 시 14시 52분이다. | [DayWidget](../ios/Widget/DayWidget.swift) |
| 주간 기록·빠른 메모 | 생성 시각에서 30분 후 | [WeekWidget](../ios/Widget/WeekWidget.swift) [QuickNoteIntent](../ios/Widget/QuickNoteIntent.swift) |
| 주간 진행률·주간 시간대 | 현재부터 한 시간 간격으로 24개를 준비하고 끝에서 갱신 | [WeekProgressWidget](../ios/Widget/WeekProgressWidget.swift) [WeekSlotsWidget](../ios/Widget/WeekSlotsWidget.swift) |
| 한 해·D-Day | 현지 날짜가 바뀌는 시각 | [YearWidget](../ios/Widget/YearWidget.swift) [DDayWidget](../ios/Widget/DDayWidget.swift) |

## 위젯에서 앱으로 돌아오는 경로

앱은 `teum` 스킴을 등록한다. 실기기의 최초 튜토리얼이 끝나 메인 탭이 표시되는 상태가 기준이다. URL 파서는 스킴·호스트의 대소문자를 구별하지 않는다. 알 수 없는 호스트, 잘못된 UUID, 존재하지 않는 날짜는 화면 전환 전에 거른다. [Info.plist](../ios/App/Info.plist) [ThemedRootView](../ios/App/Views/Root/ThemedRootView.swift) [DeepLink](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DeepLink.swift) [ContentView](../ios/App/ContentView.swift)

| 입력 | 메인 탭에서 발생하는 동작 | 구현 |
|---|---|---|
| `teum://quicknote` | 메모 탭이 나타나거나 이미 열린 상태에서 입력란에 포커스를 요청한다. 편집·검색 시트가 열려 있으면 요청을 버린다. | [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) [DayNoteListView](../ios/App/Views/Notes/List/DayNoteListView.swift) |
| `teum://quicknote?template=learned` | `grateful`, `accomplished`, `learned`, `feeling` 중 일치하는 문구를 미리 넣는다. 모르는 값이면 문구를 넣지 않고 포커스만 요청한다. | [QuickNoteManager](../ios/App/Services/QuickNoteManager.swift) [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) [QuickNoteInputView](../ios/App/Views/Notes/Quick/QuickNoteInputView.swift) |
| `teum://voicenote` | 메모 탭에서 녹음을 요청한다. 마이크 권한이 이미 거부되어 있으면 설정으로 가는 안내를 띄운다. | [ContentView](../ios/App/ContentView.swift) [QuickNoteAudioModifier](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModifier.swift) [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift) |
| `teum://dday?id=<UUID>` | D-Day 탭을 선택한다. 일치하는 항목이 있으면 상세 화면을 연다. 처리한 ID는 비워 두어 같은 링크로 다시 들어올 수 있다. | [ContentView](../ios/App/ContentView.swift) [DDayListView](../ios/App/Views/DDay/DDayListView.swift) |
| `teum://week` · `teum://daynote?date=2026-03-01` | 주간 위젯 세 종은 **오늘 날짜**를 전달한다. 날짜 링크는 지정일을 전달한다. 목록에서 날짜 변경을 받으면 해당 날짜의 첫 메모를 편집하거나 빈 편집기를 연다. 달력에서는 선택일을 바꾼다. | [ContentView](../ios/App/ContentView.swift) [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) [DayNoteListView](../ios/App/Views/Notes/List/DayNoteListView.swift) [DayNoteCalendarView](../ios/App/Views/Notes/Calendar/DayNoteCalendarView.swift) |

## D-Day를 추가하고 관리하기

1. D-Day 탭에서 추가를 누르고 제목·날짜·색상을 정한다. 저장 시 새 UUID를 부여하고, 수정 시 같은 UUID를 유지한다. 상세 화면이나 목록에서 삭제할 수 있다. [DDayDetailView](../ios/App/Views/DDay/DDayDetailView.swift) [DDayListView](../ios/App/Views/DDay/DDayListView.swift)
2. 목록과 위젯은 현지 날짜끼리 비교한다. 사흘 전부터 목표일이 이틀 지날 때까지 표기는 `D-3` → `D-2` → `D-1` → `D-Day` → `D+1` → `D+2`다. [DDay](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DDay.swift) [DDayListView](../ios/App/Views/DDay/DDayListView.swift) [DDayWidget](../ios/Widget/DDayWidget.swift)
3. 연간 위젯은 같은 날 여러 일정이 있으면 저장 배열의 마지막 항목을 사용한다. 일반 모드에서는 그 색을 점 안에 칠하고 강조 모드에서는 생략한다. 진한 점과 테두리는 메모 유무를 나타낸다. [YearWidget](../ios/Widget/YearWidget.swift)
4. 저장 데이터를 해석할 수 없으면 앱은 편집을 거부하고 오류를 표시한다. 사용자가 폐기를 선택한 후에도 읽기에 실패할 때만 빈 목록을 덮어쓴다. [ContentView](../ios/App/ContentView.swift) [DDayManager](../ios/Packages/TeumApple/Sources/TeumApple/Screens/DDayManager.swift)

## 인수 시나리오

| 조건과 조작 | 관측할 결과 | 코드로 대조할 지점 |
|---|---|---|
| 서울에서 2026-03-01 14시 30분에 시간 격자를 계산한다. | 소형 하루는 14칸, 중·대형은 58칸이 차고, 주간 시간대의 현재 칸은 0부터 세어 7번이다. 연간 경과일은 59일이다. | [TimeGridTests](../ios/Packages/TeumCore/Tests/TeumCoreTests/TimeGridTests.swift) |
| 같은 날 14시 02분과 14시 21분에 쓴 두 메모를 불러온다. 한 건을 휴지통에 보낸다. | 소형은 14시 점 하나에 2를 표시하다가 숫자 없이 테두리만 남는다. 중·대형은 테두리가 두 칸에서 한 칸으로 줄어든다. | [DayWidget](../ios/Widget/DayWidget.swift) |
| 홈 탭에 있을 때와 메모 탭에서 앱을 배경으로 보냈을 때 각각 빠른 메모 URL을 연다. | 두 경로 모두 2초 안에 커서를 얻고 0.5초 뒤에도 포커스를 유지하는 것이 UI 테스트의 판정 기준이다. 이 테스트는 시스템으로 URL을 직접 연다. | [QuickNoteLinkUITests](../ios/UITests/QuickNoteLinkUITests.swift) |
| 위젯에 선택한 일정을 삭제한 뒤 타임라인을 다시 만든다. | 다른 일정이 있어도 빈 상태로 바뀌고 상세 링크가 사라진다. | [DDayWidget](../ios/Widget/DDayWidget.swift) |
| 잘못된 날짜 `2026-02-30` 또는 UUID가 빠진 D-Day 링크를 전달한다. | 파서 결과는 `nil`이고 현재 탭을 유지한다. | [DeepLinkTests](../ios/Packages/TeumCore/Tests/TeumCoreTests/Domain/DeepLinkTests.swift) [ContentView](../ios/App/ContentView.swift) |
| 테스트 저장소에 손상된 D-Day JSON을 넣고 추가를 시도한다. | 원본 바이트를 보존한다. 폐기를 명시적으로 선택한 뒤에야 새 일정을 저장할 수 있다. | [DDayManagerTests](../ios/Packages/TeumApple/Tests/TeumAppleTests/DDayManagerTests.swift) |

## 설정과 실제 동작이 갈리는 지점

- **D-Day 테두리** 토글은 저장되지만, 연간 점을 그리는 함수는 해당 설정을 참조하지 않는다. 토글로 일정 색이나 메모 테두리를 숨길 수 있다고 안내하지 않는다. [WidgetSection](../ios/App/Views/Settings/Sections/WidgetSection.swift) [SettingsView](../ios/App/Views/Settings/SettingsView.swift) [YearWidget](../ios/Widget/YearWidget.swift)
- **기본 템플릿** 선택값은 위젯 설정에 담긴다. 일반 쓰기 링크는 항상 `template: nil`을 사용한다. 특정 문구를 원할 때는 중·대형에서 해당 템플릿을 직접 누른다. [QuickNoteIntent](../ios/Widget/QuickNoteIntent.swift) [QuickNoteWidget](../ios/Widget/QuickNoteWidget.swift)
- **반복 진입**은 별도 확인이 필요하다. 같은 위젯을 두 번 눌러 상세가 다시 열리는지, 앱을 처음 띄울 때 날짜 변경 이벤트가 전달되는지 기기에서 확인한다. [DDayListView](../ios/App/Views/DDay/DDayListView.swift) [DayNoteListView](../ios/App/Views/Notes/List/DayNoteListView.swift) [DayNoteCalendarView](../ios/App/Views/Notes/Calendar/DayNoteCalendarView.swift)

## 하루 위젯 미리보기

소형도 원본 데이터는 15분 단위 96개다. 매 시간의 첫 인덱스부터 최대 4개를 더해 24개의 점을 그린다. 미리보기나 이전 타임라인에 0개, 24개, 95개만 있어도 없는 칸은 0으로 계산한다. 소형의 7시와 23시, 중·대형의 95번 칸까지 그리는 동안 확장 프로세스가 종료되지 않아야 한다.
