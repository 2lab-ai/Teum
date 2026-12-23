.DEFAULT_GOAL := mobile
.PHONY: mobile apple-core ios android check test swift-test release-contract

mobile: ios android
	@shasum -a 256 build/ios/Mono.app/Mono build/ios/Mono.app/PlugIns/WidgetExtension.appex/WidgetExtension build/android/Teum-debug.apk

apple-core:
	@bash tools/apple-core.sh

ios: apple-core
	@bash tools/ios-build.sh

android:
	@bash tools/android-build.sh

check: release-contract
	@cmp desktop/mac/RecordingJournal.swift ios/Packages/TeumApple/Sources/TeumApple/Media/RecordingJournal.swift
	@cargo fmt --check
	@cargo clippy --locked --all-targets -- -D warnings
	@cargo test --locked
	@cd ios && node contract/reference/teum.mjs vectors --check && bash Scripts/check-core-rules.sh
	@bash tools/test-bridge.sh

release-contract:
	@python3 tools/release-contract.py
	@python3 tools/tests/release_contract_test.py

swift-test: apple-core
	@bash tools/test-swift.sh

test: check swift-test

.PHONY: all desktop desktop-test desktop-ui-test
all: mobile desktop

desktop:
	@bash tools/desktop-engine.sh
	@bash tools/desktop-hosts.sh

desktop-test:
	@cargo fmt --manifest-path desktop/engine/Cargo.toml --check
	@cargo clippy --locked --manifest-path desktop/engine/Cargo.toml --all-targets -- -D warnings
	@cargo test --locked --manifest-path desktop/engine/Cargo.toml
	@node --check desktop/ui/app.js
	@bash tools/test-desktop-audio.sh
	@python3 tools/tests/linux_audio_test.py
	@node tools/tests/island-ui.mjs
	@if [ "$$(uname -s)" = Darwin ]; then bash tools/tests/island-placement.sh; fi

# Requires Playwright with WebKit installed and available via NODE_PATH.
desktop-ui-test:
	@node tools/tests/island-webkit.mjs

.PHONY: verify-packages
verify-packages:
	@bash tools/verify-packages.sh

.PHONY: source-manifest verify-sources
source-manifest:
	@python3 tools/source-manifest.py
verify-sources:
	@python3 tools/source-manifest.py --check
