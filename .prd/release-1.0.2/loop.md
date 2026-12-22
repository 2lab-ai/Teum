# 1.0.2 배포

Status: in-progress

2026-12-22 · [기준](ssot.md) · [닫은 항목](loop.done.md) · 브랜치 `fix/mac-github-backup`, `docs/teum-film`

## R2

| ID | Status | 범위 | 할 일 |
|---|---|---|---|
| R05 | 🟡 | 데모 | 네 기기의 하루를 새로 촬영한 53초 영상과 README를 공개한다. |
| R06 | 🟡 | 병합과 배포 | 두 PR 병합, v1.0.2, Homebrew. 내려받은 파일의 해시와 설치된 앱의 버전을 대조한다. 1.0.2 위에 다시 설치했을 때 Android 기록이 남는지 확인한다. |

## 명령

- `cargo test --locked --manifest-path desktop/engine/Cargo.toml` · `make check` · `make swift-test` · `make desktop-test` · `make -j3 all` · `make verify-packages`
- `NODE_PATH=<playwright> node tools/tests/island-webkit.mjs desktop/ui <폴더>` · `node tools/tests/github-setup-webkit.mjs <폴더>`
- iOS 입력 시험은 `xcodebuild test -scheme Teum -only-testing:UITests`. 2초 기준은 다른 작업이 없는 기기에서 잰다.
- 안정판 Android 서명은 `tools/android-release.sh Teum-android-debug.zip <폴더>`
