"""Inspect the compiled Play payload and emit a report without account information."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
from zipfile import ZIP_STORED, ZipFile

ANDROID = "{http://schemas.android.com/apk/res/android}"
PERMISSIONS = {
    "INTERNET", "ACCESS_NETWORK_STATE", "RECORD_AUDIO", "POST_NOTIFICATIONS",
    "FOREGROUND_SERVICE", "FOREGROUND_SERVICE_MICROPHONE", "RECEIVE_BOOT_COMPLETED",
    "SCHEDULE_EXACT_ALARM",
}
ABIS = {"arm64-v8a": "AArch64", "x86_64": "Advanced Micro Devices X86-64"}
UNSIGNED = "Teum-unsigned.aab"
SIGNED = "Teum-release.aab"
SYMBOLS = "Teum-native-symbols.zip"
REPORT = "Teum-play-checks.json"


def require(condition, message):
    if not condition:
        raise SystemExit(f"Play check failed: {message}")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(work, code, name):
    root = ET.parse(work / "manifest.xml").getroot()
    version = root.get(ANDROID + "versionCode")
    label = root.get(ANDROID + "versionName")
    require(root.get("package") == "ai.twolab.teum", "package")
    require(0 < int(version) <= 2100000000 and label, "version")
    if code:
        require(version == code and label == name, "requested version does not match compiled manifest")
    sdk = root.find("uses-sdk")
    require(sdk.get(ANDROID + "minSdkVersion") == "26", "minimum SDK")
    require(sdk.get(ANDROID + "targetSdkVersion") == "36", "target SDK")
    permissions = sorted(element.get(ANDROID + "name") for element in root
                         if element.tag.startswith("uses-permission"))
    require(permissions == sorted("android.permission." + p for p in PERMISSIONS),
            "review changed permissions and Play disclosures")
    app = root.find("application")
    for attr in ("debuggable", "testOnly"):
        require(app.get(ANDROID + attr, "false") == "false", attr)
    for attr in ("allowBackup", "usesCleartextTraffic", "extractNativeLibs"):
        require(app.get(ANDROID + attr) == "false", attr)
    services = [s for s in app.findall("service") if s.get(ANDROID + "foregroundServiceType")]
    require(len(services) == 1 and services[0].get(ANDROID + "name") == ".VoiceService"
            and services[0].get(ANDROID + "exported") == "false"
            and services[0].get(ANDROID + "foregroundServiceType") in {"microphone", "0x00000080", "128"},
            "foreground service must be restricted to microphone recording")
    return {"package": root.get("package"), "versionCode": int(version), "versionName": label,
            "minSdk": 26, "targetSdk": 36, "permissions": permissions, "foregroundService": "microphone",
            "debuggable": False, "testOnly": False, "allowBackup": False, "usesCleartextTraffic": False}


def native(work, readelf):
    splits = sorted((work / "splits").glob("*.apk"))
    expected = {f"lib/{abi}/libteum.so" for abi in ABIS}
    checked = {}
    with ZipFile(work / UNSIGNED) as aab, ZipFile(work / SYMBOLS) as symbols:
        require({p for p in aab.namelist() if p.endswith(".so")} == {"base/" + p for p in expected},
                "bundle ABIs")
        require(set(symbols.namelist()) == {p[4:] for p in expected}, "symbol archive layout")
        for path in splits:
            with ZipFile(path) as apk:
                for entry in apk.infolist():
                    fn = entry.filename
                    if not fn.endswith(".so"):
                        continue
                    require(fn in expected and entry.compress_type == ZIP_STORED, "native APK library packaging")
                    abi = fn.split("/")[1]
                    lib = apk.read(fn)
                    require(lib == aab.read("base/" + fn), "APK library differs from bundle")
                    binary, table = work / "lib.so", work / "symbols.so"
                    binary.write_bytes(lib)
                    table.write_bytes(symbols.read(fn[4:]))
                    elf = subprocess.check_output([readelf, "-Whln", binary], text=True)
                    debug = subprocess.check_output([readelf, "-WSn", table], text=True)
                    loads = [int(line.split()[-1], 16) for line in elf.splitlines()
                             if line.lstrip().startswith("LOAD ")]
                    require(loads and min(loads) >= 16384, f"{abi} ELF alignment")
                    require(ABIS[abi] in elf, f"{abi} architecture")
                    build = re.search(r"Build ID: ([a-f0-9]+)", elf)
                    require(build and build.group(0) in debug and ".symtab" in debug,
                            f"{abi} symbols do not match")
                    checked[abi] = {"buildId": build[1], "elfAlignment": min(loads)}
    require(set(checked) == set(ABIS), "missing native APK split")
    return {"abis": checked, "verifiedApks": [p.name for p in splits], "apkZipAlignment": 16384}


def inspect(work, readelf, code, name):
    config = json.loads((work / "config.json").read_text())
    opt = config["optimizations"]["uncompressNativeLibraries"]
    require(opt["enabled"] and opt["alignment"] == "PAGE_ALIGNMENT_16K", "bundle page alignment")
    report = manifest(work, code, name)
    report.update(native(work, readelf))
    report.update(bundletool=config["bundletool"]["version"], signed=False,
                  sha256={f: digest(work / f) for f in (UNSIGNED, SYMBOLS)})
    write(work, report)


def check_input(path, work):
    previous = json.loads(path.read_text())
    for file in (UNSIGNED, SYMBOLS):
        require(previous["sha256"][file] == digest(work / file), f"{file} changed since verification")


def signed(work):
    report = json.loads((work / REPORT).read_text())
    report["sha256"][SIGNED] = digest(work / SIGNED)
    report.update(signed=True, uploadCertificateSha256=digest(work / "upload.der"))
    write(work, report)


def write(work, report):
    (work / REPORT).write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    action, path, *args = sys.argv[1:]
    if action == "inspect":
        inspect(Path(path), *args)
    elif action == "check-input":
        check_input(Path(path), Path(args[0]))
    elif action == "signed":
        signed(Path(path))
    else:
        raise SystemExit("Unknown verification action")
