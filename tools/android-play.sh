#!/usr/bin/env bash
# Build and inspect a Play bundle. Never substitute the development APK key.
set -euo pipefail
set +x
umask 077
cd "$(dirname "$0")/.."
mode=${1:---unsigned}
case "$mode" in
    --unsigned) ;;
    --sign|--sign-existing)
        : "${TEUM_UPLOAD_KEYSTORE:?provide the upload keystore file}"
        : "${TEUM_UPLOAD_ALIAS:?provide the upload alias}"
        : "${TEUM_UPLOAD_STORE_PASSWORD:?provide the keystore password in the environment}"
        TEUM_UPLOAD_KEY_PASSWORD=${TEUM_UPLOAD_KEY_PASSWORD:-$TEUM_UPLOAD_STORE_PASSWORD}
        [[ -f "$TEUM_UPLOAD_KEYSTORE" ]] || { echo "Missing upload keystore" >&2; exit 1; }
        ;;
    *) echo "Usage: $0 [--unsigned|--sign|--sign-existing]" >&2; exit 2 ;;
esac
# Only the JDK signing tools should inherit these variables.
export -n TEUM_UPLOAD_STORE_PASSWORD TEUM_UPLOAD_KEY_PASSWORD
source tools/android-env.sh
out="$PWD/build/play"
mkdir -p "$out" build/android
work=$(mktemp -d "$out/work.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
source tools/play/bundletool.sh
unsigned="$work/Teum-unsigned.aab"
symbols="$work/Teum-native-symbols.zip"
bundle="$unsigned"
report="$work/Teum-play-checks.json"
if [[ "$mode" == --sign-existing ]]; then
    cp "$out/Teum-unsigned.aab" "$unsigned"
    cp "$out/Teum-native-symbols.zip" "$symbols"
    python3 tools/play/verify.py check-input "$out/Teum-play-checks.json" "$work"
else
    code=${TEUM_VERSION_CODE:-$(python3 tools/release-contract.py --field build)}
    name=${TEUM_VERSION_NAME:-$(python3 tools/release-contract.py --field version)}
    if [[ ! "$code" =~ ^[1-9][0-9]{0,9}$ || $code -gt 2100000000 || ! "$name" =~ ^[0-9][A-Za-z0-9.+_-]*$ ]]; then
        echo "Invalid TEUM_VERSION_CODE or TEUM_VERSION_NAME" >&2; exit 2
    fi
    bash tools/android-native.sh
    bash tools/android-compile.sh "$work" --proto-format --replace-version --version-name "$name" --version-code "$code"
    mkdir -p "$work/base"/{manifest,dex}
    unzip -q "$work/base.apk" -d "$work/base"
    mv "$work/base/AndroidManifest.xml" "$work/base/manifest/"
    cp "$work"/dex/classes*.dex "$work/base/dex/"
    for abi in arm64-v8a x86_64; do
        mkdir -p "$work/base/lib/$abi"
        cp "build/android/lib/$abi/libteum.so" "$work/base/lib/$abi/"
    done
    (cd "$work/base" && zip -Xq -r "$work/base.zip" .)
    (cd build/android/symbols && zip -Xq "$symbols" arm64-v8a/libteum.so x86_64/libteum.so)
    "${tool[@]}" build-bundle --modules="$work/base.zip" --config=tools/play/BundleConfig.json --output="$unsigned"
fi

# Exercise device splits, including native-library alignment, without ever giving
# the upload key to bundletool. These short-lived APKs are never distributed.
"${tool[@]}" validate --bundle="$unsigned"
"${tool[@]}" dump manifest --bundle="$unsigned" --module=base > "$work/manifest.xml"
"${tool[@]}" dump config --bundle="$unsigned" > "$work/config.json"
keytool -genkeypair -keystore "$work/check.p12" -alias local-check -storepass changeit -keypass changeit \
    -keyalg RSA -keysize 2048 -validity 1 -dname "CN=Teum local validation"
"${tool[@]}" build-apks --bundle="$unsigned" --output="$work/check.apks" --aapt2="$BT/aapt2" \
    --ks="$work/check.p12" --ks-key-alias=local-check --ks-pass=pass:changeit --key-pass=pass:changeit
unzip -q "$work/check.apks" 'splits/*.apk' -d "$work"
for apk in "$work"/splits/*.apk; do
    "$BT/apksigner" verify "$apk"
    "$BT/zipalign" -c -P 16 4 "$apk"
done
python3 tools/play/verify.py inspect "$work" "$LLVM/llvm-readelf" "${code:-}" "${name:-}"

if [[ "$mode" != --unsigned ]]; then
    bundle="$work/Teum-release.aab"
    (
        export TEUM_UPLOAD_STORE_PASSWORD TEUM_UPLOAD_KEY_PASSWORD
        store=(-keystore "$TEUM_UPLOAD_KEYSTORE" -storepass:env TEUM_UPLOAD_STORE_PASSWORD)
        keytool -exportcert "${store[@]}" -alias "$TEUM_UPLOAD_ALIAS" -file "$work/upload.der"
        keytool -J-Duser.language=en -printcert -file "$work/upload.der" > "$work/certificate.txt"
        if [[ "$TEUM_UPLOAD_ALIAS" == -* ]] || grep -Eiq 'CN[ ]*=[ ]*(Android Debug|Teum local validation)' "$work/certificate.txt"; then
            echo "The development or validation key cannot sign a Play bundle" >&2; exit 1
        fi
        jarsigner "${store[@]}" -keypass:env TEUM_UPLOAD_KEY_PASSWORD -signedjar "$bundle" "$unsigned" "$TEUM_UPLOAD_ALIAS"
        jarsigner -verify -strict "${store[@]}" "$bundle" "$TEUM_UPLOAD_ALIAS"
    )
    "${tool[@]}" validate --bundle="$bundle"
    python3 tools/play/verify.py signed "$work"
fi
mv "$bundle" "$symbols" "$report" "$out/"
echo "Play: $out/${bundle##*/}"
