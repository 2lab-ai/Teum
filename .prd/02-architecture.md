# 02 · 앱에서 저장한 기록이 위젯과 백업에 도달하는 경로

Status: in-progress

[1.0 기준 원본 iOS 동작과 인수 순서](10-ios-baseline.md) · [녹음과 계정 연결 검증](11-release-contract.md)

[제품](01-spec.md) · **구조** · [백업](03-backup-contract.md) · [검증](04-verification.md) · [메모](05-notes.md) · [위젯](06-widgets.md) · [알람](07-talk-alarm.md) · [모바일](08-mobile.md) · [아일랜드](09-islands.md)

**메모 하나의 상태를 확인하는 지점은 세 곳이다.** 앱이 로컬 저장소에 썼는지, 위젯이 그 값을 다시 읽었는지, 원격에서 첨부까지 복원할 수 있는지 각각 확인해야 한다. 앱은 저장 후 위젯 갱신과 동기화를 요청한다. 두 작업의 완료를 기다리지 않고 화면을 갱신한다.

## 녹음과 연결의 경계

마이크 입력 → PCM → 파일·파형·부분 인식 → 정지 → 저장한 파일의 최종 전사 → 최신 메모 확인 순으로 처리한다. iOS는 LiveVoiceCapture, Android는 CaptureAudio와 CaptureSpeech, Mac은 LiveCapture와 KoreanDictation을 사용한다. 데스크톱 첫 연결 화면은 계정과 토큰을 임시로 입력받고 Rust 엔진의 표준 입력으로 전달한다. 계정 조회, 개인 저장소 목록, 마커와 첨부 검증, 병합과 기기 키 보관을 거쳐 화면에는 연결 상태가 돌아온다. [1.0 계약](11-release-contract.md)

## 공통 코드와 운영체제의 책임

메모별 병합은 네 앱이 공통으로 호출하는 `shared/src/sync.rs`에서 판정한다. [자동 동기화](03-backup-contract.md)는 마지막으로 일치한 기준을 사용한다. 명시적인 수동 복원만 전체 교체 경로로 들어간다. [데스크톱](09-islands.md)은 두 OS에서 같은 WebKit 화면을 사용한다.

같은 규칙을 두 언어로 관리하면 윤일, 글자 수, 알람 시간 경계에서 결과가 달라질 수 있다. Swift는 C 모듈을 불러오고 Kotlin은 JNI로 동일한 Rust 함수를 호출한다. 날짜의 현지 시간대와 녹음·사진 권한은 각 기기에서 결정한다. 자세한 호출부는 [모바일 구조](08-mobile.md)에 있다.

| 작업 | 공유하는 계산과 형식 | iOS | Android |
|---|---|---|---|
| 메모 | 글자 수, 표시 조건, 검색, 글 묶음, 휴지통 만료 | SwiftUI와 앱 그룹 | Kotlin Views와 SQLite |
| 시간·위젯 | 시간 칸, 요일 순서, 일수 차, 연속 기록 | WidgetKit 타임라인 | AppWidgetProvider와 RemoteViews |
| 알람 | 유효 시각·요일, 기본 질문 | 로컬 알림 | AlarmManager와 알림 채널 |
| 백업 | 복구 문구·키 유도·파일 인증과 암복호화 | Keychain, Swift 네트워크 계층 | Android Keystore, JobScheduler, HTTPS |

## 1. iOS 앱과 위젯의 경계

`Teum` 스킴은 앱 `Mono`와 테스트 `Tests`·`UITests`를 연결한다. 프로젝트의 iOS 배포 대상은 18.5이고 앱과 위젯의 기기 종류는 iPhone과 iPad다. [Teum](../ios/Teum.xcodeproj/xcshareddata/xcschemes/Teum.xcscheme) [project.pbxproj](../ios/Teum.xcodeproj/project.pbxproj)

| 실행 단위 | 실제 책임과 연결 | 근거 |
|---|---|---|
| 앱 | SwiftUI 루트가 컨테이너 한 개를 보유한다. 알림 대리자를 시작 시 연결하고 화면에 의존 객체를 전달한다. | [TeumApp](../ios/App/TeumApp.swift) [AppContainer](../ios/App/DI/AppContainer.swift) |
| 위젯 확장 | 타임라인을 만들 때 메모·D-Day·공휴일을 읽는다. 입력은 딥링크로 앱에 넘긴다. | [WidgetBundle](../ios/Widget/WidgetBundle.swift) [WidgetData](../ios/Widget/WidgetData.swift) [ContentView](../ios/App/ContentView.swift) |
| TeumCore | 시간·메모·알람·링크·백업 형식의 값과 규칙을 정의한다. 날짜 계산에 시간대와 주 시작일을 받는다. 모바일 빌드에서는 TeumNative 모듈을 통해 공통 Rust 코어를 호출한다. | [TeumCore 패키지](../ios/Packages/TeumCore/Package.swift) [TimeGrid](../ios/Packages/TeumCore/Sources/TeumCore/Time/TimeGrid.swift) |
| TeumWidgetSupport | 앱과 위젯에서 함께 쓰는 저장소, 표시 설정, 녹음 상태와 정지 동작을 제공한다. 위젯은 본 앱의 녹음기와 네트워크 서비스를 링크하지 않는다. | [공유 모듈](../ios/Packages/TeumApple/Sources/TeumWidgetSupport) [대상 구성](../ios/Packages/TeumApple/Package.swift) |
| TeumApple | 코어를 불러와 Apple 저장소·미디어·알림·외부 API와 연결한다. 동기화 조정과 저장소 읽기를 담당한다. | [TeumApple 패키지](../ios/Packages/TeumApple/Package.swift) [GitHubSyncCoordinator](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/GitHubSyncCoordinator.swift) |
| BrainGames · FluidIsland | 앱은 두 패키지를 연결한다. Talk Alarm이 BrainGames에서 곱셈·컬러 퀸·사활을 선택한다. 다이내믹 아일랜드의 녹음 표시와 동작에는 [Live Activity](09-islands.md)를 사용한다. | [project.pbxproj](../ios/Teum.xcodeproj/project.pbxproj) [BrainGames 패키지](../ios/Packages/BrainGames/Package.swift) [FluidIsland 패키지](../ios/Packages/FluidIsland/Package.swift) [TalkAlarmChallengeView](../ios/App/Views/TalkAlarm/TalkAlarmChallengeView.swift) |

## 2. 메모 한 건을 쓴 뒤

1. **준비.** `AppContainer`가 만든 한 개의 `SyncQueueManager`를 메모 변경 관찰자와 GitHub 서비스에 넘긴다. 화면의 메모 관리자와 미디어 서비스는 같은 UserDefaults를 사용하는 저장소를 각각 만든다. [AppContainer](../ios/App/DI/AppContainer.swift) [DayNoteManager](../ios/App/Services/DayNoteManager.swift)
2. **변경.** 일반 저장은 `NoteStore.load`로 휴지통을 포함한 배열을 읽고 `NoteBook.save`로 같은 UUID를 교체하거나 새 항목을 추가한다. 사진·녹음 ID가 누락된 객체를 넘겨도 이전 객체의 ID를 자동으로 채우지 않는다. [NoteStore](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/NoteStore.swift) [NoteBook](../ios/Packages/TeumCore/Sources/TeumCore/Domain/NoteBook.swift)
3. **화면과 위젯.** 저장에 성공하면 앱이 보이는 메모를 갱신하고 `reloadAllTimelines` 및 `dayNoteDataChanged`를 보낸다. 연속 기록은 이 알림을 받아 다시 계산한다. 위젯은 자체 타임라인에서 저장소를 다시 읽는다. [DayNoteManager](../ios/App/Services/DayNoteManager.swift) [StreakManager](../ios/Packages/TeumApple/Sources/TeumApple/Screens/StreakManager.swift) [WidgetData](../ios/Widget/WidgetData.swift)
4. **원격 반영.** 메모 관리자가 추가·수정·삭제·복원 이벤트를 보낸다. 관찰자가 합친 변경을 큐에 넣는다. 인증·시드·저장소 등 조건이 맞을 때 전송기를 구성한다. [병합과 삭제 기준](03-backup-contract.md) [DayNoteManager](../ios/App/Services/DayNoteManager.swift) [NoteSyncObserver](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/Queue/NoteSyncObserver.swift) [GitHubSyncService](../ios/Packages/TeumApple/Sources/TeumApple/GitHubSync/GitHubSyncService.swift)

## 3. 저장 위치와 읽을 수 없을 때의 동작

| 데이터 | 위치 · 읽는 쪽 | 실패 시 관찰할 값 |
|---|---|---|
| 메모·D-Day | 앱과 위젯이 App Group의 `dayNotes`·`ddays`에서 JSON을 읽는다. 공유 기본값을 열지 못하면 저장소는 프로세스별 표준값을 쓴다. | 저장값이 없으면 빈 목록. 손상된 값이면 앱의 일반 편집을 중단하고 오류를 표시한다. 위젯은 두 경우 모두 빈 목록을 반환한다. [AppConfig](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/AppConfig.swift) [SharedSettings](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/SharedSettings.swift) [DDayStore](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/DDayStore.swift) [ContentView](../ios/App/ContentView.swift) |
| 녹음·사진 | 녹음은 공유 컨테이너의 `AudioRecordings`, 사진은 Documents의 `Media` 아래에 저장한다. | 메모의 첨부 ID와 로컬 파일을 대조하고 실제로 재생·열기까지 검사한다. 파일과 메모는 별도로 저장된다. [AppConfig](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/AppConfig.swift) [MediaManager](../ios/Packages/TeumApple/Sources/TeumApple/Media/MediaManager.swift) [DayNote](../ios/Packages/TeumCore/Sources/TeumCore/Domain/DayNote.swift) |
| 알람 | 저장된 `talkAlarms`와 시스템의 대기 중인 알림 요청은 별개다. | 권한 거절 시 목록과 실제 예약 건수가 다를 수 있다. 다시 예약할 때 활성 요일 수와 대기 요청 수를 비교한다. [TalkAlarmStore](../ios/Packages/TeumApple/Sources/TeumApple/TalkAlarmStore.swift) |
| 설정 | 앱이 공유 설정에 색·표시 옵션 등을 저장한다. 기기 시간대와 주 시작일 설정을 함께 코어에 전달한다. | 위젯이 해당 키를 실제로 읽는지 확인한다. 예컨대 D-Day 링 표시에는 [연결되지 않은 설정](06-widgets.md)이 있다. [SettingsView](../ios/App/Views/Settings/SettingsView.swift) [TimeGrid+Device](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/TimeGrid+Device.swift) |

**같은 저장소를 다르게 쓰는 세 경로**가 있다.

- 일반 편집은 기존 값을 읽어야 한다. 손상된 D-Day는 사용자가 폐기를 선택했을 때만 빈 배열로 바꾼다. [DDayManager](../ios/Packages/TeumApple/Sources/TeumApple/Screens/DDayManager.swift)
- 파일 가져오기는 휴지통을 포함한 JSON 사본을 쓴 뒤 중복 처리 결과를 적용한다. ZIP을 해석하며 먼저 저장한 첨부는 이 사본의 보호 범위 밖이다. [파일 가져오기](05-notes.md)
- GitHub 수동 전체 복원은 읽기 시작 시점의 전체 메모와 적용 직전의 목록을 대조한다. 휴지통을 포함한 목록이 달라지거나 쓰기에 실패하면 성공 상태로 전환하지 않는다. 기기에 저장된 본문과 첨부를 개별적으로 확인한다. [복구 경계](03-backup-contract.md)

## 4. 기기 밖으로 나갈 수 있는 데이터

| 동작 | 데이터와 수신 경로 |
|---|---|
| 빠른 음성 입력 | Apple Speech의 기기 내 인식이 가능한 경우에만 처리한다. 저장된 오디오를 45초씩 나누어 순서대로 읽는다. [SpeechRecognitionService](../ios/Packages/TeumApple/Sources/TeumApple/Media/SpeechRecognitionService.swift) |
| 편집기 전사 | 앱에서 주입하는 `OnDeviceTranscriptionService`도 같은 기기 내 인식기를 쓴다. [AppContainer](../ios/App/DI/AppContainer.swift) |
| 다른 기기의 음성 | Android는 지원 기기에서 저장한 음성을 약 20초씩 나눠 로컬 인식기에 제공한다. macOS는 Apple Speech, Linux는 설치된 Vosk 모델을 쓴다. [Android](../android/src/ai/twolab/teum/OfflineSpeech.kt) · [macOS](../desktop/mac/LocalTranscriber.swift) · [Linux](../desktop/linux/audio.py) |
| 클립보드와 캘린더 | 사용자가 선택한 이미지와 일정은 앱 밖으로 나간다. 캘린더 계정이나 클립보드 공유가 켜져 있으면 다른 기기에서도 볼 수 있다. [내보내는 내용](05-notes.md) |
| 링크를 담은 기록 표시 | [개인정보 보호 설정](../ios/App/Views/Settings/Sections/PrivacySection.swift)에서 미리보기를 켠 경우에만 본문의 URL을 추출한다. 캐시에 자료가 없으면 대상 웹사이트에 요청한다. 기본값은 꺼짐이다. [DiaryCardView](../ios/App/Views/Home/Diary/DiaryCardView.swift) [DiaryCardViewModel](../ios/App/Views/Home/Diary/DiaryCardViewModel.swift) [LinkPreviewService](../ios/Packages/TeumApple/Sources/TeumApple/ExternalAPIs/LinkPreviewService.swift) |
| GitHub 전송 | 본문과 첨부 본체는 암호화한다. 새 자동 전송 시 전사문과 사진 글귀는 암호화한 메모에 넣는다. [파일별 형식과 예외](03-backup-contract.md) |

[검증 방법](04-verification.md)에서 로직 검사와 실제 기기에서 확인할 동작을 구분한다.
