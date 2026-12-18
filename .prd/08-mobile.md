# 08 · iOS와 Android에서 같은 기록을 다루는 방법

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · [백업](03-backup-contract.md) · [검증](04-verification.md) · [메모](05-notes.md) · [위젯](06-widgets.md) · [알람](07-talk-alarm.md) · **모바일** · [아일랜드](09-islands.md)

첫 실행에서 계정 없이 글을 쓴다. 앱을 닫고 위젯으로 돌아와 날짜와 글을 확인한다. 다른 기기를 연결한 뒤에는 같은 메모가 한 건으로 보이고, 이어서 쓴 내용이 첫 기기에 돌아와야 한다. iOS 화면의 출발점은 [ContentView](../ios/App/ContentView.swift)다. 아래 파일은 현재 소스 묶음의 `ios/`, `android/src/ai/twolab/teum/`에서 찾는다.

## 구현과 통과 기준

| 사용자 작업 | iOS 코드 | Android 코드 | 확인할 결과 |
|---|---|---|---|
| 홈에서 오늘과 연간 기록 보기 | `HomeView`, `TimeGrid` | `UiOverview.kt`, `UiYear.kt` | 현지 날짜와 주 시작일을 맞추면 같은 칸과 연속 일수 |
| 날짜를 정하고 D-Day 열기 | `DDayManager`, `ContentView` | `UiOverview.kt`, `Store.kt` | 현재 날짜에 D-Day, 날짜가 바뀌면 부호 변경. 위젯에서 같은 항목에 다시 진입 |
| 입력·편집·검색·묶기 | `DayNoteManager`, `NoteListRules` | `UiNotes.kt`, `UiBrowse.kt`, `UiDraft.kt` | 같은 글자 수와 노출 여부. 취소한 입력과 빈 글을 저장하지 않음 |
| 한 번에 녹음 시작 | [단축어](../ios/App/ContentView.swift)와 홈 녹음 버튼 | [홈 바로가기·빠른 설정 타일](../android/src/ai/twolab/teum/Recording.kt) | 등록과 마이크 허용 후 한 번에 시작한다. 잠금 해제나 OS 확인이 필요할 수 있다. |
| 녹음·사진·동영상·전사 | `AudioRecordingService`, `SpeechRecognitionService` | `Media.kt`, `OfflineSpeech.kt` | 정지 후 원본 재생과 전사 성공을 따로 확인 |
| 이미지 복사·일정 추가 | `DiaryCardView`, `NoteCalendarEditor` | `ImageShare.kt`, `CalendarEvent.kt` | [붙여넣기와 메모 링크](05-notes.md)를 대상 앱에서 확인 |
| 삭제·복원·휴지통 정리 | `DayNoteManager` | `Store.kt` | 정확히 30일인 항목은 남고 초과하면 정리 |
| 위젯에서 진입 | `WidgetBundle.swift`, `DeepLink` | `Widgets.kt`, `MainActivity.kt` | 하루·연간·주간 기록·주간 진행률·주간 시간대·빠른 메모·D-Day 7종 |
| 요일별 음성 알람과 게임 | `BrainGames`, `TalkAlarm` 관련 화면 | `Alarms.kt` | 권한·요일·시각을 확인하고 곱셈, 퀸, 바둑 문제 뒤 녹음 진입 |
| 파일 이동 | `NoteImporter`, `NoteExporter` | `Transfer.kt`, `TransferFormat.kt` | JSON과 ZIP은 ID를 대조한다. 텍스트 형식은 본문을 대조한다. 사진 원본 이동에는 ZIP을 쓴다. |
| 다른 기기와 연동 | `GitHubSyncCoordinator`, `GitHubDeviceLinkView` | `TransferGit.kt`, `TransferSync.kt`, `Pairing.kt` | [연결·충돌·오프라인 시나리오](03-backup-contract.md)의 결과와 일치 |

## 공유 경계

- `shared/src/domain.rs`에서 시간 칸, 날짜와 요일, 연속 일수, 사용자에게 보이는 글자 수, 휴지통, 검색과 알람의 공통 규칙을 계산한다. Android SQLite와 iOS 앱 그룹에는 각 OS에서 사용할 데이터를 저장한다.
- `shared/src/backup.rs`, `pair.rs`, `sync.rs`에서 복구 키, 암호화, 기기 연결과 UUID별 병합을 처리한다. Swift는 `TeumBridge.swift`와 C 모듈, Kotlin은 `Core.kt`와 `android/bridge.c`로 같은 Rust 코드를 호출한다. 데스크톱 엔진은 Rust 라이브러리를 직접 연결한다.
- 신청한 권한과 화면 상태를 소유하는 쪽이 녹음, 알람, 파일 선택, 키 보관, 네트워크 재시도와 위젯 갱신을 실행한다. iOS는 SwiftUI와 WidgetKit, Android는 Kotlin과 RemoteViews를 쓴다. iOS 다이내믹 아일랜드는 [별도 동작 기준](09-islands.md)을 따른다.
- 공개 iOS 빌드에서는 GitHub를 무료로 연결한다. App Store용 iOS 빌드는 최초 연결 시 Plus 권한을 검사한다. Android에는 결제 기능이 없다. 자동 전사는 기기 내에서 실행한다. 두 OS의 위젯 크기, 절전 정책과 정확한 알림 시각은 기기에서 확인한다.

### 처음 한 번 준비할 것

- iPhone은 단축어 앱에서 Teum 녹음 시작 동작을 찾아 홈 화면이나 지원 기기의 동작 버튼에 등록한다. 단축어는 앱을 열어 녹음을 요청한다. [잠금 화면과 다이내믹 아일랜드](09-islands.md)에서 정지·저장을 요청할 수 있다.
- Android 설정 화면에서 **홈 화면에 바로 녹음 추가** 또는 **빠른 설정에 녹음 버튼 추가**를 선택한다. 바로가기 고정은 런처가 지원해야 한다. 녹음 중에는 마이크 포그라운드 서비스를 사용한다. 앱 또는 녹음 알림에서 저장할 수 있다.
- Android의 저장 파일 전사는 Android 13 이상에서 기기 내 인식 서비스와 해당 언어 모델이 필요하다. iOS는 Apple Speech의 기기 내 인식 지원과 권한이 필요하다. 긴 녹음은 구간별로 변환하므로 전사 완료까지 시간이 걸린다.

## 빌드와 검증

저장소 루트에서 `make mobile`을 실행하면 Rust 정적 라이브러리와 XCFramework, 위젯을 포함한 iPhone용 `build/ios/Mono.app`, 두 ABI를 포함한 `build/android/Teum-debug.apk`를 만든다. `make all`은 두 데스크톱 패키지까지 만든다. iOS 설치에는 서명·프로비저닝이 필요하다. APK는 개발용 서명이다.

실기기와 계정이 필요한 항목은 [검증 방법](04-verification.md)을 따른다.
