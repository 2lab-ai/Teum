# Teum 1.0 릴리즈 감사

Status: in-progress

2026-12-21에 저장소 원격과 릴리즈 절차를 다시 확인했다. GitHub에 공개된 `build-12`와 스토어 정식 제출을 같은 상태로 세지 않는다.

## 관찰

| 항목 | 결과 | 근거 |
|---|---|---|
| build-12의 앱 버전 | iOS 프로젝트 8개 구성, Android, macOS가 모두 `1.0 (16)`인 정식 후보 | `ios/Teum.xcodeproj/project.pbxproj`, `android/AndroidManifest.xml`, `desktop/mac/Info.plist` |
| 패키지·문구 | 6개 지역 스토어 문구, 개인정보 사이트, 식별자 검사가 통과 | `python3 store/listings/validate.py`, `python3 store/compliance/build_site.py --check` |
| 공개 배포 | `build-12`는 GitHub Releases에 게시된 테스트 패키지 | `.github/workflows/release.yml`, GitHub release `build-12` |
| 스토어 제출 | Apple 서명 IPA, Mac App Store pkg, Play 서명 AAB의 실제 업로드는 이 저장소에서 자동화하지 않음 | `store/README.md` |

## 바꾼 것

- [릴리스 버전 검사](../../tools/release-contract.py)는 Android 매니페스트의 버전·빌드 번호와 iOS 앱 및 위젯, Mac 번들, Linux 패키지 정보를 대조한다. 정식 후보는 1.0 (16), 태그는 `v1.0.0`이다.
- [GitHub CLI의 공개 옵션](https://cli.github.com/manual/gh_release_edit)을 확인했다. 개발 패키지는 `--prerelease --latest=false`로 공개해 정식 버전을 유지한다. 수동 실행은 빌드와 검증만 수행한다.
- `make check`, `Build and release`, `Store preflight`가 릴리즈 계약 검사를 먼저 실행한다.
- [개발 APK 서명](../../tools/android-build.sh)은 새 러너에서 키를 만들 수 있다. 같은 커밋을 다시 빌드해도 APK 바이트가 달라질 수 있으므로 기존 프리릴리스는 다시 내려받아 여섯 파일을 GitHub의 해시와 대조하고 그 안의 체크섬 다섯 개도 확인한다.

## 남은 게이트

- Apple 배포 프로파일·인증서와 App Store Connect 업로드 및 심사
- Google Play 업로드 키·Play App Signing과 콘솔 심사
- 사용자의 실기기 마이크·권한·실계정 동기화 확인
