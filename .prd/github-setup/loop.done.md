# 첫 연결 검증 이력

## R1 — closed 2026-12-21

- measured 3✅ · 격리된 두 Mac 프로필의 기록이 일치했다. 실제 github.com에 새 저장소를 만드는 검사는 별도로 남겼다.

### Closed rows

| ID | Status | 범위 | 판정 |
|---|---|---|---|
| GH1 | ✅ | 발급 경로 | 구버전 Mac에서 신규용 권한 부재를 검출했다. 네 플랫폼의 1.0.2 패키지에서 두 권한 조합을 확인했다. |
| GH2 | ✅ | GitHub 오류 | 엔진 테스트 25건에서 권한 거절, 요청 제한, 생성 직후 대기, 저장소 바꿔치기, 응답 유실과 재시도 등을 검사했다. |
| GH3 | ✅ | 로컬 서버와 키체인 | Mac의 독립된 시험 프로필 두 개에서 메모 2건을 복원한 뒤 양쪽에서 한 건씩 추가했다. 양쪽에 4건씩 남았고 연결 해제 후 시험 키체인 항목을 제거했다. |

### Round section

Mac Swift 호스트에서 WKWebView 버튼을 눌러 시험했다. 로컬 HTTP 서버가 저장소 생성에 권한 부족으로 403을 반환한 뒤 생성용 시험 토큰으로는 201을 반환했다. 첫 동기화 후 1건이 저장되고 전송 대기는 없었다. 이 시험에는 GitHub API 주소와 Keychain 서비스 이름을 변경한 별도 빌드를 썼다. 배포판에는 시험용 경로가 없다.

[엔진 통합 검사](../../desktop/engine/src/offline_sync.rs) · [WebKit 4개 폭과 36개 화면](../../tools/tests/github-setup-webkit.mjs) · [패키지 검사](../../tools/tests/github_token_packages.py)
