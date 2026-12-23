# Teum · 틈

**떠오를 때 바로 남기는 한 줄 메모 앱.** 글, 사진, 목소리를 남길 때마다 올해의 점 하나가 채워집니다. iPhone, Android, Mac, Linux에서 계정 없이 바로 쓰고, 원하면 내 비공개 GitHub 저장소로 기기끼리 이어 씁니다. 모든 기능이 무료입니다.

<a href="https://github.com/2lab-ai/Teum/releases/download/v1.0.2/Teum-1.0.2-demo.mp4"><img src="https://raw.githubusercontent.com/2lab-ai/Teum/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/ko/hero.jpg" width="900" alt="iPhone과 Android에서 오늘 하원 시간과 견적서 마감을 한 줄씩 적어 둔 화면"></a>

[▶ 53초 영상으로 하루 보기](https://github.com/2lab-ai/Teum/releases/download/v1.0.2/Teum-1.0.2-demo.mp4) · [설치](#설치) · [기기끼리 이어 쓰기](#github-백업을-처음-연결하기)

## 하루에 이렇게 씁니다

<table>
<tr>
<td width="50%" valign="top"><b>아침 · iPhone</b><br><br><img src="https://raw.githubusercontent.com/2lab-ai/Teum/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/ko/iphone.gif" width="100%" alt="iPhone에서 오늘 하원은 내가, 5시 40분까지라고 적어 저장하는 과정"><br><br><b>떠오르면 한 줄.</b> 오늘 하원은 내가. 5시 40분까지</td>
<td width="50%" valign="top"><b>점심 · Android</b><br><br><img src="https://raw.githubusercontent.com/2lab-ai/Teum/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/ko/android.gif" width="100%" alt="Android에서 견적서 금요일까지 보내기라고 적고 이미지로 만드는 과정"><br><br><b>적은 메모는 이미지로.</b> 견적서 금요일까지 보내기</td>
</tr>
<tr>
<td width="50%" valign="top"><b>저녁 · Mac</b><br><br><img src="https://raw.githubusercontent.com/2lab-ai/Teum/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/ko/mac.gif" width="100%" alt="Mac 화면 위쪽 패널에서 말하는 동안 글자가 나타나는 과정"><br><br><b>말하면 바로 글로.</b> 내일 아침은 토스트. 우유하고 계란도 사와야지</td>
<td width="50%" valign="top"><b>자기 전 · Linux</b><br><br><img src="https://raw.githubusercontent.com/2lab-ai/Teum/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/ko/linux.gif" width="100%" alt="Linux에서 치과 예약을 D-Day로 추가하는 과정"><br><br><b>잊으면 안 되는 날은 D-Day로.</b> 치과 예약 D-3</td>
</tr>
</table>

앱 화면은 모두 1.0.2를 실제로 실행해 녹화했습니다. 메모와 사진, 목소리는 시연용이고 기기마다 따로 기록했습니다. 휴대폰과 노트북, 방은 영상을 위해 만든 3D 모델과 생성 이미지입니다. [만든 방법과 출처](https://github.com/2lab-ai/Teum/blob/757dd07b92678f63050658e3e13bd05fb6db1f83/readme/v1.0.2/MANIFEST.md)

## 설치

Mac(Apple Silicon)과 Linux(x86-64)는 Homebrew로 설치합니다.

```sh
brew install 2lab-ai/tap/teum
teum
```

| 기기 | 다운로드 | 설치 전 확인 |
|---|---|---|
| Android | [Teum-android.apk](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-android.apk) | 1.0.2부터 안정판은 모두 같은 키로 서명하므로 앱을 지우지 않고 업데이트합니다. 1.0.1 이하에서 올 때 한 번은 다시 설치해야 합니다. 먼저 설정에서 메모를 파일로 내보내거나 GitHub 백업이 끝났는지 확인하세요. 라이선스는 같은 릴리스의 `Teum-android.zip`에 있습니다. |
| iPhone · iPad | [Teum-ios-unsigned.zip](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-ios-unsigned.zip) | 서명 전 앱과 위젯입니다. 실기기에 설치하려면 소스를 받아 Xcode에서 서명 팀과 App Group을 지정하세요. |
| macOS | [Teum-macos-arm64.zip](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-macos-arm64.zip) | Apple Silicon용입니다. 로컬 서명만 적용했으며 공증되지 않았습니다. |
| Linux | [Teum-linux-x86_64.tar.gz](https://github.com/2lab-ai/Teum/releases/latest/download/Teum-linux-x86_64.tar.gz) | x86-64용입니다. 압축을 푼 폴더에서 [실행 환경](desktop/linux/README.md)을 확인하세요. |

받은 파일은 같은 릴리스의 `SHA256SUMS.txt`로 확인할 수 있습니다. App Store와 Google Play에는 아직 없습니다. `build-번호` 릴리스는 `main`이 바뀔 때마다 자동으로 만드는 시험용입니다. [최신 안정판](https://github.com/2lab-ai/Teum/releases/latest) · [전체 릴리스](https://github.com/2lab-ai/Teum/releases) · [검증 방법](.prd/04-verification.md#github-빌드와-화면-녹화)

## GitHub 백업을 처음 연결하기

[GitHub 계정 만들기](https://github.com/signup)는 계정이 없을 때만 필요합니다. 설정에서 **GitHub 백업**을 열고 다음 순서로 진행하세요.

1. **토큰 발급하기**를 누릅니다. [GitHub의 발급 화면](https://github.com/settings/tokens/new?scopes=repo&description=Teum%20Backup)이 필요한 권한을 선택한 채로 열립니다.
2. 만료일을 고르고 맨 아래 **Generate token**을 누른 뒤 만들어진 토큰을 복사합니다.
3. Teum의 토큰 입력란에 붙여 넣습니다. 토큰과 복구 문구는 오류 보고나 채팅에 붙여 넣지 마세요.

이 토큰은 내 모든 비공개 저장소에 접근할 수 있습니다. 이미 있는 백업을 열기만 한다면 [저장소 하나만 허용하는 토큰](https://github.com/settings/personal-access-tokens/new?contents=write&name=Teum%20Sync)을 쓸 수도 있습니다. 백업 저장소 하나를 고르고 **Contents** 읽기·쓰기를 허용하세요. 이 토큰으로는 새 백업을 만들 수 없습니다.

토큰이 만료되면 새로 발급한 뒤 **토큰 교체**에서 바꿉니다. 복구 문구를 다시 넣지 않아도 동기화가 이어집니다. 다른 계정이나 다른 저장소의 토큰은 거절하고 저장된 토큰을 유지합니다.

**내 백업 찾기**를 누르면 인증한 계정의 백업을 찾습니다. 검색 중에는 새 저장소를 만들지 않습니다. 처음 연결할 때는 새 비공개 백업을 선택하고 복구 문구 20단어를 별도로 보관한 뒤 생성합니다. 연결한 휴대폰에서 파일과 코드로 다른 기기를 추가할 수도 있습니다.

## 다른 기기에서 이어 쓰기

1. 연결된 iPhone이나 Android의 설정에서 **다른 기기 연결**을 눌러 `.teum-link` 파일을 만듭니다.
2. 새 기기의 Teum에서 이 파일을 열고, 첫 기기에 표시된 코드를 10분 안에 입력합니다. 기기마다 한 번만 하면 됩니다.
3. 두 기기의 메모가 합쳐지고, 그 뒤의 변경은 자동으로 오갑니다. 같은 메모를 동시에 고치면 사본을 따로 남깁니다.

GitHub 토큰과 복구 문구 20단어로 직접 연결해도 됩니다. **백업으로 전체 교체**는 기기의 메모를 바꾸는 기능이니 새 기기를 연결할 때는 쓰지 않습니다.

앱을 열어 둔 동안 약 10초마다 변경을 확인하고, 메모를 고치면 약 1.3초 뒤에 보냅니다. 통신 상태, GitHub 요청 제한, 운영체제의 백그라운드 정책에 따라 늦어질 수 있습니다.

**연결 파일과 코드는 따로 전하세요.** 둘을 함께 가지면 토큰과 복구 문구를 알아낼 수 있습니다. 본인 기기에만 쓰고 바로 지우세요. 새어 나간 토큰은 [GitHub에서 폐기](https://github.com/settings/tokens)해야 합니다. 비공개 저장소에서도 파일 이름과 날짜는 보입니다. 알람, D-Day, 기기 설정은 백업하지 않습니다.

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

## 사진을 붙여 넣거나 메모를 이미지로 복사하기

사진을 복사한 뒤 빠른 메모 또는 편집기에서 **붙여넣기**를 선택합니다. iPhone의 외장 키보드에서는 ⌘V도 쓸 수 있습니다. 미리보기에서 사진을 확인하고 본문 없이도 저장할 수 있습니다. 반대로 글을 공유하려면 메모의 **이미지 복사**를 선택한 뒤 Threads나 X의 글쓰기 화면에 붙여 넣습니다.

## 메모 공유와 일정 연결

- 메모의 이미지 복사를 누르고 Threads 또는 X의 작성 화면에서 붙여넣습니다. 대상 앱이 지원하는 형식과 여러 장 붙여넣기 여부에 따라 결과가 달라질 수 있습니다. 게시 여부는 사용자가 결정합니다.
- iOS와 Android에서 메모의 캘린더 추가를 누르고 시스템 일정 편집기에서 캘린더와 시간을 선택해 저장합니다. 노트 본문을 넘기지 않고 메모로 연결되는 링크를 넣습니다. 링크를 열 기기에도 그 노트가 있어야 합니다. 일부 일정 앱에서는 링크가 일반 텍스트로 보일 수 있습니다.
- macOS와 Linux에서는 일정 파일을 저장해 캘린더 앱에서 가져옵니다. 노트 링크는 Teum이 설치된 모바일 기기에서 열 수 있습니다. 이후 일정 변경을 메모에 반영하는 양방향 캘린더 동기화는 지원하지 않습니다.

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

## 구조

`shared/`의 Rust 코어가 날짜·글자 수·목록 규칙·백업 암호화·기기 연결·동기화 판정을 맡는다. `ios/`와 `android/`는 각 운영체제의 권한과 화면·미디어 기능을 쓴다. `desktop/ui/`는 두 운영체제가 함께 사용하는 화면이고 `desktop/engine/`은 로컬 데이터와 동기화를 관리한다. 데스크톱은 사진 참조를 보존하고 지원하는 첫 녹음을 재생한다.

실제 기기 간 전송과 마이크, 오프라인 전사, 외부 앱 붙여넣기와 캘린더 연결은 [기기 검증 절차](.prd/04-verification.md)에 따라 확인합니다.

## 스토어 제출 준비

[앱 등록 자료와 서명 절차](store/README.md) · [개인정보 처리방침](store/site/PRIVACY.md) · [지원](store/site/SUPPORT.md)

## 기여와 라이선스

[제품 사양](.prd/01-spec.md) · [백업 계약](.prd/03-backup-contract.md) · [모바일](.prd/08-mobile.md) · [아일랜드](.prd/09-islands.md) · [기능별 원본 녹화](https://github.com/2lab-ai/Teum/tree/demo-media)

Teum 소스는 [MIT 라이선스](LICENSE)로 제공합니다. 포함된 코드와 데이터는 [제3자 고지](THIRD_PARTY_NOTICES.md)와 [데스크톱 패널 고지](desktop/NOTICE)를 확인하세요.

[기여 방법](CONTRIBUTING.md) · [보안 문제 신고](SECURITY.md)
