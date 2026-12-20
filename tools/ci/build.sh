#!/usr/bin/env bash
# Build one platform on its native runner. Only the packaged artifact is published.
set -euo pipefail
cd "$(dirname "$0")/../.."

platform=${1:-}
case "$platform" in
    ios|macos) runner=Darwin-arm64 ;;
    linux) runner=Linux-x86_64 ;;
    android) runner=Linux-x86_64 ;;
    *) echo "Usage: $0 ios|macos|linux|android" >&2; exit 2 ;;
esac
if [[ "$platform" != android || ${GITHUB_ACTIONS:-} == true ]]; then
    [[ "$(uname -s)-$(uname -m)" == "$runner" ]] || { echo "Expected $runner" >&2; exit 2; }
fi

mkdir -p build/releases
stage=$(mktemp -d "$PWD/build/release.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
export COPYFILE_DISABLE=1

if [[ ${GITHUB_ACTIONS:-} == true ]]; then
    # Include the local Korean dictation API on runners with multiple Xcode installations.
    if [[ "$platform" == macos ]]; then
        if [[ "$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)" -lt 26 ]]; then
            candidate=$(python3 - <<'PY_XCODE'
from pathlib import Path
import re
apps = [(tuple(map(int, match[1].split("."))), path)
        for path in Path("/Applications").glob("Xcode_*.app")
        if (match := re.fullmatch(r"Xcode_((?:2[6-9]|[3-9][0-9])(?:[.]\d+)+)[.]app", path.name))]
if not apps:
    raise SystemExit("A macOS 26+ SDK is required for the release speech path.")
print(max(apps)[1] / "Contents/Developer")
PY_XCODE
)
            export DEVELOPER_DIR="$candidate"
        fi
        xcrun swiftc --version
        xcodebuild -version
        [[ "$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)" -ge 26 ]]
    fi
    # Avoid mixing a Homebrew rustc with rustup's cross-platform standard libraries.
    export PATH="$HOME/.cargo/bin:$PATH" RUSTUP_TOOLCHAIN=stable
    rustup toolchain install stable --profile minimal --no-self-update
    case "$platform" in
        ios) rustup target add aarch64-apple-ios aarch64-apple-ios-sim ;;
        android) rustup target add aarch64-linux-android x86_64-linux-android ;;
    esac
    if [[ "$platform" == android ]]; then
        export JAVA_HOME="${JAVA_HOME_21_X64:-${JAVA_HOME:?JDK 21 required}}"
        export PATH="$JAVA_HOME/bin:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
        export BUILD_TOOLS=36.0.0 ANDROID_NDK_HOME="$ANDROID_HOME/ndk/27.1.12297006"
        sdkmanager --install "platforms;android-36" "build-tools;$BUILD_TOOLS" "ndk;27.1.12297006"
        compiler="$stage/kotlin.zip"
        curl --fail --location --retry 3 --silent --show-error \
            https://github.com/JetBrains/kotlin/releases/download/v2.2.0/kotlin-compiler-2.2.0.zip -o "$compiler"
        echo "1adb6f1a5845ba0aa5a59e412e44c8e405236b957de1a9683619f1dca3b16932  $compiler" | sha256sum --check
        unzip -q "$compiler" -d "$stage"
        export KOTLIN_HOME="$stage/kotlinc" KOTLIN_STDLIB="$stage/kotlinc/lib/kotlin-stdlib.jar"
    fi
fi

rustc --version
payload="$stage/package"
mkdir -p "$payload/desktop/linux" "$payload/shared/resources"
cp LICENSE THIRD_PARTY_NOTICES.md "$payload/"
cp -R licenses "$payload/"
cp desktop/NOTICE "$payload/desktop/"
cp desktop/linux/README.md "$payload/desktop/linux/"
cp shared/resources/bip39-english.txt "$payload/shared/resources/"

case "$platform" in
    ios)
        xcodebuild -version
        TEUM_IOS_BUILD=direct make ios
        app=build/ios/Mono.app
        test "$(plutil -extract NSSupportsLiveActivities raw "$app/Info.plist")" = true
        test -s "$app/Metadata.appintents/extract.actionsdata"
        cp -R "$app" "$payload/"
        file=Teum-ios-unsigned.zip
        ;;
    android)
        if [[ ${TEUM_PLAY_BUNDLE:-0} == 1 ]]; then
            bash tools/android-play.sh --unsigned
            exit 0
        fi
        make android
        apk=build/android/Teum-debug.apk
        for abi in arm64-v8a x86_64; do
            unzip -p "$apk" "lib/$abi/libteum.so" | cmp - "build/android/lib/$abi/libteum.so"
        done
        cp "$apk" "$payload/"
        file=Teum-android-debug.zip
        ;;
    linux|macos)
        engine_dir="build/engines/$platform"
        if [[ "$platform" == linux ]]; then engine_dir+="-x86_64"; fi
        mkdir -p "$engine_dir"
        cargo build --manifest-path desktop/engine/Cargo.toml --locked --release --target-dir desktop/engine/target
        install -m 755 desktop/engine/target/release/teum-engine "$engine_dir/teum-engine"
        bash tools/desktop-hosts.sh "$platform"
        if [[ "$platform" == linux ]]; then
            cp -R build/desktop/Teum-linux-x86_64 "$payload/"
            file=Teum-linux-x86_64.tar.gz
        else
            cp -R build/desktop/Teum.app "$payload/"
            codesign --verify --deep --strict "$payload/Teum.app"
            file=Teum-macos-arm64.zip
        fi
        ;;
esac

case "$file" in
    *.zip) (cd "$payload" && zip -q -r -X "$stage/$file" .)
           unzip -tq "$stage/$file" ;;
    *.tar.gz) tar -C "$payload" -czf "$stage/$file" .
              tar -tzf "$stage/$file" >/dev/null ;;
esac
mv "$stage/$file" "build/releases/$file"
echo "Packaged build/releases/$file"
