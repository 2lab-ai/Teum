#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
if [[ ${1:-} != --package-only ]]; then bash tools/android-native.sh; fi
out="$PWD/build/android"
work=$(mktemp -d "$out/package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
bash tools/android-compile.sh "$work"
(cd "$work/dex" && zip -q -0 "$work/base.apk" classes*.dex)
(cd "$out" && zip -q -0 "$work/base.apk" lib/arm64-v8a/libteum.so lib/x86_64/libteum.so)
"$BT/zipalign" -P 16 -f 4 "$work/base.apk" "$work/aligned.apk"
key="${ANDROID_DEBUG_KEYSTORE:-$HOME/.android/debug.keystore}"
if [[ ! -f "$key" ]]; then
  key="$out/debug.keystore"
  if [[ ! -f "$key" ]]; then
    keytool -genkeypair -alias androiddebugkey -keystore "$key" -storepass android -keypass android \
      -dname "CN=Android Debug,O=Android,C=US" -keyalg RSA -keysize 2048 -validity 10000
  fi
fi
apk="$work/Teum-debug.apk"
"$BT/apksigner" sign --ks "$key" --ks-key-alias androiddebugkey --ks-pass pass:android --key-pass pass:android \
  --v4-signing-enabled false --out "$apk" "$work/aligned.apk"
"$BT/apksigner" verify --verbose "$apk"
"$BT/zipalign" -c -P 16 4 "$apk"
mv "$apk" "$out/Teum-debug.apk"
echo "Android: $out/Teum-debug.apk"
