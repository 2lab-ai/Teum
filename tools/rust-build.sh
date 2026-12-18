#!/usr/bin/env bash
# Build the static Rust core used by both the Apple linker and the Android NDK.
set -euo pipefail
cd "$(dirname "$0")/.."

target=${1:-}
case "$target" in
    aarch64-apple-ios|aarch64-apple-ios-sim|x86_64-apple-ios)
        export IPHONEOS_DEPLOYMENT_TARGET=${IPHONEOS_DEPLOYMENT_TARGET:-18.5}
        ;;
    aarch64-linux-android|x86_64-linux-android) ;;
    *)
        echo "Usage: $0 <aarch64-apple-ios|aarch64-apple-ios-sim|x86_64-apple-ios|aarch64-linux-android|x86_64-linux-android>" >&2
        exit 2
        ;;
esac

args=(build --locked --release --lib -p teum --target "$target" --target-dir target)
libdir=$(rustc --print target-libdir --target "$target")
if compgen -G "$libdir/libstd-*.rlib" >/dev/null; then
    exec cargo "${args[@]}"
fi

# A source-only Homebrew toolchain ships the matching standard library and
# its vendored crates. Cargo's registry cache alone can lack std-only crates.
vendor=$(rustc --print sysroot)/lib/rustlib/src/rust/library/vendor
if [[ ! -d "$vendor" ]]; then
    echo "Missing Rust standard library. Install it with: rustup target add $target" >&2
    exit 1
fi

# Stable source paths let Cargo reuse compiled std across builds. Publish the
# merged directory atomically so parallel builds never see a partial vendor.
key=$(shasum -a 256 Cargo.lock "$vendor/../Cargo.lock" | shasum -a 256 | cut -c1-24)
sources=target/rust-vendor-$key
if [[ ! -d "$sources" ]]; then
    mkdir -p target
    stage=$(mktemp -d target/rust-vendor.XXXXXXXX)
    trap 'rm -rf "$stage"' EXIT
    cargo vendor --locked --offline --quiet --versioned-dirs "$stage" || {
        echo 'Populate the Cargo cache with cargo fetch --locked and retry.' >&2
        exit 1
    }
    for crate in "$vendor"/*; do
        [[ -d "$stage/${crate##*/}" ]] || ln -s "$crate" "$stage/"
    done
    if ln -sn "${stage##*/}" "$sources" 2>/dev/null; then
        trap - EXIT
    elif [[ ! -d "$sources" ]]; then
        echo "Cannot create $sources" >&2
        exit 1
    fi
fi

RUSTC_BOOTSTRAP=1 cargo "${args[@]}" --offline -Zbuild-std=std,panic_abort \
    --config 'source.crates-io.replace-with="teum-local"' \
    --config "source.teum-local.directory=\"$sources\""
