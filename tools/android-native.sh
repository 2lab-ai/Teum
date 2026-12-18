#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
for abi in arm64-v8a x86_64; do
    case "$abi" in
        arm64-v8a) triple=aarch64-linux-android;;
        x86_64) triple=x86_64-linux-android;;
    esac
    bash tools/rust-build.sh "$triple"
    dir="build/android/lib/$abi"
    mkdir -p "$dir"
    "$LLVM/${triple}26-clang" -std=c11 -fPIC -Oz -shared -Ishared/include android/bridge.c \
        "target/$triple/release/libteum.a" -o "$dir/libteum.so" \
        -Wl,-soname,libteum.so,-z,max-page-size=16384,-z,defs,--gc-sections,--exclude-libs,ALL \
        -llog -landroid -ldl -lm
    "$LLVM/llvm-strip" --strip-unneeded "$dir/libteum.so"
done
