# Mac 음성 캡처 피드백 완료 원장

## R1 — closed 2026-12-20

리서치 결과를 기반으로 권한 선행, 무음 검출, 내구성 있는 전사 상태와 접힌 Island 피드백을 구현했다.

### Closed rows

| ID | 범위 | Status | 검증한 결과 |
|---|---|---|---|
| C01 | Speech preflight and microphone failure | ✅ | `LocalTranscriber.requestAccess()`가 녹음 전에 음성 인식 권한을 요청하고, Teum이 accessory 앱이어도 권한 대화를 전경으로 올린다. 마이크 거절에는 `micDenied` 코드를 반환한다. Swift 호스트 빌드가 통과했다. |
| C02 | Durable transcription status in local note metadata | ✅ | Rust engine이 `pending`, `queued`, `processing`, `done`, `silent`, `error`와 오류 문구를 `audioMetadata`에 저장하고 state에 노출한다. 엔진 7개 테스트와 상태 전이 수동 리시트가 통과했다. |
| C03 | Collapsed/expanded Island status and note-row feedback | ✅ | 접힌 Island와 헤더가 `듣는 중`, `저장 중`, `전사 중`을 표시하고, 목록·편집기가 무음·권한·전사 실패와 다시 전사를 구별한다. `node --check`와 Island UI 5개 테스트가 통과했다. |
| C04 | Silent-input and permission regression tests | ✅ | `tools/test-desktop-audio.sh`가 무음·유음 WAV 픽스처를 분석해 각각 `silent`와 audible로 판정했다. `make desktop-test`에서 반복 실행했다. |

### Round evidence

- `make desktop-test` — Rust 7개, 무음/유음 픽스처, Island UI 5개, IslandPlacement 64개 통과.
- `make desktop` — macOS 앱 패키지, Linux 패키지, strict deep signature 통과.
- 설치본 `/Users/zhugehyuk/Applications/Teum.app` — 빌드 UI SHA256 세 파일 일치, 프로세스 실행, 기존 7개 메모 보존.
- 네이티브 데모 캡처는 Python 부모에서 AppKit `RegisterApplication` 단계에 SIGABRT가 발생해 실패했다. 이는 새 상태 동작을 렌더 픽셀로 확인한 리시트가 아니며 C05는 열린 채 남긴다.

## R2 — closed 2026-12-20

수동 LaunchServices 실행으로 렌더 픽셀 리시트를 보완했다.

### Closed rows

| ID | 범위 | Status | 검증한 결과 |
|---|---|---|---|
| C05 | Build, install and rendered UI verification | ✅ | strict signature와 `make desktop-test`를 다시 통과했다. `/Users/zhugehyuk/2lab.ai/zbrain/workflow/receipts/2026-12-19-teum/mac-final/capture-feedback/expanded/home.png`에서 펼친 홈 화면을, `.../compact-recording/listening.png`에서 접힌 `듣는 중 00:00` 상태를 실제 WebKit snapshot 픽셀로 확인했다. |

### Round evidence

- 수동 LaunchServices 앱 번들에서 expanded home과 compact listening을 각각 768×512 PNG로 캡처했다.
- 두 캡처는 기존 Island의 검은 실루엣, 투명 바깥 모서리와 새 녹음 상태 텍스트를 함께 보인다.
