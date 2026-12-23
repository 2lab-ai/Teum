# 1.0.2 배포

Status: done

2026-12-23 · [기준](ssot.md) · [완료 원장](loop.done.md)

[v1.0.2](https://github.com/2lab-ai/Teum/releases/tag/v1.0.2)를 공개했다. 스토어 제출, 실기기 마이크와 잠금 화면은 [별도 게이트](../cross-platform-convergence/loop.md)에 남아 있다.

## 다음 배포의 명령

- `cargo test --locked --manifest-path desktop/engine/Cargo.toml` · `make check` · `make swift-test` · `make desktop-test` · `make -j3 all` · `make verify-packages`
- `NODE_PATH=<playwright> node tools/tests/island-webkit.mjs desktop/ui <폴더>` · `node tools/tests/github-setup-webkit.mjs <폴더>`
- iOS 앱과 입력 시험은 `xcodebuild test -project ios/Teum.xcodeproj -scheme Teum`. 2초 기준은 다른 작업이 없는 기기에서 잰다.
- 안정판 Android 서명은 `tools/android-release.sh Teum-android-debug.zip <폴더>`
