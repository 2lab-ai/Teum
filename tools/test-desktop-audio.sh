#!/usr/bin/env bash
set -euo pipefail
[[ "$(uname -s)" = Darwin ]] || exit 0
cd "$(dirname "$0")/.."
mkdir -p build/desktop-audio-test
flags=(-swift-version 5 -target "$(uname -m)-apple-macosx13.0" -module-cache-path "$PWD/build/desktop-audio-test/cache")
sources=(desktop/mac/{Audio,AudioInput,LiveCapture,LocalTranscriber,KoreanDictation,RecordingJournal}.swift)
xcrun swiftc "${flags[@]}" "${sources[@]}" desktop/mac/tests/AudioProbe.swift -o build/desktop-audio-test/AudioProbe
build/desktop-audio-test/AudioProbe
# Opt in with an explicit synthetic Korean WAV on macOS 26+ with ko-KR already installed.
if [[ -n "${TEUM_KOREAN_FIXTURE:-}" ]]; then
  xcrun swiftc "${flags[@]}" "${sources[@]}" desktop/mac/tests/DictationProbe.swift -o build/desktop-audio-test/DictationProbe
  build/desktop-audio-test/DictationProbe "$TEUM_KOREAN_FIXTURE"
fi
