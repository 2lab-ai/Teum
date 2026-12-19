# Mac 아일랜드 검증 기록

## R1 — closed 2026-12-19

기존 화면의 이중 배경과 중앙에 고정된 창 배치를 수정했다. 검증에 합성 메모와 별도의 macOS 테스트 창을 사용했다.

### Closed rows

| ID | 범위 | Status | 검증한 결과 |
|---|---|---|---|
| G01 | 위치와 크기 | ✅ | Swift 배치 검사 64개. 노치 유무, 투명한 전체 너비 창, 수동 위치, 1024·1280·1512·3440 폭과 공간 회복을 포함한다. |
| G02 | 실루엣과 입력 | ✅ | Node 5개와 WebKit 화면 80장 통과. 노치 양옆 클릭, 편집창 투명 모서리, 한글 초안과 저장 오류를 대조했다. |
| G03 | 공동 사용 | ✅ | 3440×1440 화면에서 중앙 점유 시 펼친 Teum의 왼쪽 위가 (2071, 30), 오른쪽도 점유 시 (707, 30), 해제 시 (1389, 0)으로 이동했다. |
| G04 | 빌드와 설치 | ✅ | 네 플랫폼 패키지 검사, Mac 앱 서명·실행 경로와 설치본 11개 파일 일치, 기존 데이터 보존을 확인했다. |

### Round section

- 자체 데모의 임시 프로필과 별도 클립보드로 Mac 앱에서 메모 작성·검색·이미지 왕복·달력·기념일·연결 설정 표시를 확인했다.
- 수동 전체 복원이나 실계정 동기화는 실행하지 않았다. 다른 앱의 투명 창 안에서 실제로 그리는 영역은 추정치다. 다른 앱끼리의 위치를 강제로 바꾸지 않는다.

## R2 — closed 2026-12-20

- Replaced the hourglass launcher with a complete ring and seven lower-left clock hands derived from the public 2lab-ai GitHub avatar. Apple PNGs, Android/Linux JPEG and Mac SVG were generated deterministically.
- Added a 1.1-second masked foil sweep after a one-second delay and every 15 seconds to the Mac menu mark and Island mark. Reduced motion and hidden app state stop it.
- WebKit, native 1x/2x foil samples, package verification and profile-preserving Mac installation passed.
