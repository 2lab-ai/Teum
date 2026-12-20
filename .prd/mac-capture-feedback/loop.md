# Mac 음성 캡처 피드백

Status: in-progress

리서치 근거는 [../research/2026-12-20-mac-capture-ux.md](../research/2026-12-20-mac-capture-ux.md), 계약은 [ssot.md](ssot.md)다.

## Current round

리서치에서 정한 지속 캡처 세션과 명시적 전사 상태를 macOS UI·Swift·Rust 엔진에 적용한다.

| ID | Scope | Status | Evidence |
|---|---|---|---|
| C05 | Build, install and rendered UI verification | 🟡 | `make desktop-test` and strict signature passed. Native demo capture aborts during AppKit registration under its Python parent, so new status pixels are not signed green. |
