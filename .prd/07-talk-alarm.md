# 07 · Talk Alarm으로 하루를 말로 남기기

Status: in-progress

[제품](01-spec.md) · [구조](02-architecture.md) · [백업](03-backup-contract.md) · [검증](04-verification.md) · [메모](05-notes.md) · [위젯](06-widgets.md) · **알람** · [모바일](08-mobile.md) · [아일랜드](09-islands.md)

Android는 요일별 다음 알림을 예약하고 탭 시 게임과 녹음으로 이어진다. 정확한 알람 권한이 없으면 시각에 오차가 생긴다. 빠른 녹음을 저장하면 지원 기기에서 자동 전사를 시도한다. 아래에서는 iOS 화면과 동작을 설명한다. [두 앱 대조](08-mobile.md)

**Talk Alarm은 사용자가 알림을 눌렀을 때 녹음 절차를 시작한다.** 아침에는 중요한 한 가지를, 저녁에는 하루가 어땠는지를 묻는다. 미니게임을 고른 경우에는 문제를 풀어야 한다. 정지하면 [음성 메모](05-notes.md) 저장을 시도한다. 짧은 녹음도 먼저 저장한다.

## 알람을 만들고 바꾸기

설정 → 음성 녹음 → Talk Alarm → 알람 추가 순으로 연다. 새 알람은 **07:00, 매일, 아침 질문, 게임 없음**으로 시작한다. 질문과 시각은 독립적으로 바꾼다.

| 인수 시나리오 | 코드에서 확인한 결과 | 근거 |
|---|---|---|
| A1 · 시각만 20:30으로 바꾸고 저장한다. | 아침 질문이 유지된다. 저녁 질문을 쓰려면 직접 선택한다. 코어가 15시부터 저녁을 제안하는 조건은 호출자가 질문을 생략했을 때만 적용된다. | [TalkAlarmSettingsView](../ios/App/Views/Settings/TalkAlarm/TalkAlarmSettingsView.swift) · [TalkAlarm](../ios/Packages/TeumCore/Sources/TeumCore/Domain/TalkAlarm/TalkAlarm.swift) |
| A2 · 요일을 모두 해제한다. 편집을 취소한다. | 저장 버튼은 비활성화된다. 취소하면 저장 호출 없이 편집기만 닫힌다. | [TalkAlarmSettingsView](../ios/App/Views/Settings/TalkAlarm/TalkAlarmSettingsView.swift) |
| A3 · 월·수·금을 고르고 저장한 뒤 끈다. 같은 항목을 편집해 저장한다. | 매주 알림 3건 → 0건 → 3건으로 등록을 요청한다. 편집 후 저장하면 다시 켜진다. 꺼 둔 항목까지 8개가 차면 추가 버튼 자리에 한도 안내가 나온다. | [TalkAlarm](../ios/Packages/TeumCore/Sources/TeumCore/Domain/TalkAlarm/TalkAlarm.swift) · [TalkAlarmSettingsView](../ios/App/Views/Settings/TalkAlarm/TalkAlarmSettingsView.swift) |
| A4 · 알림 권한을 처음 물을 때 거절한다. | 알람 목록에는 저장한다. 권한 거절 안내를 누르면 시스템 설정으로 이동한다. 예약 중 오류가 나면 마지막 오류를 별도로 표시한다. | [TalkAlarmSettingsView](../ios/App/Views/Settings/TalkAlarm/TalkAlarmSettingsView.swift) · [TalkAlarmStore](../ios/Packages/TeumApple/Sources/TeumApple/TalkAlarmStore.swift) |

진입점은 [SettingsView](../ios/App/Views/Settings/SettingsView.swift)와 [VoiceRecordingSection](../ios/App/Views/Settings/Sections/VoiceRecordingSection.swift)이다. 앱은 알림에 질문, 기본 소리, 시간 지정 알림 수준을 넣는다. [AppContainer](../ios/App/DI/AppContainer.swift)

**저장과 예약은 따로 확인한다.** 추가·수정·삭제·켜기를 반영한 목록을 App Group의 UserDefaults에 JSON으로 기록한다. App Group을 열 수 없으면 표준 저장소를 쓴다. 재등록은 직전 작업이 끝난 후 대기 중인 `talkAlarm-` 요청만 지우고 활성 요일별로 다시 추가한다. 앱의 루트 화면이 나타날 때도 재등록한다. 저장된 배열을 읽지 못하면 빈 목록으로 시작하므로 이때는 기존 대기 요청도 사라질 수 있다.

근거는 [TalkAlarmStore](../ios/Packages/TeumApple/Sources/TeumApple/TalkAlarmStore.swift)와 [TeumApp](../ios/App/TeumApp.swift)이다.

## 알림을 누른 뒤

- **A5 · 알림을 받기만 한다.** 앱 사용 중에는 배너와 소리를 요청한다. 기본 탭 동작과 유효한 알람 UUID가 있어야 다음 단계로 넘어간다. 게임 종류를 인식하지 못하면 게임 없이 진행하고, 난이도만 잘못되면 보통을 쓴다. [AppNotificationDelegate](../ios/App/Services/Notifications/AppNotificationDelegate.swift) · [TalkAlarmStore](../ios/Packages/TeumApple/Sources/TeumApple/TalkAlarmStore.swift)
- **A6 · 게임 없는 알림을 누른다.** 메모 탭의 빠른 입력으로 이동해 녹음을 요청한다. 탭을 처음 열 때는 입력창 표시 후 0.2초 뒤에, 이미 열려 있으면 요청 값이 바뀔 때 처리한다. [ContentView](../ios/App/ContentView.swift) · [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) · [QuickNoteAudioModifier](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModifier.swift)
- **A7 · 게임이 설정된 알림을 누른다.** 전체 화면에 문제가 뜬다. 아래로 쓸어 닫거나 건너뛰는 버튼은 없다. 완료 콜백이 화면을 닫고 A6과 같은 녹음 요청을 보낸다. [ContentView](../ios/App/ContentView.swift) · [TalkAlarmChallengeView](../ios/App/Views/TalkAlarm/TalkAlarmChallengeView.swift)

| 선택한 게임 | 녹음으로 넘어가는 조건 |
|---|---|
| 곱셈 | 정답 한 번. 오답이면 입력을 비운다. 각 인수의 범위는 쉬움 2–9, 보통 10–50, 어려움 20–99다. [MultiplicationGame](../ios/Packages/BrainGames/Sources/BrainGames/Multiplication/MultiplicationGame.swift) · [TalkAlarmChallengeView](../ios/App/Views/TalkAlarm/TalkAlarmChallengeView.swift) |
| Color Queens | 게임 화면이 완료 상태를 발행해야 한다. [TalkAlarmChallengeView](../ios/App/Views/TalkAlarm/TalkAlarmChallengeView.swift) |
| 바둑 생사 | 돌을 살려야 한다. 실패하면 다시 풀 수 있다. 미완료 상태는 하나의 키에 저장해 다음 바둑 도전에서 불러오고, 성공하면 지운다. [GoTsumegoViewModel](../ios/Packages/BrainGames/Sources/BrainGames/Games/GoTsumego/GoTsumegoViewModel.swift) · [GoTsumegoView](../ios/Packages/BrainGames/Sources/BrainGames/Games/GoTsumego/GoTsumegoView.swift) · [TalkAlarmChallengeView](../ios/App/Views/TalkAlarm/TalkAlarmChallengeView.swift) |

## 정지와 저장

1. **A8 · 마이크 권한을 확인한다.** 녹음 대기 상태에서만 시작한다. 최초 요청을 허용하면 이어서 녹음한다. 최초 거절 시 시작하지 않으며 이미 거절된 상태에서 재시도하면 설정 안내가 뜬다. 시작 중 예외가 나면 대기로 돌아온다. [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift) · [QuickNoteAudioModifier](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModifier.swift)
2. **A9 · 말한 뒤 정지 버튼을 누른다.** 공유 컨테이너의 `AudioRecordings`에 AAC 모노 44.1 kHz 파일을 쓴다. 정지 후 메타데이터가 없으면 메모를 생성하지 않고 대기로 돌아간다. [AppConfig](../ios/Packages/TeumApple/Sources/TeumWidgetSupport/AppConfig.swift) · [AudioRecordingService](../ios/Packages/TeumApple/Sources/TeumApple/Media/AudioRecordingService.swift) · [QuickNoteInputView](../ios/App/Views/Notes/Quick/QuickNoteInputView.swift) · [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift)
3. **A10 · 짧게 말하거나 침묵한 뒤 정지한다.** 녹음 정보를 저장하고 녹음 ID를 연결한 일반 메모를 전사 대기 상태로 저장한다. 알람 질문과 알람 ID는 본문에 넣지 않는다. [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift) · [DayNoteMainView](../ios/App/Views/Notes/DayNoteMainView.swift) · [QuickNoteInputView](../ios/App/Views/Notes/Quick/QuickNoteInputView.swift)
4. **A11 · 저장한 음성을 기기에서 전사한다.** 음성 인식 권한과 해당 언어의 기기 내 인식 지원이 필요하다. 성공하면 녹음에 전사문과 언어를 저장한다. 인식 실패 시 메모에 실패 상태를 남긴다. [QuickNoteAudioModule](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift) · [SpeechRecognitionService](../ios/Packages/TeumApple/Sources/TeumApple/Media/SpeechRecognitionService.swift)

## 전사 중에 사용자가 메모를 바꾸면

[빠른 녹음](../ios/App/Views/Notes/Quick/Components/QuickNoteAudioModule.swift)은 완료 시 메모와 첨부를 다시 읽는다. 같은 녹음 ID와 파일이 연결돼 있을 때만 반영한다. 저장 당시와 같은 빈 본문 또는 기본 음성 메모 문구만 전사문으로 채운다. 사용자가 입력한 본문은 유지한다.

**확인 방법** · 전사 대기 중 본문을 고친 경우와 휴지통으로 옮긴 경우를 각각 재현한다. 전사가 끝나도 편집한 내용과 삭제 상태가 유지되는지 확인한다.

## 검증 범위와 남은 위험

- **알람 규칙** · 월·수·금 오후 8시 30분에 질문을 지정하거나 생략한다. 요일, 질문 문구와 알람을 끈 뒤 남은 예약 수를 [테스트](../ios/Packages/TeumCore/Tests/TeumCoreTests/Domain/TalkAlarm/TalkAlarmTests.swift)와 대조한다.
- **실기기 확인이 필요한 범위** · A4–A11의 알림 전달·권한·게임 화면·실제 녹음은 코드 추적 결과다. [AudioRecordingSaveLogicTests](../ios/Tests/AudioRecordingSaveLogicTests.swift)도 정지 뒤 메타데이터만 확인하며 알림부터 메모 저장까지 실행하지 않는다.
- **녹음 시간** · 고정 종료 시간을 두지 않는다. 저장 공간, 배터리, 오디오 세션 중단과 OS의 프로세스 종료가 실제 녹음 시간을 제한할 수 있다.
- **부분 저장** · 녹음 파일과 메모는 따로 저장하므로 둘 다 남았는지 확인한다. 전사 작업 중 앱이 종료되면 전사 대기 상태가 남는지도 확인한다.
