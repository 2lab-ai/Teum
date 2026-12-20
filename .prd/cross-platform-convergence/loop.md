# 원본 iOS 기준 플랫폼 수렴

Status: in-progress

리플렉션은 [../research/2026-12-20-platform-gap-reflection.md](../research/2026-12-20-platform-gap-reflection.md), 원문 계약은 [ssot.md](ssot.md)다.

## R1 — baseline and design

원본 iOS의 GitHub·음성 흐름을 기준으로 플랫폼별 차이를 고정하고, UI 상태를 별도 수용 대상으로 만든다.

| ID | Scope | Status | Evidence |
|---|---|---|---|
| P02 | Android GitHub 온보딩 | 🟡 | 직접 토큰 입력 화면이 원본 흐름과 다름 |
| P03 | Android 실시간 전사·파형 | 🟡 | `OfflineSpeech`의 partial/RMS 콜백 미구현 |
| P04 | macOS GitHub 온보딩 | 🟡 | `.teum-link` 수신만 있고 계정 시작 흐름 없음 |
| P05 | macOS 실시간 전사·파형 | 🟡 | post-stop 파일 전사만 있음 |
| P06 | iOS 회귀와 UI 정리 | 🟡 | 원본 기능을 기준으로 현재 화면 재검수 필요 |
| P07 | Android·macOS UI 별도 검수 | 🟡 | 플랫폼별 캡처·대조 시트 필요 |
| P08 | 전체 빌드·실기기·패키지·원격 리시트 | 🟡 | 구현 후 측정 |

## Build facts

- `make android` passed after adding GitHub onboarding links and the live recording dialog.
- `make ios` passed with an unsigned `Mono.app`. CoreSimulator was unavailable in this environment.
- `make swift-test` passed with 251 tests in 32 suites.
- `make desktop-test` and `make verify-packages` passed after adding macOS live capture polling and GitHub links.
- No Android device or emulator was attached to this session, so installed-screen acceptance remains open.
