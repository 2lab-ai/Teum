#!/usr/bin/env bash
# Assemble the unsigned device app including its WidgetKit extension.
# Run tools/apple-core.sh first to refresh the Rust XCFramework.
set -euo pipefail
cd "$(dirname "$0")/.."

native=ios/Packages/TeumCore/TeumNative.xcframework/ios-arm64
[[ -f "$native/libteum.a" ]] || { echo 'Run bash tools/apple-core.sh first.' >&2; exit 1; }
out="$PWD/build/ios"
mkdir -p "$out"/{tmp,cache}
export TMPDIR="$out/tmp/" CLANG_MODULE_CACHE_PATH="$out/cache"
stage=$(mktemp -d "$out/tmp/assemble.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Mono.app"
widget="$app/PlugIns/WidgetExtension.appex"
mode=${TEUM_IOS_BUILD:-auto}

case "$mode" in
    auto|xcode)
        if xcodebuild -project ios/Teum.xcodeproj -scheme Teum -configuration Release \
            -destination generic/platform=iOS -derivedDataPath "$out/DerivedData" \
            -disableAutomaticPackageResolution -skipPackageUpdates \
            CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build >"$out/xcode.log" 2>&1; then
            ditto "$out/DerivedData/Build/Products/Release-iphoneos/Mono.app" "$app"
        elif [[ "$mode" == auto ]] && grep -Eq '(sandbox_apply|ManifestLoading/.*)[: ].*Operation not permitted' "$out/xcode.log"; then
            echo 'Xcode cannot load SwiftPM manifests in this environment. Using the iPhoneOS SDK directly.' >&2
            mode=direct
        else
            tail -n 40 "$out/xcode.log" >&2
            exit 1
        fi
        ;;
    direct) ;;
    *) echo 'TEUM_IOS_BUILD must be auto, xcode or direct.' >&2; exit 2 ;;
esac

if [[ "$mode" == direct ]]; then
    python3 tools/ios-direct.py "$stage" "$native" >"$out/direct.log" 2>&1 || {
        grep -m 10 'error:' "$out/direct.log" >&2 || tail -n 25 "$out/direct.log" >&2
        echo "See $out/direct.log" >&2
        exit 1
    }
fi

plutil -lint "$app/Info.plist" "$widget/Info.plist"
for binary in "$app/Mono" "$widget/WidgetExtension"; do
    test -x "$binary"
    xcrun lipo "$binary" -verify_arch arm64
done
test -s "$app/Assets.car"
test -s "$widget/Metadata.appintents/extract.actionsdata"
if [[ -d "$out/Mono.app" ]]; then mv "$out/Mono.app" "$stage/previous.app"; fi
mv "$app" "$out/Mono.app"
echo "Unsigned iOS app: $out/Mono.app"
