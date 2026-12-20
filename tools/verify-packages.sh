#!/usr/bin/env bash
# Inspect built products without opening user data, a GUI, or a network connection.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/android-env.sh
apk=build/android/Teum-debug.apk
"$BT/apksigner" verify "$apk"
"$BT/zipalign" -c -P 16 4 "$apk"
for abi in arm64-v8a x86_64; do unzip -p "$apk" "lib/$abi/libteum.so" | cmp - "build/android/lib/$abi/libteum.so"; done
test "$("$BT/aapt2" dump xmltree "$apk" --file AndroidManifest.xml |grep -c 'android.appwidget.provider')" -eq 7
echo 'Android APK signature, alignment, native ABIs and widget providers passed'
app=build/ios/Mono.app
widget="$app/PlugIns/WidgetExtension.appex"
for file in "$app/Mono" "$widget/WidgetExtension"; do
  xcrun lipo "$file" -verify_arch arm64
  grep -a -q StopRecordingIntent "$(dirname "$file")/Metadata.appintents/extract.actionsdata"
done
test "$(plutil -extract NSSupportsLiveActivities raw "$app/Info.plist")" = true
echo 'iOS app and widget ARM64, Live Activities capability and stop intent registration passed'
mac=build/desktop/Teum.app
linux=build/desktop/Teum-linux-x86_64
for bundle in "$app" "$widget" "$mac/Contents"; do
  test "$(plutil -extract CFBundleShortVersionString raw "$bundle/Info.plist")" = 1.0
  test "$(plutil -extract CFBundleVersion raw "$bundle/Info.plist")" = 10
done
test -s "$widget/Assets.car"
if grep -aq 'TeumVoiceFixture.wav' "$app/Mono"; then echo "Capture fixture in release" >&2; exit 1; fi
"$BT/aapt2" dump badging "$apk" > build/android/package-info.txt
grep -q "name='ai.twolab.teum' versionCode='10' versionName='1.0'" build/android/package-info.txt
echo 'Teum 1.0 (10) app, widget, APK and desktop versions passed'
codesign --verify --deep --strict "$mac"
test -x "$linux/Teum"
file "$linux/teum-engine" | grep -E 'ELF 64-bit .*x86-64'
for name in index.html app.js style.css island-geometry.js teum-mark.svg; do
  cmp "desktop/ui/$name" "$mac/Contents/Resources/ui/$name"
  cmp "desktop/ui/$name" "$linux/ui/$name"
done
echo 'Both desktop packages have identical UI assets'
scratch=$(mktemp -d "$PWD/build/desktop-verify.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -swift-version 5 -module-cache-path "$PWD/build/desktop/cache" desktop/mac/Engine.swift desktop/mac/tests/EngineProbe.swift -o "$scratch/probe"
TMPDIR="$scratch/" "$scratch/probe" "$PWD/$mac/Contents/MacOS/teum-engine"
python3 - "$scratch" "$mac/Contents/MacOS/teum-engine" <<'PY'
from pathlib import Path
import json, os, subprocess, sys
home = Path(sys.argv[1]) / 'private'
def send(op, **kw):
    raw = subprocess.check_output([sys.argv[2]],input=json.dumps(dict(op=op,**kw)).encode(),env=dict(os.environ,TEUM_HOME=str(home)))
    return json.loads(raw)
assert send("state")["notes"] == []
note = send("save",text="12월 🏔️")["notes"][0]
uid = note["id"]
assert send("save",noteId=uid,text="오후 산책")["notes"][0]["id"] == uid
assert send("search",query="산책")["notes"][0]["text"] == "오후 산책"
assert send("trash",noteId=uid)["notes"][0]["deletedAt"]
assert send("restore",noteId=uid)["notes"][0]["deletedAt"] is None
assert "error" in send("purge",noteId=uid)
day = send("dday",title="시험",day="2027-01-01")["ddays"][0]
assert send("removeDay",dayId=day["id"])["ddays"] == []
path = home / 'journal.json'
before = path.read_bytes()
assert "error" in send("connect",packet="bad",code="bad")
assert before == path.read_bytes()
path.write_bytes(b'{')
assert "error" in send("save",text="test") and path.read_bytes() == b'{'
print("Desktop edit, trash, restore, D-Day, invalid pairing and corrupt local DB protection passed")
PY
