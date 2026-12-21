# Teum 스토어 제출

Teum은 무료다. 세 앱 모두 기기에서 바로 기록할 수 있고 GitHub 백업과 동기화도 무료다. 심사를 신청하거나 출시하는 단계는 자동화하지 않는다. GitHub Release의 테스트 패키지는 스토어 업로드에 쓸 수 없다.

| 플랫폼 | 등록 대상 | 제출 파일 | 제출 전 확인 |
| --- | --- | --- | --- |
| Google Play | 신규 `ai.twolab.teum` | `build/play/Teum-release.aab` | 업로드 인증서 지문, 버전 코드, Play App Signing |
| iOS | 기존 `study.labforadvanced.Mono` 업데이트 | `build/store/ios/export/*.ipa` | 기존 앱의 팀과 빌드 이력, 위젯, App Group |
| Mac App Store | `ai.twolab.teum.desktop` | `build/mac-store/package/Teum.pkg` | 독립 App ID, 프로파일, 앱과 설치 패키지 배포 서명 |

## 등록 화면에 입력할 자료

- [한국어·영어 소개와 심사 노트](listings/README.md) 및 [스토어 공통 설정](listings/catalog.json)
- [개인정보 처리방침](https://github.com/2lab-ai/Teum/blob/main/store/site/PRIVACY.md) 및 [고객지원](https://github.com/2lab-ai/Teum/blob/main/store/site/SUPPORT.md)
- [Apple 개인정보, 연령 등급 및 암호화 확인](compliance/APPLE.md) 및 [Google 데이터 보안과 권한 신고](compliance/GOOGLE_PLAY.md)
- [Google 마이크 서비스 시연](https://raw.githubusercontent.com/2lab-ai/Teum/store-media/android/microphone.mp4) 및 [iPhone·iPad 원본 캡처](https://github.com/2lab-ai/Teum/tree/store-media)

릴리즈 후보를 만들기 전에 저장소 루트에서 `python3 tools/release-contract.py`를 실행한다. 이 검사는 iOS·Android·macOS의 마케팅 버전과 빌드 번호가 `1.0 (10)`으로 일치하는지, 릴리즈 도구와 문서의 버전 값이 같은지 확인한다. GitHub `build-*` 자산은 공개 테스트 패키지이며 스토어 업로드 파일을 대신하지 않는다.

공개 지원 이메일은 z@2lab.ai다. 비공개 심사 연락처는 운영 계정에서 확인한다. GitHub 연동 심사에는 개인 기록이 없는 전용 비공개 저장소를 사용한다. 심사용 자격 증명은 심사자 전용 입력란에만 넣는다. Mac은 직접 연결과 휴대폰에서 발급한 연결 파일 가져오기를 각각 확인한다. iOS에서 판매하던 상품이 있다면 기존 구독의 갱신 상태와 전환 공지를 별도로 검토한다.

## Android

JDK 21과 SDK 36, Kotlin 2.2, NDK 설정은 [빌드 안내](../README.md#빌드)를 따른다. GitHub 1.0의 버전 코드는 10이다. 업데이트 시 Play에 이미 올린 모든 빌드보다 큰 `TEUM_VERSION_CODE`와 원하는 `TEUM_VERSION_NAME`을 지정한다.

```sh
bash tools/android-play.sh --unsigned
# TEUM_UPLOAD_KEYSTORE, TEUM_UPLOAD_ALIAS, TEUM_UPLOAD_STORE_PASSWORD를 안전한 저장소에서 주입한다.
bash tools/android-play.sh --sign-existing
```

키 비밀번호가 따로 있으면 `TEUM_UPLOAD_KEY_PASSWORD`도 설정한다. 새로 빌드하고 바로 서명하려면 `bash tools/android-play.sh --sign`을 사용한다. `build/play/Teum-play-checks.json`에서 signed, 지문, SHA-256을 대조한다. `Teum-native-symbols.zip`은 같은 버전의 네이티브 디버그 기호다. 영구 키와 비밀번호는 별도로 백업한다. 서명 파일이나 비밀번호를 소스에 넣지 않는다.

## iOS

[App Store Connect](https://appstoreconnect.apple.com/apps)에서 기존 앱의 팀과 마지막 판매 버전을 확인한다. 앱과 `study.labforadvanced.Mono.Widget` 모두 `group.study.labforadvanced.Mono`를 유지한다. 실제 업로드에 사용할 버전과 빌드 번호를 정한 후 아래 명령을 실행한다.

```sh
make apple-core
python3 tools/ios-store.py check
python3 tools/ios-store.py archive --version "$IOS_VERSION" --build "$IOS_BUILD"
python3 tools/ios-store.py export --team "$APPLE_TEAM_ID" --version "$IOS_VERSION" --build "$IOS_BUILD"
```

첫 번째 아카이브는 서명 없는 검사용이다. 마지막 명령은 배포 프로파일과 IPA 내부 서명까지 검사한다. Xcode에서 프로파일을 생성·갱신해야 할 때만 마지막 명령에 `--allow-provisioning-updates`를 붙인다. 자동 인증이 필요하면 `ASC_KEY_PATH`, `ASC_KEY_ID`, `ASC_ISSUER_ID`를 함께 지정한다. 기존 설치 위에 업데이트해 로컬 노트, 사진, 기기 연결, 위젯을 확인한다.

## macOS

Apple Silicon에서 프로파일과 같은 팀의 Apple Distribution 인증서 및 Mac Installer Distribution 인증서가 필요하다. 프로파일은 Mac App Store 배포용이어야 한다.

```sh
bash tools/mac-store.sh stage
TEUM_MAC_PROFILE="$MAC_PROFILE_PATH" TEUM_VERSION=1.0 TEUM_BUILD=10 bash tools/mac-store.sh package
```

`stage`는 네이티브 엔진과 통신한 뒤 앱을 임시 서명하고 설치 패키지를 풀어 권한을 확인한다. `package`는 배포 인증서를 사용한다. 인증서가 여럿이면 `TEUM_MAC_SIGN_IDENTITY`와 `TEUM_MAC_INSTALLER_IDENTITY`로 선택한다. 기존 직접 설치본에서 샌드박스 버전으로 전환하는 경우 백업과 복원을 검증한다.

## 등록 이미지와 검증

```sh
python3 store/listings/validate.py
python3 store/compliance/build_site.py --check
bash tools/store-art/render.sh
TEUM_SHOTS=iphone bash tools/demo/ios.sh
TEUM_SHOTS=ipad bash tools/demo/ios.sh
bash tools/store-art/render.sh iphone
bash tools/store-art/render.sh ipad
python3 tools/store-pack.py
```

아트워크는 실제 한국어 앱 화면에 한국어·영어 제목을 각각 배치한다. Android와 Mac의 녹화 원본은 `tools/store-art/render.sh`에 고정되어 있다. iOS 캡처는 새 시뮬레이터에서 실행한다. 마이크 영상은 [녹화 작업](../.github/workflows/play-capture.yml)에서 받아 `build/store-shots/android/microphone.mp4`에 둔다. 제출 묶음은 로컬에만 생성하며 Android 서명 검증을 요구한다. Apple은 서명한 패키지를 별도로 올린다.

[스토어 빌드 검사](../.github/workflows/store-preflight.yml)는 배포 키 없이 실행한다. 성공해도 서명이나 스토어 심사 결과를 보장하지 않는다. 별도로 [실제 기기 확인 절차](../.prd/04-verification.md)를 진행한다.
