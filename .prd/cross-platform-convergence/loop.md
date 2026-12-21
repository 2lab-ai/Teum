# 원본 iOS 기준 플랫폼 수렴

Status: in-progress

[계약](ssot.md) · [원인 보고서](../research/2026-12-20-platform-gap-reflection.md) · [확인한 결과](loop.done.md)

## R5 · 2026-12-21 · release/stable-1.0

작업은 .worktrees/release-stable-1.0과 플랫폼별 작업 트리에서 진행한다. [정식판 기준](../13-stable-release.md)을 따른다.

| ID | Scope | Status | Evidence |
|---|---|---|---|
| P08 | 실제 마이크와 인식 권한 | 🚪 | 모바일 실기기의 한국어 부분 전사와 잠금 상태, Mac 외장 마이크의 수음은 별도 기기 검사다. Android 36 시험 기기는 한국어 모델이 없었고 iOS 시험 기기는 인식 권한 미승인 상태였다. |
| P09 | 실계정 동기화 | 🚪 | 전용 계정의 저장소 생성과 실기기 간 왕복은 진행하지 않았다. 오프라인 통합 테스트와 계정 화면 확인은 완료 원장에 있다. |
| S01 | 모바일 홈, 기록과 첫 실행 | 🟡 | 작은 폭과 어두운 화면, 한글·영어, 첫 메모·재실행과 보조 기술을 확인한다. |
| S02 | Mac 아일랜드 | 🟡 | 테두리와 위치, 노치·키보드·긴 문자열·저장과 연결을 실제 렌더로 확인한다. |
| S03 | 토큰 만료와 녹음 복구 | 🟡 | 토큰 교체와 잘못된 계정, 녹음 보존 및 부분 인식을 확인한다. |
| S04 | 정식 버전과 설치 | ✅ | 개발·정식 채널을 분리하고 버전, 인증서, 원격 해시와 설치를 확인한다. |
| S05 | 스토어 배포 | 🟡 | 기존 앱의 판매 버전, 서명, 등록·제출과 각 스토어 상태를 구분한다. |

검증은 make check, make swift-test, make mobile, make desktop-test, make desktop, make verify-packages 및 make verify-sources로 수행한다. 배포 결과는 GitHub의 릴리스 페이지와 해당 커밋의 Build and release 실행에서 확인한다. 배포 서명과 스토어 심사는 GitHub 패키지와 분리한다.
