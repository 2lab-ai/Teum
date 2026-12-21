# Teum 1.0 릴리즈 감사

Status: in-progress

2026-12-21에 저장소 원격과 릴리즈 절차를 다시 확인했다. GitHub에 공개된 `build-12`와 스토어 정식 제출을 같은 상태로 세지 않는다.

## 관찰

| 항목 | 결과 | 근거 |
|---|---|---|
| 앱 버전 | iOS 프로젝트 8개 구성, Android, macOS가 모두 `1.0 (10)` | `ios/Teum.xcodeproj/project.pbxproj`, `android/AndroidManifest.xml`, `desktop/mac/Info.plist` |
| 패키지·문구 | 6개 지역 스토어 문구, 개인정보 사이트, 식별자 검사가 통과 | `python3 store/listings/validate.py`, `python3 store/compliance/build_site.py --check` |
| 공개 배포 | `build-12`는 GitHub Releases에 게시된 테스트 패키지 | `.github/workflows/release.yml`, GitHub release `build-12` |
| 스토어 제출 | Apple 서명 IPA, Mac App Store pkg, Play 서명 AAB의 실제 업로드는 이 저장소에서 자동화하지 않음 | `store/README.md` |

## 바꾼 것

- `tools/release-contract.py`를 추가해 세 플랫폼의 버전·빌드·패키지 ID와 릴리즈 도구·문서의 고정값을 한 번에 검사한다.
- `make check`, `Build and release`, `Store preflight`가 릴리즈 계약 검사를 먼저 실행한다.
- 이미 공개된 GitHub 릴리즈를 재실행할 때도 기존 6개 자산의 해시를 다시 비교한다. 공개 릴리즈가 있다는 사실만으로 성공 처리하지 않는다.

## 남은 게이트

- Apple 배포 프로파일·인증서와 App Store Connect 업로드 및 심사
- Google Play 업로드 키·Play App Signing과 콘솔 심사
- 사용자의 실기기 마이크·권한·실계정 동기화 확인
