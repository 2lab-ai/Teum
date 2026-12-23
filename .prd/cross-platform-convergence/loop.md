# 원본 iOS 기준 플랫폼 수렴

Status: in-progress

[계약](ssot.md) · [원인 보고서](../research/2026-12-20-platform-gap-reflection.md) · [확인한 결과](loop.done.md)

## R9 · 1.0.4 배포와 기기·계정이 필요한 검사

S09를 빼면 작업자가 혼자 닫을 수 없는 항목이다. [정식판 기준](../13-stable-release.md)을 따른다.

| ID | Scope | Status | Evidence |
|---|---|---|---|
| S09 | 1.0.4 배포 | 🟡 | 고친 코드와 버전은 준비됐다. 정식 공개는 소유자의 허락을 받은 뒤 한다. |
| P08 | 실제 마이크와 인식 권한 | 🚪 | 사람이 iPhone, Android 휴대폰, Mac에 말하고 글자가 나오는지 본다. 휴대폰은 잠금 상태의 녹음도 본다. 지금까지는 합성 음성과 에뮬레이터의 무음 입력만 썼다. 2026-12-23에 Mac에서 USB 오디오 장치를 입력으로 골라 스피커 소리를 녹음했지만 장치가 무음(-91dB)만 보냈다. 앱은 녹음하고, 입력이 약하다고 알리고, 메모로 저장했다. 전사는 확인되지 않았다. |
| P10 | 실제 GitHub · 앱 화면에서 | 🚪 | Mac 앱 창에서 토큰 발급 링크를 누르고 붙여 넣어 새 백업을 만든다. 휴대폰 앱으로 같은 백업을 연다. 저장소를 만드는 시험은 매번 계정 주인의 허락을 받는다. |
| S06 | 노치가 있는 Mac 화면 | 🚪 | 덮개를 연 MacBook에서 아일랜드의 위치와 클릭을 본다. 노치 폭 180px의 WebKit 화면과 배치 계산은 통과했다. |
| S05 | 스토어 배포 | 🚪 | Apple·Google 개발자 계정과 배포 서명이 필요하다. iOS 배포 파일은 서명이 없어 그대로 설치할 수 없다. |

검증은 make check, make swift-test, make mobile, make desktop-test, make desktop, make verify-packages 및 make verify-sources로 수행한다. 배포 결과는 GitHub의 릴리스 페이지와 해당 커밋의 Build and release 실행에서 확인한다. 배포 서명과 스토어 심사는 GitHub 패키지와 분리한다.
