#!/usr/bin/env bash
# Capture the real iOS app on a newly created simulator. Requires Apple Silicon,
# Xcode with an installed iOS runtime, Rust's iOS simulator target and ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ $(uname -m) = arm64 ]] || { echo "An Apple Silicon host is required." >&2; exit 1; }
if [[ -z "${TEUM_SHOTS:-}" ]]; then command -v ffmpeg >/dev/null; fi
mkdir -p build/demos build/ios-demo/cache
stage=$(mktemp -d "$PWD/build/ios-demo/run.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
export CLANG_MODULE_CACHE_PATH="$PWD/build/ios-demo/cache"
native="$PWD/ios/Packages/TeumCore/TeumNative.xcframework/ios-arm64-simulator"
if [[ ! -f "$native/libteum.a" ]]; then
    bash tools/rust-build.sh aarch64-apple-ios-sim
    native="$stage/native"
    mkdir "$native"
    cp -R shared/include "$native/Headers"
    cp target/aarch64-apple-ios-sim/release/libteum.a "$native/"
fi
log=build/ios-demo/compile.log
python3 tools/ios-direct.py --simulator-demo "$stage" "$native" >"$log" 2>&1 || {
    grep -m 10 -E 'error:|error |Error:' "$log" | cut -c1-300 || tail -20 "$log"
    exit 1
}
app="$stage/Mono.app"
codesign --force --sign - --timestamp=none "$app"
python3 tools/demo/ios.py "$app" "$stage"
if [[ -n "${TEUM_SHOTS:-}" ]]; then exit 0; fi
ffmpeg -hide_banner -loglevel error -y -framerate 8 -start_number 0 -i "$stage/frames/frame-%04d.png" -an \
    -vf 'fps=30,scale=720:-2:flags=lanczos,setsar=1' -c:v libx264 -pix_fmt yuv420p \
    -crf 18 -movflags +faststart "$stage/ios.mp4"
ffmpeg -hide_banner -loglevel error -xerror -i "$stage/ios.mp4" -f null -
test -s "$stage/ios.mp4"
mv "$stage/ios.mp4" build/demos/ios.mp4
