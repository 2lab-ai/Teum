#!/usr/bin/env bash
# Input is the archive produced by TransferProbeKt in tools/test-bridge.sh.
set -euo pipefail
input=${1:?Pass the ZIP produced by TransferProbeKt}
[[ "$input" == /* ]] || input="$PWD/$input"
cd "$(dirname "$0")/../.."
source tools/android-env.sh
mkdir -p build
work=$(mktemp -d "$PWD/build/zip-check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$PWD/build/host-module-cache"
export TEUM_STORAGE_ROOT="$work/storage"
mkdir -p "$TEUM_STORAGE_ROOT"

# Use the host archive from the bridge test. No simulator, device build or account required.
for module in TeumCore TeumWidgetSupport TeumApple; do
  src="ios/Packages/$module/Sources/$module"
  if [[ "$module" == TeumWidgetSupport ]]; then src="ios/Packages/TeumApple/Sources/$module"; fi
  sources=()
  while IFS= read -r file; do sources+=("$file"); done < <(find "$src" -name '*.swift' -type f | sort)
  swiftc -Xfrontend -disable-sandbox -swift-version 5 -parse-as-library -whole-module-optimization -module-name "$module" \
    -package-name "$module" -I shared/include -I "$work" -emit-module \
    -emit-module-path "$work/$module.swiftmodule" -emit-object -o "$work/$module.o" \
    "${sources[@]}"
done
swiftc -parse-as-library -I shared/include -I "$work" tools/tests/ZipExchange.swift \
  "$work/TeumCore.o" "$work/TeumWidgetSupport.o" "$work/TeumApple.o" target/release/libteum.a -framework Security -o "$work/exchange"
"$work/exchange" "$input" "$work/ios.zip"
java tools/tests/VerifyZip.java "$input" "$work/ios.zip"
