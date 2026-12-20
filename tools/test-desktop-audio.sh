#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/desktop-audio-test
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" \
  -module-cache-path "$PWD/build/desktop/cache" \
  desktop/mac/Audio.swift desktop/mac/LocalTranscriber.swift desktop/mac/tests/AudioProbe.swift \
  -o build/desktop-audio-test/AudioProbe
build/desktop-audio-test/AudioProbe
