# Teum 원본 iOS 기준 플랫폼 갭 리플렉션

Status: in-progress

작성일: 2026-12-20

## 한 줄 결론

현재 문제의 주된 원인은 구현이 원본 iOS의 핵심 흐름을 약 60% 수준으로 축소한 데 있다. 동시에 기존 PRD도 플랫폼별 수용 기준을 분리하지 않고 “같은 작업을 제공한다”고 선언해 이 축소 구현을 막지 못했다. 따라서 PRD 품질과 구현 품질 모두에 결함이 있으며, 비중은 구현 갭이 더 크다.

## 판정 근거

| 영역 | 원본 iOS에서 실제 확인한 것 | Android 현재 구현 | macOS 현재 구현 | 판정 |
|---|---|---|---|---|
| GitHub 시작 흐름 | `GitHubSyncSettingsView.swift`에 GitHub 토큰 생성 링크, 백업 검색, 계정·저장소 선택, 복구 문구, 새 백업 생성, 다른 기기 연결이 있다. | `GitHubDialog.login()`이 토큰 입력과 선택적 저장소 문자열을 바로 요구한다. 토큰 생성 링크와 계정 생성 안내가 없다. | 패널은 `.teum-link` 파일과 코드를 받는 연결만 제공한다. GitHub 계정·토큰 발급 시작 흐름이 없다. | 구현 갭 + PRD 갭 |
| 음성 전사 | `SpeechRecognitionService.startRealtimeTranscription()`이 partial result를 받고, `QuickNoteWaveformView`가 `AudioRecordingService.audioLevel`을 그린다. | `OfflineSpeech.transcribe()`는 녹음 후 PCM 파일을 다시 읽는다. `onPartialResults()`와 `onRmsChanged()`는 비어 있다. | `LocalTranscriber`는 녹음 정지 후 파일을 읽는다. Island에 실시간 파형이 없다. | 구현 갭 |
| 녹음 상태 | iOS는 준비·녹음·종료 상태, Live Activity, 정지 Intent, 파형과 부분 전사 상태를 갖는다. | 포그라운드 서비스와 알림은 있으나 앱 내부 실시간 파형·부분 전사 계약이 없다. | 이전 구현은 저장 후 전사만 했고, 이번 라운드에서 상태·무음·권한 피드백만 보강했다. | 구현 갭 |
| UI 계약 | SwiftUI 화면과 iOS 디자인 토큰이 원본 기준이다. | Android는 별도 programmatic View 조합이며 iOS와 시각 토큰·상태 배치가 기계적으로 대조되지 않는다. | WebKit 기반 Island로 별도 화면 체계다. | PRD 갭 |
| 검증 | iOS에는 기능별 테스트와 캡처 데모가 있다. | 플랫폼 프로브와 패키지 검사는 있으나 GitHub 온보딩·실시간 전사 픽셀 수용이 없다. | Island·패키지 검사는 있으나 원본 iOS와의 기능 parity sheet가 없다. | PRD 갭 |

## 왜 60%처럼 보였는가

1. 번호 PRD는 기능 목록과 이상적인 수용 기준을 적었지만, 각 플랫폼의 필수 상태와 화면을 별도 행으로 고정하지 않았다.
2. “iOS와 Android에서 같은 작업을 제공한다”는 문장이 계정 연결, 녹음, 전사, UI 상태의 동등성을 대신했다.
3. iOS의 실시간 전사와 파형은 08·09에서 “녹음·전사”로 축약되어, 파일 전사만 구현해도 문서상으로는 어긋남이 작게 보였다.
4. Android GitHub 화면은 토큰을 요구하는 구현이 있었지만, 원본 iOS의 발급 링크·백업 검색·복구 문구·새 백업 생성 흐름을 행 단위로 비교하는 리시트가 없었다.
5. UI는 기능 테스트와 단독 스크린샷으로 검증됐고, 원본 iOS↔Android↔macOS 대조 시트가 필수가 아니었다.

## 무엇이 더 잘못됐는가

### PRD의 결함

- 플랫폼별 필수 흐름을 하나의 문장으로 합쳤다.
- UI 수용 기준에 실제 픽셀·상태·권한·오류·빈 화면 조건을 넣지 않았다.
- 원본 iOS를 참고 구현으로만 두고, 이식 대상 계약으로 고정하지 않았다.
- GitHub 계정 생성·토큰 발급·백업 검색·복구 문구·기기 연결의 순서를 명령형 시나리오로 적지 않았다.
- 실시간 전사, 부분 전사, 오디오 레벨, 파형의 수용 기준을 적지 않았다.

### 구현의 결함

- Android GitHub는 바로 토큰을 요구해 사용자가 시작점을 잃는다.
- Android 전사는 저장 후 단일 결과를 만드는 구조라 원본 iOS의 실시간 피드백을 제공하지 않는다.
- Android 오디오 레벨 콜백과 partial result 콜백이 구현되어 있지 않다.
- macOS는 실시간 전사와 파형이 없고, GitHub 초기 연결은 다른 기기 링크에만 치우쳐 있다.
- 플랫폼별 UI가 원본 iOS의 핵심 상태를 공유하지 않는다.

## 현재 신뢰도 경계

- [BUNDLE] 위 판정은 현재 체크아웃의 소스와 기존 테스트를 직접 읽어 확인했다.
- [BUNDLE] iOS GitHub 링크와 realtime speech/waveform 코드가 존재한다.
- [BUNDLE] Android direct-token dialog와 post-save OfflineSpeech 구조가 존재한다.
- [BUNDLE] macOS WebKit UI와 post-stop LocalTranscriber 구조가 존재한다.
- [LIVE 미실행] 2026-12-20 현재 연결된 Android 실기기나 에뮬레이터가 이 세션에서 발견되지 않아 사용자가 본 설치 화면 자체는 재현하지 못했다.
- [미검증] 실제 GitHub 계정 생성과 토큰 발급, 실제 Android 마이크 입력, 실제 iOS Live Activity 손 조작은 이 리포트에서 실행하지 않았다.

## 결정

다음 작업은 기존 PRD를 부분 수정하는 방식으로 끝내지 않는다. 원본 iOS를 기준 앱으로 명시하고, GitHub 온보딩·음성 상태 머신·파형·부분 전사·플랫폼별 UI를 각각 플랫폼 행으로 분해한 새 `.prd/cross-platform-convergence/` 워크스트림에서 구현한다. 기존 기능의 삭제나 데이터 포맷 교체는 하지 않고, 각 플랫폼의 빠진 흐름을 원본 계약에 맞춰 보완한다.
