#!/usr/bin/env bash
# Source from repository root. Environment overrides work on non-Homebrew hosts.
export ANDROID_HOME=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-/opt/homebrew/share/android-commandlinetools}}
if [[ -z ${JAVA_HOME:-} && -d /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home ]]; then
    export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home
fi
if [[ -n ${JAVA_HOME:-} ]]; then export PATH="$JAVA_HOME/bin:$PATH"; fi
if [[ -z ${KOTLIN_HOME:-} ]]; then
    if [[ -d /opt/homebrew/opt/kotlin/libexec ]]; then
        KOTLIN_HOME=/opt/homebrew/opt/kotlin/libexec
    else
        KOTLIN_HOME=$(cd "$(dirname "$(command -v kotlinc)")/.." && pwd)
    fi
fi
export KOTLIN_HOME
BT="$ANDROID_HOME/build-tools/${BUILD_TOOLS:-36.0.0}"
ANDROID_JAR="$ANDROID_HOME/platforms/android-36/android.jar"
NDK=${ANDROID_NDK_HOME:-"$ANDROID_HOME/ndk/27.1.12297006"}
case "$(uname)" in Darwin) HOST=darwin-x86_64;; Linux) HOST=linux-x86_64;; *) exit 2;; esac
LLVM="$NDK/toolchains/llvm/prebuilt/$HOST/bin"
# D8 in Build Tools 36 understands Kotlin metadata up to 2.2.
if [[ -z ${KOTLIN_STDLIB:-} ]]; then
    KOTLIN_STDLIB="$KOTLIN_HOME/lib/kotlin-stdlib.jar"
    for candidate in "${GRADLE_USER_HOME:-$HOME/.gradle}"/caches/modules-2/files-2.1/org.jetbrains.kotlin/kotlin-stdlib/2.2.0/*/kotlin-stdlib-2.2.0.jar; do
        if [[ -f "$candidate" ]]; then KOTLIN_STDLIB=$candidate; break; fi
    done
fi
