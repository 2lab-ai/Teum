#!/bin/bash
# Run from any directory on macOS with Xcode command line tools and FFmpeg.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=build/store-art
mkdir -p "$out/source"
target=${1:-demos}

# demo-media for app 4fd7b58bd0381f2a050dff0424c2cf0714637a77.
# Refresh the media revision, both digests and the selected frames as a set.
media=14839c78ea91504de23f0475ee21adfb136b3b71
fetch() {
    local file="$out/source/$1.mp4"
    if [[ ! -s "$file" ]]; then
        curl -fLsS --retry 2 --proto '=https' \
          "https://raw.githubusercontent.com/2lab-ai/Teum/$media/$1.mp4" -o "$file.part"
        printf '%s  %s\n' "$2" "$file.part" | shasum -a 256 -c -
        mv "$file.part" "$file"
    else
        printf '%s  %s\n' "$2" "$file" | shasum -a 256 -c -
    fi
}
case "$target" in
    demos)
        command -v ffmpeg >/dev/null || { echo 'Install FFmpeg first.' >&2; exit 1; }
        mkdir -p "$out/android"/{ko-KR,en-US} "$out/macos"/{ko-KR,en-US}
        fetch android 78547f15c5d48a48b7a507c59ba59a676fbd597684c2b4c0c81a86fd4c9d3e87
        fetch macos 13810ae3ae8c6c27252f36ed60fbd881eade909aae75574c7a07e263b7b9a348
        ;;
    iphone|ipad)
        # Keep full-resolution, unedited captures from tools/demo/ios.py intact.
        test -d "build/store-shots/$target" || {
            echo "Capture build/store-shots/$target with TEUM_SHOTS=$target first." >&2
            exit 1
        }
        mkdir -p "$out/$target"/{ko-KR,en-US}
        ;;
    *)
        echo "Usage: $0 [demos|iphone|ipad]" >&2
        exit 2
        ;;
esac

swiftc -module-cache-path "$out/source/cache" -target "$(uname -m)-apple-macosx13.0" \
    tools/store-art/Render.swift -o "$out/source/render-$target"
"$out/source/render-$target" "$out" "$target"
