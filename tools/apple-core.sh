#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
export MACOSX_DEPLOYMENT_TARGET=14.0
cargo build --release --locked --lib -p teum
bash tools/rust-build.sh aarch64-apple-ios
bash tools/rust-build.sh aarch64-apple-ios-sim
out="$PWD/ios/Packages/TeumCore/TeumNative.xcframework"
mkdir -p build
stage=$(mktemp -d "$PWD/build/apple.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
args=()
for dir in target/release target/aarch64-apple-ios/release target/aarch64-apple-ios-sim/release; do
  args+=(-library "$PWD/$dir/libteum.a" -headers "$PWD/shared/include")
done
xcodebuild -create-xcframework "${args[@]}" -output "$stage/TeumNative.xcframework"
if [ -d "$out" ]; then mv "$out" "$stage/previous"; fi
mv "$stage/TeumNative.xcframework" "$out"
