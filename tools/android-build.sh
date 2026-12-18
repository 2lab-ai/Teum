#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
if [[ ${1:-} != --package-only ]]; then bash tools/android-native.sh; fi
out="$PWD/build/android"
work=$(mktemp -d "$out/package.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir -p "$work"/{gen,r,kt,dex}
"$BT/aapt2" compile --dir android/res -o "$work/res.zip"
"$BT/aapt2" link -o "$work/base.apk" --manifest android/AndroidManifest.xml \
  -I "$ANDROID_JAR" --java "$work/gen" --min-sdk-version 26 --target-sdk-version 36 "$work/res.zip"
javac --release 8 -Xlint:-options -classpath "$ANDROID_JAR" -d "$work/r" "$work/gen/ai/twolab/teum/R.java"
"$KOTLIN_HOME/bin/kotlinc" android/src -jvm-target 1.8 -language-version 2.2 -api-version 2.2 -no-stdlib -classpath "$ANDROID_JAR:$work/r:$KOTLIN_STDLIB" -d "$work/kt"
jar cf "$work/app.jar" -C "$work/kt" . -C "$work/r" .
"$BT/d8" --min-api 26 --lib "$ANDROID_JAR" --output "$work/dex" "$work/app.jar" "$KOTLIN_STDLIB"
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
