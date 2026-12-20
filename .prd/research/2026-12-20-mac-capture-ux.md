# Mac 캡처와 Island UX 리서치

Status: in-progress

2026-12-20에 공개 페이지와 임베드 데모만 확인했다. 앱 설치·로그인·폼 제출은 하지 않았다. 외부 제품의 동작은 직접 조작한 네이티브 세션이 아니라 `Seen` 또는 `Documented` 범위로만 기록한다.

## Recommendation

Teum은 Island를 일회성 팝업이 아니라 하나의 지속적인 캡처 세션으로 보여 준다. 상태를 `유휴 → 편집/녹음 → 전사 중 → 저장됨/재시도`로 분리하고, 접힌 상태에서도 현재 작업과 남은 조작을 읽을 수 있게 한다. 이 방향은 Boring Notch의 공간적 연속성, Wispr Flow의 처리 피드백, Drafts의 즉시 캡처, Apple HIG의 자동 해제 원칙을 Teum의 로컬 저장 제약에 맞춘 것이다.

## Findings

| Finding | Source | Evidence | Teum decision |
|---|---|---|---|
| 접힌 Island에서도 활동 상태를 유지한다 | [Boring Notch](https://github.com/TheBoredTeam/boring.notch) | Seen. 노치가 확장된 컨트롤에서 다시 작은 재생 표시로 줄어드는 GIF를 직접 확인했다. | 녹음·전사 중에는 접힌 Island에 상태와 시간을 남긴다. |
| 듣기와 처리를 구분한다 | [Wispr Flow](https://www.wisprflow.ai/) | Seen. 음성 시각화 뒤 `Cleaning up…`, `Filler identified`, `Correction identified` 상태와 정리된 텍스트를 확인했다. | `듣는 중`, `전사 중`, `완료`, `재시도`를 별도 상태로 표시한다. |
| 입력 대상과 상태를 즉시 이해시킨다 | [MacWhisper](https://goodsnooze.gumroad.com/l/macwhisper) | Seen/Documented. 마이크 표시, 비활성화 상태, 편집 가능한 전사문과 재생 컨트롤, 글로벌 캡처 UI 설명을 확인했다. | 마이크 권한·입력 실패·재생·재전사를 한 화면에 둔다. |
| 자동 해제돼도 작업을 보존한다 | [Drafts](https://getdrafts.com/) 및 [Apple Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers) | Seen/Documented. Drafts의 떠 있는 Capture Window와 키보드 준비 상태를 확인했다. HIG는 자동 해제 뒤 작업 보존과 매끄러운 크기 변경을 권고한다. | Island를 닫아도 녹음·전사 대기·실패 상태와 초안을 보존한다. |
| 모든 참고 앱이 동시 다중 캡처를 보장하는 것은 아니다 | 위 4개 | Unknown. 공개 자료에서 여러 창의 동시 녹음 규칙은 확인하지 못했다. | Teum은 단일 활성 캡처 세션을 유지하고, 다른 Island와 공간만 조정한다. |

## Sources not usable as evidence

- [NotchNook](https://notchnook.com/)는 공개 페이지가 `Coming Soon`뿐이었다.
- [Dynamic Island](https://github.com/casualjim/dynamic-island)는 지정 URL이 404였다.

## Implementation boundary

- 외부 제품의 브랜드·소스·문구를 복제하지 않는다. UX 원리만 적용한다.
- 서버 전사는 추가하지 않는다. Apple Speech 온디바이스 전사를 유지한다.
- 전사 실패와 무음은 오디오를 버리지 않고, 상태와 재시도 동작을 남긴다.
