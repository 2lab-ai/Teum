#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/swift-tests
base="$PWD/build/swift-tests"
export CLANG_MODULE_CACHE_PATH="$base/clang" SWIFTPM_MODULECACHE_OVERRIDE="$base/swift"
failed=0
for pkg in TeumCore BrainGames TeumApple; do
    export TEUM_STORAGE_ROOT=$(mktemp -d "$base/storage.XXXXXXXX")
    if ! swift test --no-parallel --package-path "ios/Packages/$pkg" --disable-sandbox \
         --cache-path "$base/cache" --config-path "$base/config" --security-path "$base/security" \
         --scratch-path "$base/$pkg" >"$base/$pkg.log" 2>&1; then
        failed=1
        grep -m 10 -E 'error:|failed after|recorded an issue' "$base/$pkg.log" || true
    fi
    tail -n 3 "$base/$pkg.log"
    rm -rf "$TEUM_STORAGE_ROOT"
done
exit "$failed"
