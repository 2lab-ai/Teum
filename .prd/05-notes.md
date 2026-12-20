# 05 · 메모를 남기고 다시 찾기

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · [백업](03-backup-contract.md) · [검증](04-verification.md) · **메모** · [위젯](06-widgets.md) · [알람](07-talk-alarm.md) · [모바일](08-mobile.md) · [아일랜드](09-islands.md)

Android의 노트는 SQLite에 저장한다. Rust가 목록 노출과 글자 수, 검색·묶기, 휴지통 기한을 판정한다. Android는 CSV와 Markdown을 자체 파서로 읽는다. 아래에서는 iOS 화면과 동작을 설명한다. [두 앱 대조](08-mobile.md)

**사용자는 같은 날 여러 건을 기록하고 목록·달력·검색으로 다시 찾을 수 있다.** 날짜는 묶음 기준이고, 저장과 가져오기가 같은 메모인지 판정하는 키는 UUID다. 파일로 옮길 때는 [GitHub 백업](03-backup-contract.md)과 별개인 내보내기 형식을 쓴다.

아래 표는 iOS의 동작과 확인 조건이다. 첨부나 휴지통 상태를 보존해야 하는 경우에는 이동 전후의 메모 ID와 실제 파일을 함께 대조한다.

## 1. 메모를 시작하는 방법

| 사용자가 하는 일 | 인수 조건 | 코드 |
|---|---|---|
| 메모 탭에서 목록과 달력을 오간다 | 상단 빠른 입력은 두 보기에서 공유한다. 본문과 사진이 모두 없으면 마이크가, 하나라도 있으면 전송 버튼이 나온다. | [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) · [QuickNoteInputField](../ios/App/Views/Notes/Quick/Components/QuickNoteInputField.swift) |
| 다른 탭 또는 이미 열린 메모 탭에서 `teum://quicknote`를 연다 | 표시 중인 입력란에 0.1초 간격으로 최대 20회 포커스를 요청한다. 목록 편집기나 검색 시트가 열려 있으면 요청을 버린다. 유효한 템플릿은 문구만 채운다. | [ContentView](../ios/App/ContentView.swift) · [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) |
| 글을 입력하거나 사진만 붙이고 전송한다 | 새 ID와 현재 시각으로 한 건을 만든다. 사진 선택기에서 한 번에 이미지 10개까지 선택할 수 있고, 붙여넣은 이미지도 미리보기에서 뺄 수 있다. 본문과 첨부 저장이 성공한 뒤에 입력을 비운다. | [QuickNoteInputView](../ios/App/Views/Notes/Quick/QuickNoteInputView.swift) · [QuickNoteMediaModule](../ios/App/Views/Notes/Quick/Components/QuickNoteMediaModule.swift) |
| 목록의 더하기 또는 기존 카드를 누른다 | 새 메모는 새 ID로, 편집은 기존 ID로 저장한다. 글 앞뒤 공백은 제거한다. 변경 후 취소하면 폐기할지 묻는다. 편집기에서 녹음, 음성 파일 가져오기와 사진 선택도 할 수 있다. | [DayNoteListView](../ios/App/Views/Notes/List/DayNoteListView.swift) · [EditorToolbar](../ios/App/Views/Notes/Editor/EditorToolbar.swift) · [DayNoteEditorView](../ios/App/Views/Notes/Editor/DayNoteEditorView.swift) · [EditorSaveHandler](../ios/App/Views/Notes/Editor/EditorSaveHandler.swift) |

**이미지와 본문은 같은 초안에 속한다.** [붙여넣기 처리](../ios/App/Views/Notes/Media/NoteImageInput.swift)는 시스템 붙여넣기와 키보드 입력을 받는다. 사진만 있는 메모도 저장할 수 있다. 미디어 저장이나 본문 반영이 실패하면 오류를 보여 주고 재시도할 입력을 남긴다. 달력에서도 공통 편집기를 사용해 날짜와 녹음·첨부 연결을 보존한다.

근거 — [QuickNoteMediaModule](../ios/App/Views/Notes/Quick/Components/QuickNoteMediaModule.swift) · [DayNoteEditorView](../ios/App/Views/Notes/Editor/DayNoteEditorView.swift) · [EditorSaveHandler](../ios/App/Views/Notes/Editor/EditorSaveHandler.swift)

### 녹음과 전사

마이크 입력을 한 번만 열어 녹음 파일, 파형과 기기 내 미리보기에 전달한다. 지원 기기의 임시 문장은 말하는 중에 바뀔 수 있다. 일시정지 때 소리와 시간을 멈추며, 정지 뒤에는 오디오 저장과 인식 결과를 따로 확인한다. [실시간 입력과 실패 복구](11-release-contract.md)

- **빠른 녹음**은 길이와 관계없이 녹음과 메모를 먼저 저장한다. 정지 후 전사 대기 상태가 되며 침묵이나 인식 실패로 녹음을 버리지 않는다. [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift) · [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) · [QuickNoteInputView](../ios/App/Views/Notes/Quick/QuickNoteInputView.swift)
- Apple Speech를 기기 내 모드로 실행한다. 저장한 녹음은 차례로 처리하며 화면을 닫거나 새 녹음을 시작해도 이전 전사를 취소하지 않는다. 앱 종료 후 완료까지 보장하지는 않는다. 결과 저장 시 최신 메모를 확인한다. [수정 중 전사](07-talk-alarm.md)
- **편집기**에서도 [기기 내 전사](02-architecture.md)를 요청한다. 마이크 권한과 인식 권한은 별개다. 지원하지 않는 언어나 기기에서는 녹음 재생과 전사 실패를 구별한다.

### 메모를 이미지로 복사하기

메모에서 이미지 복사를 선택하고 Threads나 X의 작성 화면에 붙여 넣는다. 앱은 게시 권한을 요구하거나 글을 대신 올리지 않는다. 붙여넣기 지원 여부와 실제로 들어간 이미지 수는 대상 앱에서 확인한다.

- [iOS 카드](../ios/App/Views/Home/Diary/DiaryCardView.swift)는 긴 글을 여러 장으로 나눌 수 있다. 복사한 장수를 확인한다.
- [Android](../android/src/ai/twolab/teum/ImageShare.kt)는 본문과 사용 가능한 사진으로 PNG 한 장을 만든다. 이미지 붙여넣기가 어려우면 공유 기능을 이용한다.
- [데스크톱](../desktop/ui/app.js)은 편집기의 글과 날짜를 한 장으로 그린다. 한 장에 담기지 않는 글은 나누어 복사한다.

### 연결된 캘린더에 추가하기

[iOS](../ios/App/Views/Notes/NoteCalendarEditor.swift)는 시스템 일정 편집기의 URL에, [Android](../android/src/ai/twolab/teum/CalendarEvent.kt)는 일정 설명에 메모 링크를 넣는다. 캘린더 계정과 시간을 고르고 저장한다. 메모가 해당 기기에 있어야 링크로 다시 열 수 있다. 캘린더 앱에 따라 설명의 링크가 자동으로 활성화되지 않을 수 있다.

데스크톱은 메모를 15분 일정으로, D-Day를 종일 일정으로 만든다. `.ics` 파일에는 메모 본문 대신 모바일에서 여는 메모 링크를 넣는다. D-Day는 제목이 포함되므로 캘린더의 공유 범위를 확인한다. 한 번 추가한 일정은 이후 메모를 수정하거나 삭제해도 자동으로 바뀌지 않는다.

## 2. 저장한 뒤 어디에 나타나는가

1. **저장** — 앱 그룹의 UserDefaults를 우선하고, 사용할 수 없으면 표준 UserDefaults를 쓴다. `dayNotes`에는 휴지통까지 포함한 메모 배열을 JSON으로 저장한다. 같은 ID는 교체하고 새 ID는 뒤에 추가한다. [AppContainer](../ios/App/DI/AppContainer.swift) · [SharedSettings](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/SharedSettings.swift) · [NoteStore](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/NoteStore.swift) · [NoteBook](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteBook.swift)
2. **실패** — 저장값 자체가 없으면 빈 목록을 연다. 기존 JSON 해독에 실패하면 일반 편집을 중단하고 오류를 표시한다. 저장 성공 뒤에만 표시 목록을 갱신하고, 위젯 갱신과 변경 알림을 요청한 뒤 동기화 대기열에 변경을 전달한다. [DayNoteManager](../ios/App/Services/DayNoteManager.swift) · [ContentView](../ios/App/ContentView.swift)
3. **표시** — 휴지통에 없고, 앞뒤 공백을 뺀 글이 있거나 녹음·사진 ID 중 하나가 있으면 보인다. 공백만 전송하면 저장돼도 목록에서 사라질 수 있다. 목록은 최신순이다. 기본 설정에서는 같은 날의 연속된 글 두 건 이상이 각각 280자 이하, 이웃한 기록 간격 30분 이내이고 첨부가 없으면 한 묶음으로 표시한다. [DayNote](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DayNote.swift) · [DayNoteListDataManager](../ios/App/Services/DayNoteListDataManager.swift) · [SharedSettings](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/SharedSettings.swift) · [PostGrouper](../ios/App/Utilities/PostGrouper.swift)
4. **연속 기록** — 보이는 메모가 하루에 여러 개여도 하루로 센다. 오늘의 첫 기록 전에는 어제까지의 연속 일수를 유지한다. 어제와 오늘 모두 비면 0이다. 변경 알림을 받으면 다시 계산한다. 한 날에 두 건을 쓰고 이후 공백이나 삭제한 메모만 있는 경우 연속 일수는 1 → 1 → 0으로 변한다. [Streak](../ios/Packages/TeumCore/Sources/TeumCore/Domain/Streak.swift) · [StreakManager](../ios/Packages/TeumApple/Sources/TeumApple/Screens/StreakManager.swift)
5. **연속 녹음**은 보이는 메모 중 녹음 첨부가 있는 날만 같은 방식으로 센다. 글과 사진만 있는 날은 제외한다. 전사 성공 여부는 조건이 아니다. 오늘 이미 녹음했는지에 따라 홈 안내가 달라진다.

**주의 · 달력에서 첨부가 있는 메모의 글을 바꾸면 첨부 연결이 사라질 수 있다.** 같은 날짜에 여러 건이 있으면 저장 순서상 첫 번째로 보이는 메모를 고른다. 본문을 입력해 저장하는 경로가 기존 ID, 선택 날짜, 새 본문만 사용해 메모를 교체한다. 첨부가 있는 메모는 목록에서 편집하고 저장 후 재생·열기를 확인한다.

근거 — [DayNoteManager](../ios/App/Services/DayNoteManager.swift) · [DayNoteCalendarView](../ios/App/Views/Notes/Calendar/DayNoteCalendarView.swift) · [DayNote](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DayNote.swift)

## 3. 찾기와 삭제

| 사용자 시나리오 | 기대 결과 | 코드 |
|---|---|---|
| 본문의 일부를 대소문자를 바꿔 검색하고 기간·글자 수·요일을 적용한다 | 보이는 메모에서 모든 조건을 충족한 것만 고른다. 날짜는 시작·종료 시각, 글자 수는 양 끝을 포함한다. 요일은 1~6개를 선택할 때만 제한한다. `Blue 바다`를 `bLUe`, 7~7자, 선택 요일 없음으로 검색하면 결과에 포함된다. | [NoteSearchManager](../ios/App/Services/NoteSearchManager.swift) · [NoteSearchService](../ios/Packages/TeumApple/Sources/TeumApple/Screens/NoteSearchService.swift) |
| 검색 결과의 본문에서 검색어를 지우고 저장한다 | 목록을 다시 읽고 검색을 재실행한다. 검색어가 남지 않은 메모가 결과에서 빠진다. | [NoteSearchView](../ios/App/Views/Notes/List/NoteSearchView.swift) |
| 검색어 없이 필터만 적용해 0건이 된다 | **주의** — 결과 배열과 검색어가 모두 비면 최근 최대 20건을 다시 표시한다. 통계도 전체로 돌아간다. | [NoteSearchView](../ios/App/Views/Notes/List/NoteSearchView.swift) · [NoteSearchManager](../ios/App/Services/NoteSearchManager.swift) |
| 목록에서 메모를 삭제한 뒤 실행 취소한다 | 즉시 휴지통으로 보낸다. 10초 이내에 마지막 한 건만 되살릴 수 있다. 묶음 삭제는 각 메모를 순서대로 삭제해 실행 취소 대상이 마지막 한 건으로 바뀐다. | [DayNoteListView](../ios/App/Views/Notes/List/DayNoteListView.swift) · [DayNoteListDataManager](../ios/App/Services/DayNoteListDataManager.swift) |
| 설정의 휴지통에서 복원·영구 삭제·전체 비우기를 선택한다 | 복원 시 삭제 시각을 지운다. 영구 삭제와 전체 비우기는 확인을 거친다. 남은 메모가 참조하지 않는 녹음에 한해 파일 삭제를 시도하고 메타데이터를 정리한다. | [TrashView](../ios/App/Views/Notes/List/TrashView.swift) · [DayNoteManager](../ios/App/Services/DayNoteManager.swift) · [AudioMetadataService](../ios/Packages/TeumApple/Sources/TeumApple/Media/AudioMetadataService.swift) |

**휴지통 경계** — 삭제 후 정확히 30×24시간이면 남는다. 1초 뒤 정리 함수를 호출하면 제거된다. 앱에서는 루트 화면이 나타날 때 정리한다. 만료 시각에 맞춘 타이머는 이 경로에 없다. [TeumApp](../ios/App/TeumApp.swift) · [NoteBook](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteBook.swift)

## 4. 파일로 내보내고 가져오기

**어디서 시작하는지가 파일에 담기는 범위를 결정한다.**

- 설정의 데이터 관리에서 형식과 통계 포함 여부를 선택한다. iOS는 ZIP과 통계 포함이 기본이며 CSV는 통계 옵션을 비활성화한다. 휴지통을 포함하는 내보내기와 검색 결과 내보내기의 대상이 다르다. [플랫폼 대조](08-mobile.md)
- 검색 결과에서 내보내면 검색 대상 메모를 전달한다. 형식·통계 옵션은 변경 가능하다. Markdown, CSV, JSON, PDF, ZIP을 선택할 수 있다. 생성한 임시 파일을 공유하고 공유 화면을 닫을 때 삭제를 시도한다. [NoteSearchView](../ios/App/Views/Notes/List/NoteSearchView.swift) · [ExportOptionsView](../ios/App/Views/Settings/Export/ExportOptionsView.swift) · [NoteExporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteExporter.swift)

### 파일을 다시 읽을 수 있는가

일반 메모 한 건과 휴지통 한 건을 첨부 없이 내보내고 같은 형식으로 가져온다. 통계는 끄고 ID 보존은 켠다. 첨부 이동은 별도의 ZIP 파일로 확인한다.

| 형식 | 동작과 제약 | 근거 |
|---|---|---|
| JSON | 본문과 ID를 유지한다. 삭제 메모 포함을 켜면 두 건 모두 활성 상태, 끄면 한 건만 가져오고 한 건을 건너뛴다. 파일에는 첨부 ID와 메타데이터가 들어간다. | [NoteExporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteExporter.swift) · [NoteImporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteImporter.swift) |
| ZIP | 루트의 `notes.json`과 첨부를 묶는다. Android는 각 파일의 크기와 CRC를 로컬 헤더에 기록한다. 한글 메모와 JPEG가 든 파일을 Swift로 읽고 다시 내보내 ID와 사진 바이트를 대조한다. | `TransferFormat.kt` · `ZipArchiver.swift` · [검증](08-mobile.md) |
| CSV | 현지 날짜와 시각을 초 단위로 기록한다. 따옴표·쉼표·여러 줄 본문을 다시 읽는지 확인한다. 서로 다른 시간대에서 같은 절대 시각을 보장하지 않는다. | `NoteImporter+Formats.swift` · `TransferProbe.kt` |
| Markdown | `###`으로 시작하는 UTC 날짜 제목을 쓴다. 밀리초까지 보존한다. 본문에 메모 경계와 같은 구분선과 날짜 제목이 있으면 글이 나뉠 수 있다. | `NoteExporter+Formats.swift` · `TextTransferTests.swift` |
| PDF · GitHub Backup | PDF는 내보내기 전용이다. 파일 가져오기의 GitHub Backup 선택은 JSON 해석기로 이어진다. 암호화된 저장소 복구는 [03](03-backup-contract.md)을 참조한다. | [ImportData](../ios/Packages/TeumCore/Sources/TeumCore/Domain/ImportData.swift) · [NoteImporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteImporter.swift) |

### 가져오기에서 데이터가 바뀌는 순서

1. 기본 선택은 ZIP, 동일 ID 건너뛰기, ID 보존·참조 검사·삭제 메모 포함이다. 파일 접근에 실패하거나 크기가 100,000,000바이트를 넘으면 중단한다. [ImportOptionsView](../ios/App/Views/Settings/Export/ImportOptionsView.swift)
2. 파일을 해석한 뒤 기본 검사에서 파일 안의 ID 중복과 100,000건 초과 등을 거른다. CSV와 Markdown은 본문 이동에 쓴다. 원래 ID와 첨부를 유지하려면 ZIP을 선택한다. **주의** — ZIP은 해석 단계에서 이미 첨부 파일을 처리한다. 이후 메모 검증이 실패해도 파일 변경까지 되돌아간다고 볼 수 없다. [NoteImporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteImporter.swift) · [ImportValidationService](../ios/Packages/TeumApple/Sources/TeumApple/Export/ImportValidationService.swift) · [NoteImporter+ZIP](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteImporter+ZIP.swift)
3. 기존 메모를 바꾸기 직전에 휴지통 포함 JSON 사본을 Documents에 쓴다. 백업 실패 시 메모 반영을 중단한다. 정상 반영 후 추가·수정·건너뜀 수를 표시한다. [DayNoteManager](../ios/App/Services/DayNoteManager.swift) · [ImportOptionsView](../ios/App/Views/Settings/Export/ImportOptionsView.swift)
4. **같은 ID의 두 메모** — 건너뛰기는 기존 글을 유지하고, 교체는 가져온 메모로 바꾼다. 새로 만들면 별도 ID가 생기고 병합은 기존 메모 본문 뒤에 구분선과 가져온 글만 덧붙인다. ID 보존을 끄거나 원본 ID가 UUID로 해석되지 않으면 새 ID를 발급하므로 기존 ID 충돌을 피한다. [NoteBook](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteBook.swift) · [NoteImporter](../ios/Packages/TeumApple/Sources/TeumApple/Export/NoteImporter.swift)
