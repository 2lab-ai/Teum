# 원본 iOS 기준 플랫폼 수렴 완료 원장

## R1 — closed 2026-12-20

원본 iOS 소스에서 GitHub 온보딩, 실시간 음성 전사, 파형, Live Activity, 기기 연결과 UI 검증 경계를 추출하고 리플렉션 리포트를 작성했다.

### Closed rows

| ID | 범위 | Status | 검증한 결과 |
|---|---|---|---|
| P01 | 원본 iOS 기능 추출과 기준 PRD | ✅ | `ios/App/Views/Settings/GitHub/GitHubSyncSettingsView.swift`와 `ios/Packages/TeumApple/Sources/TeumApple/Media/SpeechRecognitionService.swift`, `QuickNoteWaveformView.swift`를 직접 대조했다. Android·macOS 갭과 PRD 결함을 [리플렉션 리포트](../research/2026-12-20-platform-gap-reflection.md)에 기록하고 새 SSOT를 고정했다. |

### Round evidence

- 기존 PRD가 기능 목록은 보유하지만 플랫폼별 상태·UI·온보딩 수용 기준을 강제하지 않았다는 판정을 고정했다.
- 구현 작업은 P02–P08 열린 행으로 남겼다.
