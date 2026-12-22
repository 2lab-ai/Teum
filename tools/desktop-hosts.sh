#!/usr/bin/env bash
# Package the shared WebKit UI with an OS-native floating window and a local engine.
set -euo pipefail
cd "$(dirname "$0")/.."
out="$PWD/build/desktop"
# Used by tools/mac-store.sh only. Keep the store build isolated from the
# ordinary desktop release, including its Rust engine and Swift module cache.
if [[ ${1:-} == macos-store ]]; then
    [[ ${2:-} == "$PWD/build/mac-store/work."* && -d "$2" ]] || exit 2
    out="$2/host"
fi
mkdir -p "$out"
stage=$(mktemp -d "$out/package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
export COPYFILE_DISABLE=1

copy_ui() {
    local dest=$1
    mkdir -p "$dest"
    for asset in index.html style.css island-geometry.js app.js teum-mark.svg; do
        test -s "desktop/ui/$asset" || { echo "Missing desktop/ui/$asset" >&2; exit 1; }
        install -m 644 "desktop/ui/$asset" "$dest/$asset"
    done
    grep -q 'Content-Security-Policy' "$dest/index.html"
    grep -q "connect-src 'none'" "$dest/index.html"
    grep -q 'window.teumShow' "$dest/app.js"
    grep -q 'window.teumReply' "$dest/app.js"
}

verify_engine() {
    local binary=$1
    test -x "$binary" || { echo "Build $binary first." >&2; exit 1; }
    mkdir -p "$stage/smoke"
    echo '{"op":"state"}' | TEUM_HOME="$stage/smoke" "$binary" | python3 -c '
import json,sys
state=json.load(sys.stdin)
assert isinstance(state,dict) and state["notes"] == [] and "slot" in state["stats"]
'
}

publish() {
    local package=$1
    if [[ -e "$out/$package" ]]; then mv "$out/$package" "$stage/previous-$package"; fi
    mv "$stage/$package" "$out/$package" || {
        if [[ -e "$stage/previous-$package" ]]; then mv "$stage/previous-$package" "$out/$package"; fi
        return 1
    }
    printf '%s\n' "$out/$package"
}

package_macos() {
    local binary="build/engines/macos/teum-engine"
    local swift_flags=(-swift-version 5 -parse-as-library -O)
    if [[ ${1:-} == store ]]; then
        binary="build/mac-store/cargo/aarch64-apple-darwin/release/teum-engine"
        swift_flags+=(-D TEUM_MAC_STORE)
    fi
    local app="$stage/Teum.app"
    local contents="$app/Contents"
    local catalog="ios/App/Assets.xcassets/AppIcon.appiconset"
    local icons="$stage/Teum.iconset"
    local arch
    arch=$(uname -m)
    verify_engine "$binary"
    xcrun lipo "$binary" -verify_arch "$arch"
    mkdir -p "$contents/MacOS" "$icons" "$out/cache"
    copy_ui "$contents/Resources/ui"
    install -m 644 desktop/NOTICE "$contents/Resources/NOTICE"
    install -m 644 desktop/mac/PrivacyInfo.xcprivacy "$contents/Resources/PrivacyInfo.xcprivacy"
    install -m 644 desktop/mac/Info.plist "$contents/Info.plist"
    install -m 755 "$binary" "$contents/MacOS/teum-engine"
    for size in 16 32 64 128 256 512 1024; do
        # Finder's 16 and 32 px slots need the small drawing with fewer spokes.
        local source="$catalog/Icon-1024.png"
        if (( size <= 32 )); then source="$catalog/Icon-40.png"; fi
        sips -s format png -z "$size" "$size" "$source" --out "$icons/$size.png" >/dev/null
    done
    # ICNS stores the PNG representations as length-prefixed chunks.
    python3 - "$icons" "$contents/Resources/Teum.icns" <<'PY_ICNS'
from pathlib import Path
import struct, sys
def chunk(tag, data):
    return struct.pack(">4sI", tag, len(data)+8) + data
kinds = [b"icp4", b"icp5", b"icp6", b"ic07", b"ic08", b"ic09", b"ic10"]
sizes = (16, 32, 64, 128, 256, 512, 1024)
parts = [chunk(tag, (Path(sys.argv[1])/f"{size}.png").read_bytes()) for tag, size in zip(kinds,sizes)]
Path(sys.argv[2]).write_bytes(chunk(b"icns", b"".join(parts)))
PY_ICNS
    sips -g format "$contents/Resources/Teum.icns" | grep -q "format: icns"
    xcrun swiftc "${swift_flags[@]}" -target "$arch-apple-macosx13.0" \
        -module-cache-path "$out/cache" desktop/mac/*.swift -o "$contents/MacOS/Teum"
    plutil -lint "$contents/Info.plist"
    if [[ ${1:-} != store ]]; then
        codesign --force --sign - --identifier ai.twolab.teum.engine "$contents/MacOS/teum-engine"
        codesign --force --sign - "$app"
        codesign --verify --deep --strict "$app"
    fi
    publish Teum.app
}

package_linux() {
    local binary="build/engines/linux-x86_64/teum-engine"
    local folder="$stage/Teum-linux-x86_64"
    test -x "$binary" || { echo "Build $binary first." >&2; exit 1; }
    file "$binary" | grep -Eq 'ELF 64-bit .*x86-64'
    if [[ $(uname -s)-$(uname -m) == Linux-x86_64 ]]; then verify_engine "$binary"; fi
    copy_ui "$folder/ui"
    python3 tools/release-contract.py --json > "$folder/version.json"
    install -m 644 desktop/NOTICE "$folder/NOTICE"
    python3 -c 'from pathlib import Path
for p in ("desktop/linux/Teum", "desktop/linux/audio.py"):
    compile(Path(p).read_text(), p, "exec")'
    install -m 755 "$binary" "$folder/teum-engine"
    install -m 755 desktop/linux/Teum "$folder/Teum"
    install -m 644 desktop/linux/audio.py "$folder/audio.py"
    install -m 644 desktop/linux/README.md "$folder/README.md"
    install -m 644 android/res/drawable-xxxhdpi/ic_teum.jpg "$folder/Teum.jpg"
    publish Teum-linux-x86_64
}

case "${1:-all}" in
    macos|mac) package_macos ;;
    macos-store) package_macos store ;;
    linux|linux-x86_64) package_linux ;;
    all) package_macos; package_linux ;;
    *) echo 'Usage: tools/desktop-hosts.sh [all|macos|linux]' >&2; exit 2 ;;
esac
