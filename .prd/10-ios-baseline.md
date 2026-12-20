# 10 · 원본 iOS의 사용자 동작과 Teum 1.0 인수 기준

Status: shipped

2026-12-21 기준으로 구현한 동작과 확인 범위를 기록한다. 미래 목표가 아니다 (not a future target).

2026-12-20 · [제품](01-spec.md) · [구조](02-architecture.md) · [원인 보고서](research/2026-12-20-platform-gap-reflection.md)

[BUNDLE] 원본은 독립 Teum-dotprd의 code-baseline이 지정한 iOS 리비전 `77cac5b8e9618a537e093372d7b5c24467f22f68`이다. 복원한 489개 파일의 Git 객체 해시가 모두 일치했다. 원본 실행으로 확인한 범위는 별도 표시한다. [RULES] 독립 문서 5a50fc8, 다중 플랫폼 문서 24b6616과 공개 build-9를 별도로 대조했다. 출시 전 비교 대상은 53b2b94다.

[LIVE] 2026-12-21 iPhone 17 Pro 시뮬레이터의 원본은 홈에서 튜토리얼, 위젯 추가와 연속 기록을 먼저 보인다. 설정에서 두 번 스크롤한 뒤 GitHub Sync의 물음표와 토큰 입력 옆 물음표를 차례로 누르면 영문 6단계와 발급 링크가 나온다. 이 화면에는 가입 링크가 없었다. 원본의 소형 위젯은 미리보기 생성 중 종료돼 앱 화면은 위젯을 뺀 복사본으로 확인했다. 1.0은 앱과 위젯을 함께 실행해 7종의 미리보기 22건을 확인했다. 실물 기기나 실제 계정의 결과는 이 수치에 포함되지 않는다.

## 처음부터 끝까지 재현할 작업

| 작업 | 원본 파일과 실제 경로 | [TARGET] iOS · Android · Mac의 완료 조건 |
|---|---|---|
| 첫 실행과 재진입 | App/ContentView.swift 36–75, 117–138, Views/Root/ThemedRootView.swift 17–24, Shared/OnboardingTutorialView.swift 92–102 | 계정 없이 쓰고 재실행해 읽는다. 모바일 홈·D-Day·메모·설정, Mac 상단 입력과 검색에서 같은 기록을 찾는다. |
| 오늘과 기록한 날 | Home/HomeView.swift, Visualization/StreakIndicatorView.swift, Notes/Calendar/YearGridView.swift | 날짜·일주일·윤년 경계와 15분 96칸에서 현지 날짜를 쓴다. 기념일은 당일과 전후를 구별한다. 글과 녹음 일수를 구별한다. |
| 글과 첨부 | Notes/Quick/QuickNoteInputView.swift, Notes/Editor/EditorSaveHandler.swift, EditorMediaSection.swift | 한글 조합 중에 잘못 전송하지 않는다. 글 두 건, 사진만 한 건, 녹음 한 건을 다시 열어 각각 확인한다. 첨부 실패 시 초안을 유지한다. |
| 녹음 중과 종료 | QuickNoteAudioModule.swift 19–73, 111–203, 263–303, QuickNoteWaveformView.swift 104–113 | 마이크 하나에서 저장·레벨·인식으로 분기한다. 무음과 입력에 따라 막대 높이가 변한다. 지원 기기는 멈추기 전에 부분 문장을 읽을 수 있다. 일시정지 시 녹음 시간과 파형을 멈춘다. |
| 실패와 재시도 | Home/Diary/Components/TranscriptionStatusComponent.swift, Media/SpeechRecognitionService.swift | 권한 거부, 인식기 없음, 무음, 중단을 성공처럼 표시하지 않는다. 마이크가 허용되면 음성 인식 거부 시에도 녹음은 남는다. 정지 뒤 한 건을 재생하고 다시 전사한다. 다음 녹음·사용자 수정·삭제를 덮어쓰지 않는다. |
| 찾기와 휴지통 | Notes/List/NoteSearchView.swift, FilterOptionsView.swift, TrashView.swift, App/Services/DayNoteManager.swift | 검색과 날짜별 조회, 삭제·복원 후 같은 ID와 파일을 확인한다. 30일 초과 판정과 280자·30분 묶음은 [05](05-notes.md)에 따른다. |
| 백업 시작 | GitHubPATInputView.swift 51–62, 167, 233–296, Components/GitHubPATHelpView.swift 8–15, 49 | 가입과 발급 링크를 토큰보다 먼저 찾는다. 이미 계정이 있으면 바로 진행한다. 기존 저장소 Contents 읽기·쓰기와 새로 만들 때의 추가 권한을 구별한다. 다른 기기 연결도 선택할 수 있다. |
| 백업 선택과 복원 | GitHubSyncFlowController.swift 127–203, SeedVerificationView.swift 160–190, GitHubSeedDisplayView.swift 92–138 | 계정 소유의 비공개 저장소를 찾는다. 한 건이어도 신규 생성 선택지를 유지한다. 검색 오류를 빈 결과로 처리하지 않는다. 기존 문구 검증 또는 새 20단어 보관 확인 뒤 합친다. 연결 해제해도 로컬 기록을 유지한다. |
| 파일과 공유 | Settings/Export, Notes/Media, Home/Diary/DiaryCardView.swift | 모바일의 파일 내보내기·가져오기와 첨부 범위는 [05](05-notes.md)를 적용한다. 세 앱에서 그림 복사와 일정 연결을 확인한다. Mac은 일정 파일을 제공한다. |
| 설정과 시스템 진입 | Settings/SettingsView.swift 40–94, Widget/WidgetBundle.swift 14–20, Settings/TalkAlarm, App/ContentView.swift 117–152 | 모바일은 위젯 7종, 예약 알림, 게임·권한·빠른 녹음 경로를 유지한다. iOS Live Activity, Android 알림과 타일, Mac 메뉴·Island에서 종료 동작이 중복 저장되지 않는다. [06](06-widgets.md) · [07](07-talk-alarm.md) · [09](09-islands.md) |

실시간 문장과 가입 전용 링크는 2026-12-20 요구로 고정한다. 원본의 결제 조건, 짧은 음성 폐기, 부분 복원으로 전체 교체, 평문 전사문 전송을 가져오지 않는다. 네이티브 OS별 확장 범위는 표에 명시했다. UI는 실제 앱을 같은 상태로 렌더링해 동작 검증과 별도로 비교한다.
