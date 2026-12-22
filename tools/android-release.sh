#!/usr/bin/env bash
# Sign the CI build for the stable channel.
#
# CI signs every run with a new throwaway key, and Android refuses to update an app
# whose certificate changed. People had to uninstall, which deletes their notes.
# Stable APKs therefore always carry the certificate pinned in android/release-cert.sha256.
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/.."
[[ $# -eq 2 && -f "$1" ]] || { echo "Usage: $0 Teum-android-debug.zip output-dir" >&2; exit 2; }
: "${TEUM_RELEASE_KEYSTORE:?provide the release keystore file}"
: "${TEUM_RELEASE_ALIAS:?provide the release key alias}"
: "${TEUM_RELEASE_PASSWORD:?provide the keystore password in the environment}"
source tools/android-env.sh
zip=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
mkdir -p "$2" build
out=$(cd "$2" && pwd)
pinned=$(tr -d '[:space:]' < "${TEUM_RELEASE_CERT:-android/release-cert.sha256}")
[[ "$pinned" =~ ^[0-9a-f]{64}$ ]] || { echo "Invalid pinned certificate" >&2; exit 1; }
work=$(mktemp -d "$PWD/build/android-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

mkdir "$work/package"
unzip -q "$zip" -d "$work/package"
debug="$work/package/Teum-debug.apk"
apk="$work/package/Teum-android.apk"
"$BT/zipalign" -c -P 16 4 "$debug"
"$BT/apksigner" sign --ks "$TEUM_RELEASE_KEYSTORE" --ks-key-alias "$TEUM_RELEASE_ALIAS" \
  --ks-pass env:TEUM_RELEASE_PASSWORD --key-pass env:TEUM_RELEASE_PASSWORD \
  --v4-signing-enabled false --out "$apk" "$debug"
"$BT/zipalign" -c -P 16 4 "$apk"
actual=$("$BT/apksigner" verify --print-certs "$apk" | sed -n 's/^Signer #1 certificate SHA-256 digest: //p')
[[ "$actual" == "$pinned" ]] || { echo "This key does not match the pinned release certificate" >&2; exit 1; }

# Signing must not change the app itself.
"$BT/aapt2" dump badging "$apk" > "$work/badging.txt"
python3 tools/release-contract.py --android-badging "$work/badging.txt"
python3 - "$debug" "$apk" <<'PY'
import sys
from zipfile import ZipFile
def contents(path):
    with ZipFile(path) as archive:
        return {i.filename: i.CRC for i in archive.infolist() if not i.filename.startswith("META-INF/")}
before, after = map(contents, sys.argv[1:])
assert before == after, "signing changed the app contents"
PY
rm "$debug"
(cd "$work/package" && zip -q -r -X "$work/Teum-android.zip" .)
unzip -tq "$work/Teum-android.zip"
mv "$apk" "$out/Teum-android.apk"
mv "$work/Teum-android.zip" "$out/Teum-android.zip"
echo "Signed $out/Teum-android.apk and Teum-android.zip with $actual"
