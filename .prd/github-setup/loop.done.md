# GitHub 백업을 처음 만드는 사람 — 완료 원장

## R1 — closed 2026-12-21

- measured GH1✅ GH2✅ GH3✅ · result: Mac desktop links and UI distinguish creation from restore, engine no longer re-POSTs after a confirmed create, and isolated two-profile native/keychain QA converged 2→3→4 notes.
- Evidence: `tools/tests/github-setup-webkit.mjs` 36 captures across four widths, `cargo test --locked --manifest-path desktop/engine/Cargo.toml` 25/25, `/private/tmp/teum-backup-qa/native-integration/reports/native-integration.md`, `desktop-test-final.log`.
- Real GitHub account write was not performed. Public test repository creation and account-to-account sync remain unverified.

### Closed rows

| ID | Source | Universe Item | Observable Acceptance | AS-IS Evidence | Status | Gap | Dispatch | Verification Evidence | Last Measured |
|---|---|---|---|---|---|---|---|---|---|
| GH1 | user report | desktop issuance and input | creation and existing-backup routes show correct permissions | Mac/Linux URLs, responsive WebKit UI | ✅ | none in offline/packaged checks | root | `github-setup-webkit.mjs`, token package scan | 2026-12-21 |
| GH2 | user report | GitHub response handling | permission, quota, pending initialization and already-created states are distinct and safe | 25 engine tests and atomic receipt | ✅ | real GitHub response still external | root | `cargo test`, clippy, native package QA | 2026-12-21 |
| GH3 | user report | two-profile round trip | two isolated profiles converge without duplicate creation | synthetic loopback plus disposable Keychain | ✅ | no real account used | root | `native-integration.md` | 2026-12-21 |

### Round section

2026-12-21 · Implemented and verified. No tokens or recovery phrases are stored in the receipt. The visible native WebKit host attempt did not paint in the service context, so visible native host success is not claimed. The fake-native WebKit UI path and isolated native engine path both passed.
