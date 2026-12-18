#!/usr/bin/env bash
# Run each native shell with its packaged engine using synthetic, isolated data.
set -euo pipefail
cd "$(dirname "$0")/../.."
target=${1:?usage: desktop.sh macos or linux}
mkdir -p build/demos
scratch=$(mktemp -d "$PWD/build/demos/capture.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
export TEUM_HOME="$scratch/home" TEUM_FRAMES="$scratch/frames" TEUM_DRIVER="$PWD/tools/demo/desktop.js"
mkdir -m 700 "$TEUM_HOME" "$TEUM_FRAMES"
case "$target" in
  macos)
    cp -R build/desktop/Teum.app "$scratch/"
    bundle="$scratch/Teum.app"
    engine="$bundle/Contents/MacOS/teum-engine"
    xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macosx13.0" -parse-as-library \
        -module-cache-path "$PWD/build/desktop/cache" -D TEUM_DEMO desktop/mac/*.swift \
        tools/demo/macos.swift -o "$bundle/Contents/MacOS/Teum"
    codesign --force --sign - "$bundle"
    command=("$bundle/Contents/MacOS/Teum")
    ;;
  linux)
    package="$PWD/build/desktop/Teum-linux-x86_64"
    engine="$package/teum-engine"
    export WEBKIT_DISABLE_DMABUF_RENDERER=1 LIBGL_ALWAYS_SOFTWARE=1 GDK_BACKEND=x11 GDK_SCALE=1
    command=(dbus-run-session -- xvfb-run -a -s '-screen 0 1280x800x24'
             /usr/bin/python3 tools/demo/linux.py "$package/Teum")
    ;;
  *) echo "Expected macos or linux" >&2; exit 2 ;;
esac

python3 - "$engine" "${command[@]}" <<'PY'
from datetime import datetime, timedelta
import json
from pathlib import Path
import os
import subprocess
import sys

def call(**request):
    response = subprocess.check_output([sys.argv[1]], input=json.dumps(request).encode(), timeout=10)
    data = json.loads(response)
    if "notes" not in data or data.get("repo") or data.get("error"):
        raise RuntimeError("Unexpected engine state")
    return data

if call(op="state")["notes"]:
    raise RuntimeError("Demo storage must be empty")
now = datetime.now().replace(hour=12, minute=0)
for index, label in enumerate(("동네 서점에서 고른 책", "첫 곡의 멜로디 구상", "저녁 하늘은 연보라색",
                               "주말에 다녀올 오름 정하기", "기타 연습 20분", "작업실 정리"), 1):
    stamp = int((now - timedelta(days=index)).timestamp() * 1000)
    call(op="save", date=stamp, text=label)
subprocess.run(sys.argv[2:], timeout=180, check=True)
state = call(op="state")
assert any("산책길" in n["text"] for n in state["notes"])
photo = next(n for n in state["notes"] if n["mediaCount"] == 1)
assert photo["availablePhotos"] == photo["photoIds"] and not photo["text"]
request = {"op": "photo", "noteId": photo["id"], "photoId": photo["photoIds"][0]}
saved = json.loads(subprocess.check_output([sys.argv[1]], input=json.dumps(request).encode(), timeout=10))
assert saved["image"].startswith("data:image/png;base64,iVBOR")
assert any(day["title"] == "제주 여행" for day in state["ddays"])
frames = Path(os.environ["TEUM_FRAMES"])
assert len(list(frames.glob("*.png"))) == 255
# Reject an empty surface or a frozen capture before publishing anything.
stills = {(frames / f"{i:04d}.png").read_bytes() for i in (16, 60, 78, 99, 132, 158, 176, 210, 223, 240)}
if len(stills) < 9 or min(map(len, stills)) < 4_000:
    raise RuntimeError("WebKit did not render a complete note, search, image and calendar flow")
PY

ffmpeg -hide_banner -loglevel error -y -framerate 10 -i "$TEUM_FRAMES/%04d.png" \
    -vf 'fps=30,format=yuv420p' -c:v libx264 -crf 16 -movflags +faststart -an \
    "build/demos/$target.mp4"
ffprobe -v error -show_entries stream=width,height,duration "build/demos/$target.mp4"
