#!/usr/bin/env bash
# Compile one clean base module for the direct APK or the Play bundle.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
work=${1:?expected an output directory}
shift
mkdir -p "$work"/{gen,r,kt,dex}
"$BT/aapt2" compile --dir android/res -o "$work/res.zip"
"$BT/aapt2" link -o "$work/base.apk" --manifest android/AndroidManifest.xml \
  -I "$ANDROID_JAR" --java "$work/gen" --min-sdk-version 26 --target-sdk-version 36 "$@" "$work/res.zip"
javac --release 8 -Xlint:-options -classpath "$ANDROID_JAR" -d "$work/r" "$work/gen/ai/twolab/teum/R.java"
"$KOTLIN_HOME/bin/kotlinc" android/src -jvm-target 1.8 -language-version 2.2 -api-version 2.2 -no-stdlib -classpath "$ANDROID_JAR:$work/r:$KOTLIN_STDLIB" -d "$work/kt"
jar cf "$work/app.jar" -C "$work/kt" . -C "$work/r" .
mode=--debug
if [[ ${1:-} == --proto-format ]]; then mode=--release; fi
"$BT/d8" "$mode" --min-api 26 --lib "$ANDROID_JAR" --output "$work/dex" "$work/app.jar" "$KOTLIN_STDLIB"
