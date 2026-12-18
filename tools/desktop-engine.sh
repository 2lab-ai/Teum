#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
base="$PWD"
mkdir -p build/engines/{macos,linux-x86_64}
export ZIG_GLOBAL_CACHE_DIR="$base/build/zig-cache" ZIG_LOCAL_CACHE_DIR="$base/build/zig-local"
export CARGO_TARGET_X86_64_UNKNOWN_LINUX_GNU_LINKER="$base/tools/linux-cc.sh"
export CC_x86_64_unknown_linux_gnu="$base/tools/linux-cc.sh"
export AR_x86_64_unknown_linux_gnu="$base/tools/linux-ar.sh"
cd desktop/engine
cargo build --release --locked
cp target/release/teum-engine "$base/build/engines/macos/"
if command -v rustup >/dev/null && [[ "$(uname)" == Darwin ]]; then
    RUSTC="$(rustup which --toolchain stable rustc)" rustup run stable cargo build --release --locked --target x86_64-unknown-linux-gnu
else
    cargo build --release --locked --target x86_64-unknown-linux-gnu
fi
cp target/x86_64-unknown-linux-gnu/release/teum-engine "$base/build/engines/linux-x86_64/"
