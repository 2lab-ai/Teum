# Teum 1.0.0 안정 릴리즈 리시트

Status: shipped

2026-12-21에 GitHub 안정 릴리즈를 게시했다. 미래 목표가 아니다 (not a future target).

## 관측 결과

- `main`과 `v1.0.0`은 `408582f0e79a593bbcf7b764ee0760941d45e660`을 가리킨다.
- [GitHub Actions run 50719874503](https://github.com/2lab-ai/Teum/actions/runs/50719874503)의 metadata, tag, Linux, Android, iOS, macOS와 publish가 모두 성공했다.
- [Teum 1.0.0](https://github.com/2lab-ai/Teum/releases/tag/v1.0.0)은 draft·prerelease가 아니며 최신 릴리즈다.
- Android debug ZIP/APK, iOS unsigned ZIP, macOS Apple Silicon ZIP, Linux x86-64 TAR와 `SHA256SUMS.txt`를 게시했다. 다운로드 후 다섯 파일의 `shasum -a 256 -c`가 통과했다.
- 현재 Mac의 `~/Applications/Teum.app`을 릴리즈 macOS 자산으로 교체했다. `1.0 (16)`, `ai.twolab.teum.desktop`, `codesign --verify --deep --strict`, 설치 경로에서 실행 중인 프로세스를 확인했다. 이전 앱은 `~/Library/Application Support/Teum App Backups/v1.0.0-before-install-20261221-125404/`에 보관했다.

## 범위 경계

- App Store, Google Play와 Mac App Store 제출·심사·판매는 이 릴리즈에 포함하지 않는다. 이 Mac에는 Apple 배포 인증서가 없고 Play/App Store 업로드 자격 증명을 사용하지 않았다.
- 실제 사용자 마이크, 실제 GitHub 계정과 실기기 간 동기화는 사용하지 않았다. 합성 입력, 시뮬레이터, 에뮬레이터와 WebKit 캡처 범위는 [04](../04-verification.md)와 기존 리시트에 남겼다.
- 로컬 `make swift-test`에서는 CoreAudio fixture 2건이 `Error Domain=com.apple.coreaudio.avfaudio Code=1718449215`로 실패했다. 원격 CI 소스와 플랫폼 빌드는 성공했으며 로컬 환경 오류를 기능 통과로 숨기지 않는다.

## 1.0.1 패치 · 2026-12-21

- `v1.0.1`은 `62e80fbc347d1065b689bb70653b6d54142caa6c`을 가리키고 최신 안정 릴리즈다.
- 데스크톱 신규 백업 화면에 새 저장소 생성 상태, 목적, 명시적 버튼 문구와 실패 재시도를 추가했다.
- Android 위젯의 Day·Year·Week·Week Progress·Quick Note·D-Day 계층과 주간 진행 막대를 iOS 기준에 맞춰 보정했다. Android 위젯은 RemoteViews 비트맵 방식이라 실제 런처 픽셀 대조는 아직 미검증이다.
- WebKit GitHub setup 회귀 28개 캡처와 Android bridge/PlatformProbe 통과.
- GitHub Actions metadata, Linux, Android, iOS, macOS와 publish 성공.
