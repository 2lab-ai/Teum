# 원본 iOS 기준 플랫폼 수렴

Status: in-progress

[계약](ssot.md) · [원인 보고서](../research/2026-12-20-platform-gap-reflection.md) · [확인한 결과](loop.done.md)

## R3 · 2026-12-21 · release/teum-1.0

작업 위치는 .worktrees/release-1.0이다. 확인한 결과를 실물 기기·실계정 확인으로 확대하지 않는다.

| ID | Scope | Status | Evidence |
|---|---|---|---|
| P08 | 실제 마이크와 인식 권한 | 🚪 | 모바일 실기기의 한국어 부분 전사와 잠금 상태, Mac 외장 마이크의 수음은 별도 기기 검사다. Android 36 시험 기기는 한국어 모델이 없었고 iOS 시험 기기는 인식 권한 미승인 상태였다. |
| P09 | 실계정 동기화 | 🚪 | 전용 계정의 저장소 생성과 실기기 간 왕복은 진행하지 않았다. 오프라인 통합 테스트와 계정 화면 확인은 완료 원장에 있다. |
| R03 | GitHub Releases 1.0 | 🟡 | 1.0 (10) 로컬 패키지 검사 통과. 게시 확인 기준은 해당 태그, 원격 파일 6개와 해시의 일치다. |

검증은 make check, make swift-test, make mobile, make desktop-test, make desktop, make verify-packages 및 make verify-sources로 수행한다. 배포 결과는 GitHub의 릴리스 페이지와 해당 커밋의 Build and release 실행에서 확인한다. 배포 서명과 스토어 심사는 GitHub 패키지와 분리한다.
