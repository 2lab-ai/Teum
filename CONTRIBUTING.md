# Contributing to Teum

Open an issue with a minimal reproduction or describe the user-visible change in a pull request. Include the platform, OS version, steps, expected behavior and observed behavior. Use synthetic notes, generated audio and a disposable private repository for sync tests. Keep account identifiers, tokens, link files, recovery words, recordings and real backups out of issues, logs and fixtures.

1. Follow the [build instructions](README.md#빌드). Run `make check` for the shared Rust core and the mobile bridge.
2. Run `make swift-test` for Apple code and `make desktop-test` for the desktop engine and shared UI.
3. For device changes, follow the [verification guide](.prd/04-verification.md). Report the targets you ran and anything untested. Run `make source-manifest` when tracked sources change and include the updated hashes.
4. Keep shared behavior in the Rust core where possible. Document file format changes, test round trips and keep existing backups readable. Include attribution and license terms for new dependencies.

For security issues, follow [SECURITY.md](SECURITY.md). Contributions are made under the [MIT license](LICENSE).
