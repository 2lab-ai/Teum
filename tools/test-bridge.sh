#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
mkdir -p build
work=$(mktemp -d "$PWD/build/check.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$PWD/build/host-module-cache"
cargo build --release --locked --lib -p teum
cc -dynamiclib -std=c11 -Ishared/include -I"$JAVA_HOME/include" -I"$JAVA_HOME/include/darwin" \
  android/bridge.c target/release/libteum.a -framework Security -framework CoreFoundation -o "$work/libteum.dylib"
core=ios/Packages/TeumCore/Sources/TeumCore
swiftc -I shared/include "$core/TeumBridge.swift" "$core/Backup/BackupCodec.swift" tools/tests/Exchange.swift \
  target/release/libteum.a -framework Security -o "$work/exchange"
"$BT/aapt2" compile --dir android/res -o "$work/res.zip"
"$BT/aapt2" link -o "$work/base.apk" --manifest android/AndroidManifest.xml -I "$ANDROID_JAR" --java "$work/gen" "$work/res.zip"
mkdir -p "$work/r"
javac --release 8 -Xlint:-options -classpath "$ANDROID_JAR" -d "$work/r" "$work/gen/ai/twolab/teum/R.java"
"$KOTLIN_HOME/bin/kotlinc" android/src android/tests -jvm-target 1.8 -cp "$ANDROID_JAR:$work/r" -language-version 2.2 -api-version 2.2 -include-runtime -d "$work/probe.jar"
"$work/exchange" "$work" write
java -Djava.library.path="$work" -cp "$work/probe.jar:$ANDROID_JAR:$work/r" ai.twolab.teum.CoreProbeKt "$work"
"$work/exchange" "$work" read
java -cp "$work/probe.jar:$ANDROID_JAR:$work/r" ai.twolab.teum.PlatformProbeKt
java -cp "$work/probe.jar:$ANDROID_JAR:$work/r" ai.twolab.teum.CaptureProbeKt
java -Djava.library.path="$work" -cp "$work/probe.jar:$ANDROID_JAR:$work/r" ai.twolab.teum.TransferProbeKt "$work/android-interop.zip" android/res/drawable-xxxhdpi/ic_teum.jpg
bash tools/tests/zip-interop.sh "$work/android-interop.zip"
