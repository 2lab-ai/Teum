# Teum 1.0 · 틈

**오늘 하루를 점 하나와 목소리로 남깁니다.** 연간 화면에서 올해의 365개 또는 366개 점, 남은 날, 기록한 날과 다음 D-Day를 확인하세요. 글을 쓴 날과 녹음을 이어 간 날을 따로 셉니다. 계정 없이 기기에 먼저 저장하며, 원하면 본인의 비공개 GitHub 저장소로 다른 기기와 동기화합니다.

[Teum 1.0.x 안정 릴리즈](https://github.com/2lab-ai/Teum/releases/tag/v1.0.0) · [최신 테스트 빌드](https://github.com/2lab-ai/Teum/releases) · [설치 안내](#테스트-앱-다운로드) · [제품 사양](.prd/01-spec.md) · [기기 연결과 동기화](.prd/03-backup-contract.md) · [검증 방법](.prd/04-verification.md) · [모바일](.prd/08-mobile.md) · [아일랜드](.prd/09-islands.md)


## 통합 제품 데모

[실제 네 플랫폼을 한 편으로 보기](https://github.com/2lab-ai/Teum/releases/download/v1.0.1/Teum-1.0.1-all-platforms-demo.mp4) · [iPhone·Android 실기기 연출 컷](https://github.com/2lab-ai/Teum/releases/download/v1.0.1/Teum-1.0.1-mobile-real-life-device-cut.mp4) · [크레딧](https://github.com/2lab-ai/Teum/releases/download/v1.0.1/Teum-1.0.1-all-platforms-demo.CREDITS.md) · [독립 검수 8.5/10 SHIP](https://github.com/2lab-ai/Teum/releases/download/v1.0.1/Teum-1.0.1-all-platforms-demo.REVIEW.md)

오늘의 한 줄을 iOS에서 저장하고, Android에서 이미지로 다시 붙여 넣고, macOS에서 검색하고, Linux에서 다음 D-Day를 등록하는 44초 흐름입니다. 네 기기는 독립된 시험 프로필에서 촬영했습니다. 기기 간 동기화가 일어났다고 표현하지 않습니다.

### 한국어 실제 캡처

<img src="https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/ko/hero-devices.png" width="900" alt="iOS 실제 저장 화면과 연간 기록 화면">

| iOS | Android | macOS | Linux |
|---|---|---|---|
| <img src="https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/ko/ios.gif" width="220" alt="iOS 실제 입력과 저장"> | <img src="https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/ko/android.gif" width="220" alt="Android 실제 복사와 붙여넣기"> | <img src="https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/ko/macos.gif" width="300" alt="macOS 실제 검색"> | <img src="https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/ko/linux.gif" width="300" alt="Linux 실제 D-Day"> |

### 실생활에 적용하는 예제

- **퇴근길** 한 줄과 사진을 함께 남기고, 집에 도착해 다시 확인합니다.
- **가족 일정** 아이 하원일이나 병원 예약을 D-Day로 등록합니다.
- **운동과 건강** 운동 직후 음성 기록을 남기고 파형과 전사 결과를 확인합니다.
- **업무 메모** 회의 뒤 한 줄을 이미지로 복사해 팀 채널에 공유합니다.

퇴근길과 운동 기록은 아래 실제 캡처에 포함되어 있습니다. 가족 일정과 업무 메모는 제품에 적용할 수 있는 예시이며, 이 데모에서 직접 촬영한 장면으로 제시하지 않습니다.

아래 장면은 iPhone과 Android 실제 화면을 기기 프레임 안에 배치한 연출입니다. 프레임 안의 화면은 제품 UI 캡처 그대로이며, 프레임과 배경만 편집에서 추가했습니다.

영문 모바일 캡처는 [iOS](https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/en/ios.gif)와 [Android](https://raw.githubusercontent.com/2lab-ai/Teum/f9f938ed3111a9d92fe10cc290c7fb43c3ba0af5/readme/v1.0.1/en/android.gif)에서 확인할 수 있습니다. 데스크톱 캡처는 이 릴리즈에서 한국어 UI만 제공합니다.

## Teum 1.0.x 안정 릴리즈

정식 소스 릴리즈는 `v1.0.0`이며 앱 표시 버전은 `1.0.1 (17)`입니다. GitHub의 안정 릴리즈에는 이 커밋에서 검증한 네 플랫폼 패키지와 `SHA256SUMS.txt`가 포함됩니다. `build-N` 릴리즈는 테스트 채널이며 안정 릴리즈를 대체하지 않습니다.

iOS 패키지는 서명 전 빌드이고 Android APK는 테스트 서명, macOS는 공증 전 Apple Silicon 빌드입니다. App Store와 Google Play 판매판은 각 스토어의 배포 인증서와 심사를 거쳐 별도로 게시됩니다.

## 앱 실행 영상

아래 미리보기를 누르면 각 앱을 실제로 실행해 녹화한 MP4가 열립니다. 원하는 장면만 보려면 표에서 기능을 선택하세요.

<table>
  <tr><th width="50%">iOS · iPhone 시뮬레이터</th><th width="50%">Android · 에뮬레이터</th></tr>
  <tr>
    <td align="center"><a href="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios.mp4"><img src="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios.png" width="360" alt="iPhone에서 D-Day를 확인하고 메모를 쓴 뒤 달력과 홈으로 돌아가는 과정"><br>iOS MP4</a></td>
    <td align="center"><a href="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android.mp4"><img src="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android.png" width="236" alt="Android에서 빠른 메모를 저장하고 이미지로 복사한 뒤 달력과 연간 기록을 여는 과정"><br>Android MP4</a></td>
  </tr>
  <tr><th>macOS · Apple Silicon</th><th>Linux · x86-64</th></tr>
  <tr>
    <td align="center"><a href="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos.mp4"><img src="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos.png" width="415" alt="macOS 아일랜드 패널에서 메모를 저장하고 검색한 뒤 D-Day를 추가하는 과정"><br>macOS MP4</a></td>
    <td align="center"><a href="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux.mp4"><img src="https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux.png" width="415" alt="Linux 아일랜드 패널에서 메모를 저장하고 검색한 뒤 D-Day를 추가하는 과정"><br>Linux MP4</a></td>
  </tr>
</table>

| 기능별 짧은 영상 | iOS | Android | macOS | Linux |
| --- | --- | --- | --- | --- |
| 메모 작성·저장 | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios-notes.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android-notes.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos-notes.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux-notes.mp4) |
| 이미지 붙여넣기·저장 | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios-photo.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android-photo.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos-photo.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux-photo.mp4) |
| 달력·연간 기록 또는 D-Day | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios-days.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android-days.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos-days.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux-days.mp4) |
| GitHub 연결 화면 | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/ios-github.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/android-github.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/macos-github.mp4) | [재생](https://raw.githubusercontent.com/2lab-ai/Teum/demo-media/linux-github.mp4) |

녹화에는 임시 데이터만 사용합니다. 모바일에서는 본문 없이 사진만 저장하는 경우까지, 데스크톱에서는 붙여넣은 이미지를 다시 여는 과정까지 확인합니다. GitHub 장면은 연결 화면까지만 보여줍니다. 실제 토큰이나 복구 문구는 입력하지 않습니다. 기기 녹음과 음성 인식은 아래 실기기 절차로 확인하세요.

[녹화 실행 기록](https://github.com/2lab-ai/Teum/actions/workflows/demos.yml) · [플랫폼별 원본과 소스 커밋](https://github.com/2lab-ai/Teum/tree/demo-media) · [실기기에서 녹음·전사·동기화 확인하기](.prd/04-verification.md#실제-기기에서-확인할-시나리오)

## 사진을 붙여 넣거나 메모를 이미지로 복사하기

사진을 복사한 뒤 빠른 메모 또는 편집기에서 **붙여넣기**를 선택합니다. iPhone의 외장 키보드에서는 ⌘V도 쓸 수 있습니다. 미리보기에서 사진을 확인하고 본문 없이도 저장할 수 있습니다. 반대로 글을 공유하려면 메모의 **이미지 복사**를 선택한 뒤 Threads나 X의 글쓰기 화면에 붙여 넣습니다.

## GitHub 백업을 처음 연결하기

설정에서 **GitHub**를 열면 [계정 만들기](https://github.com/signup)와 [개인 액세스 토큰 발급](https://github.com/settings/personal-access-tokens/new?name=Teum%20Backup&contents=write)으로 이동할 수 있습니다. 계정이 있으면 가입 단계를 건너뜁니다. 기존 백업에는 본인 소유의 비공개 저장소를 선택하고 Contents 읽기·쓰기를 허용합니다. 새 저장소를 만드는 경우에만 Administration 쓰기와 새 저장소에 접근할 권한이 추가로 필요합니다. GitHub에서 만료일을 정하고 Generate token을 누른 뒤 토큰을 복사해 Teum의 보안 입력란에 붙여 넣습니다.

**내 백업 찾기**를 누르면 인증한 계정의 백업을 찾습니다. 검색 중에는 새 저장소를 만들지 않습니다. 처음 연결할 때는 새 비공개 백업을 선택하고 복구 문구 20단어를 별도로 보관한 뒤 생성합니다. 연결한 휴대폰에서 파일과 코드로 다른 기기를 추가할 수도 있습니다.

## 예전 iPhone 백업 열기

**설정 → GitHub**에서 기존 비공개 저장소에 접근할 수 있는 토큰을 붙여 넣고 백업을 찾습니다. 목록에서 본인 계정의 `mono-backup-*` 저장소를 고르고 원래 복구 문구 20단어를 입력한 뒤 **문구 확인 후 메모 합치기**를 누릅니다. 예전 기기가 연결돼 있다면 기기 연결 파일과 별도 코드를 이용할 수도 있습니다.

목록이 비어 있으면 토큰에 해당 저장소의 Contents 읽기·쓰기 권한이 있는지 확인하세요. 토큰을 교체할 때는 기존 계정과 저장소를 다시 검증합니다. 새 백업을 만들면 다른 저장소가 생성됩니다. 앱 소스 저장소에는 개인 메모를 올리지 마세요.

## 한 번 눌러 녹음하기

| 기기 | 시작 방법 | 기기 내 전사 조건 |
|---|---|---|
| iPhone | 단축어에서 Teum 녹음 시작 동작을 선택해 홈 화면이나 동작 버튼에 연결합니다. 다이내믹 아일랜드 지원 기기에서는 진행 상태를 보고 저장할 수 있습니다. | 해당 언어를 지원하는 Apple 기기 내 음성 인식 |
| Android | 설정에서 **홈 화면에 바로 녹음 추가**를 누르거나 빠른 설정에 Teum 녹음 타일을 추가합니다. 녹음 중에는 알림에서 저장할 수 있습니다. | Android 13 이상 및 사용 가능한 기기 내 인식기와 언어 모델 |
| macOS · Linux | 화면 상단 패널의 마이크를 누르고, 다시 눌러 저장합니다. | macOS는 한국어 기기 내 인식, Linux는 [Vosk 설치 및 모델 설정](desktop/linux/README.md) |

처음에는 마이크와 필요한 음성 인식 권한을 허용합니다. 일반 녹음에는 앱이 정한 종료 시간이 없습니다. 저장 공간, 운영체제와 오디오 장치 상태에 따라 중단될 수 있습니다. iOS·Android·Mac은 녹음 중에 실제 입력 파형을 표시합니다. 지원하는 언어 모델과 권한이 있으면 말하는 동안 임시 문장을 보여 주고, 녹음을 멈춘 뒤 원본을 저장하고 최종 전사합니다. 인식이 중단되면 오디오를 재생하거나 전사를 다시 시도할 수 있습니다. 긴 녹음은 변환에 시간이 걸리고 GitHub 백업의 파일 크기 제한을 넘을 수 있습니다.

MacBook 덮개를 닫으면 내장 마이크가 차단됩니다. 덮개를 열거나 상단 마이크 옆 선택 메뉴에서 다른 입력을 고르세요. 다음 녹음부터 Teum에만 적용되고 시스템 기본 장치는 그대로 유지됩니다. [Apple 지원 안내](https://support.apple.com/guide/security/hardware-microphone-disconnect-secbbd20b00b/web)

## 메모 공유와 일정 연결

- 메모의 이미지 복사를 누르고 Threads 또는 X의 작성 화면에서 붙여넣습니다. 대상 앱이 지원하는 형식과 여러 장 붙여넣기 여부에 따라 결과가 달라질 수 있습니다. 게시 여부는 사용자가 결정합니다.
- iOS와 Android에서 메모의 캘린더 추가를 누르고 시스템 일정 편집기에서 캘린더와 시간을 선택해 저장합니다. 노트 본문을 넘기지 않고 메모로 연결되는 링크를 넣습니다. 링크를 열 기기에도 그 노트가 있어야 합니다. 일부 일정 앱에서는 링크가 일반 텍스트로 보일 수 있습니다.
- macOS와 Linux에서는 일정 파일을 저장해 캘린더 앱에서 가져옵니다. 노트 링크는 Teum이 설치된 모바일 기기에서 열 수 있습니다. 이후 일정 변경을 메모에 반영하는 양방향 캘린더 동기화는 지원하지 않습니다.

## 다른 기기에서 이어 쓰기

1. iOS, Android 또는 데스크톱의 설정에서 GitHub 백업을 연다. 첫 기기에서 GitHub 토큰으로 내 비공개 백업을 선택하거나 만든다. 기존 백업을 열 때는 20단어 복구 문구가 필요하다. GitHub 동기화를 포함한 모든 기능은 무료다.
2. 연결된 모바일에서 다른 기기 연결을 선택하고 `.teum-link` 파일을 만든다. 새 기기의 Teum에서 이 파일을 열고 별도로 표시한 코드를 10분 안에 입력한다. 기기당 한 번만 승인한다.
3. 각 기기의 메모를 합친 뒤 변경을 자동 전송한다. 동시 수정은 별도 사본을 남긴다. 전송을 바로 확인하려면 지금 동기화를 사용한다. 전체 교체는 기기 데이터를 바꾸므로 새 기기를 연결할 때 사용할 필요가 없다.

앱이 활성 상태이거나 데스크톱 패널을 열어 둔 동안 약 10초마다 원격 변경을 확인합니다. 변경이 없으면 GitHub가 제공한 ETag를 다시 사용합니다. 로컬 수정 후 약 1.3초 뒤 전송을 시도합니다. 통신 상태, GitHub 요청 제한, 운영체제의 백그라운드 실행 정책에 따라 반영이 늦어질 수 있습니다.

**연결 파일과 코드를 따로 다룬다.** 둘을 함께 가지면 토큰과 복구 문구를 얻을 수 있다. 본인 기기에만 전달하고 사용 뒤 폐기한다. 앱의 시간 제한이나 연결 해제로 유출된 토큰을 폐기할 수 없다. 비공개 저장소에서도 파일 경로와 일부 메타데이터가 보인다. 알람·D-Day·기기 설정은 로컬에 둔다.

## GitHub 배포판 다운로드

[최신 빌드 다운로드](https://github.com/2lab-ai/Teum/releases/latest) · [전체 릴리스](https://github.com/2lab-ai/Teum/releases) · [빌드 상태](https://github.com/2lab-ai/Teum/actions/workflows/release.yml)

공개 저장소의 `main`에 푸시할 때마다 해당 커밋에 `build-번호` 태그를 붙이고 네 플랫폼을 빌드합니다. 네 빌드가 모두 통과하고 업로드한 파일의 SHA-256 값까지 일치하면 릴리스를 공개합니다. [검증 방법](.prd/04-verification.md#github-빌드와-화면-녹화)에 따라 내려받은 파일도 확인할 수 있습니다.

| 기기 | 다운로드 | 설치 전 확인 |
|---|---|---|
| Android | [Teum-debug.apk](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-debug.apk) | 개발 서명은 빌드마다 달라질 수 있습니다. 기존 앱과 서명이 다르면 기록을 보존하기 위해 별도 시험 기기를 사용하세요. 라이선스는 같은 릴리스의 Android ZIP에 포함됩니다. |
| iPhone · iPad | [Teum-ios-unsigned.zip](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-ios-unsigned.zip) | 서명 전 앱과 위젯입니다. 실기기에 설치하려면 소스를 받아 Xcode에서 서명 팀과 App Group을 지정하세요. |
| macOS | [Teum-macos-arm64.zip](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-macos-arm64.zip) | Apple Silicon용입니다. 로컬 서명만 적용했으며 공증되지 않았습니다. |
| Linux | [Teum-linux-x86_64.tar.gz](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-linux-x86_64.tar.gz) | x86-64용입니다. 압축을 푼 폴더에서 [실행 환경](desktop/linux/README.md)을 확인하세요. |

## 스토어 제출 준비

[앱 등록 자료와 서명 절차](store/README.md) · [개인정보 처리방침](store/site/PRIVACY.md) · [지원](store/site/SUPPORT.md)

## 빌드

Apple Silicon Mac의 저장소 루트에서 실행한다. 소스에 서명 키나 개인 계정 정보를 포함하지 않는다.

```sh
cargo fetch --locked
cargo fetch --locked --manifest-path desktop/engine/Cargo.toml
make -j3 all
make verify-packages
```

| 명령 | 생성 경로 | 실행 조건 |
|---|---|---|
| `make mobile` | 아래 두 모바일 결과물 | iOS와 Android를 함께 생성 |
| `make ios` | `build/ios/Mono.app` | iPhoneOS arm64, WidgetExtension 포함. 설치 전 Xcode에서 앱과 확장에 서명 및 App Group 설정 필요 |
| `make android` | `build/android/Teum-debug.apk` | Android API 26 이상, arm64-v8a와 x86_64. 개발용 서명 |
| `make desktop` | `build/desktop/Teum.app` | macOS 13 이상, Apple Silicon. 로컬 임시 서명, 배포 공증 없음 |
| `make desktop` | `build/desktop/Teum-linux-x86_64/Teum` | 같은 폴더의 엔진과 UI를 유지한다. [Linux 실행 환경](desktop/linux/README.md) |

- Apple 도구는 Xcode 27.2, Swift 6.4.2에서 확인했다. Xcode로 직접 열 때는 먼저 `make apple-core`로 Rust XCFramework를 생성한다. SwiftPM 매니페스트 실행이 제한되는 환경에서는 `TEUM_IOS_BUILD=direct make ios`로 기기 SDK를 사용한다.
- Rust는 Cargo와 Clippy, rustfmt, `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `aarch64-linux-android`, `x86_64-linux-android`, `x86_64-unknown-linux-gnu` 타깃이 필요하다. Rust 소스와 vendor 디렉터리를 포함한 Homebrew 도구 체인은 `tools/rust-build.sh`에서 모바일 표준 라이브러리를 빌드할 수 있다. Linux 교차 빌드는 rustup stable과 Zig를 사용한다.
- Android는 JDK 21, Kotlin 컴파일러, Kotlin 표준 라이브러리 2.2, SDK 36, Build Tools 36.0.0, NDK 27.1.12297006을 사용한다. 필요하면 `JAVA_HOME`, `KOTLIN_HOME`, `KOTLIN_STDLIB`, `ANDROID_HOME`, `ANDROID_NDK_HOME`을 지정한다. 개발용 키가 없으면 `build/android` 아래에 생성한다.
- 테스트는 Node.js와 Python 3을 사용한다. `make check`, `make swift-test`, `make desktop-test`로 각각 공통 코드·언어 간 교환, Swift 패키지, 데스크톱 엔진을 검사한다. `shasum -a 256 -c .prd/mobile/sources.sha256`으로 소스 파일을 대조할 수 있다.

## 실행 범위

`shared/`의 Rust 코어가 날짜·글자 수·목록 규칙·백업 암호화·기기 연결·동기화 판정을 맡는다. `ios/`와 `android/`는 각 운영체제의 권한과 화면·미디어 기능을 쓴다. `desktop/ui/`는 두 운영체제가 함께 사용하는 화면이고 `desktop/engine/`은 로컬 데이터와 동기화를 관리한다. 데스크톱은 사진 참조를 보존하고 지원하는 첫 녹음을 재생한다.

실제 기기 간 전송과 마이크, 오프라인 전사, 외부 앱 붙여넣기와 캘린더 연결은 [기기 검증 절차](.prd/04-verification.md)에 따라 확인합니다.

## 기여와 라이선스

Teum 소스는 [MIT 라이선스](LICENSE)로 제공합니다. 포함된 코드와 데이터는 [제3자 고지](THIRD_PARTY_NOTICES.md)와 [데스크톱 패널 고지](desktop/NOTICE)를 확인하세요.

[기여 방법](CONTRIBUTING.md) · [보안 문제 신고](SECURITY.md)
