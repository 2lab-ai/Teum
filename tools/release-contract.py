#!/usr/bin/env python3
"""Compare the native project versions, an optional stable tag and built Teum products."""

import argparse
import json
import plistlib
import re
import sys
from pathlib import Path
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
ANDROID = "{http://schemas.android.com/apk/res/android}"
PACKAGE = "ai.twolab.teum"
IOS = "study.labforadvanced.Mono"
MACOS = "ai.twolab.teum.desktop"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_plist(path, identifier, release):
    info = plistlib.loads(path.read_bytes())
    expected = (identifier, release["version"], release["build"])
    actual = (info.get("CFBundleIdentifier"), info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"))
    require(actual == expected, f"{path}: expected {expected}, got {actual}")


def check_xcode(project, release):
    # Read each buildSettings block independently. Linux validation cannot use plutil.
    configurations = []
    for body, name in re.findall(r"buildSettings\s*=\s*\{(.*?)\};\s*name\s*=\s*(\w+);", project, re.S):
        fields = dict(re.findall(r"^\s*(\w+)\s*=\s*([^;]+);", body, re.M))
        identifier = fields.get("PRODUCT_BUNDLE_IDENTIFIER")
        if not identifier:
            continue
        actual = (fields.get("MARKETING_VERSION"), fields.get("CURRENT_PROJECT_VERSION"))
        expected = (release["version"], release["build"])
        require(actual == expected, f"{identifier} {name}: expected {expected}, got {actual}")
        configurations.append((identifier, name))
    for identifier in (IOS, IOS + ".Widget"):
        for name in ("Debug", "Release"):
            require(configurations.count((identifier, name)) == 1, f"Missing or duplicate {name} for {identifier}")


def source_release():
    # Android's native manifest also supplies the default Play version. Do not
    # maintain a second version constant in verification or packaging scripts.
    root = ElementTree.parse(ROOT / "android/AndroidManifest.xml").getroot()
    require(root.get("package") == PACKAGE, "Unexpected Android package")
    version = root.get(ANDROID + "versionName", "")
    build = root.get(ANDROID + "versionCode", "")
    require(re.fullmatch(r"[1-9][0-9]*(?:\.(?:0|[1-9][0-9]*)){1,2}", version), "Invalid marketing version")
    require(re.fullmatch(r"[1-9][0-9]{0,3}", build), "Expected a positive Apple-compatible integer build number")
    tag = "v" + version + (".0" if version.count(".") == 1 else "")
    release = dict(version=version, build=build, tag=tag)
    check_xcode((ROOT / "ios/Teum.xcodeproj/project.pbxproj").read_text(), release)
    check_plist(ROOT / "desktop/mac/Info.plist", MACOS, release)
    return release


def check_products(args, release):
    if args.ios_app:
        check_plist(args.ios_app / "Info.plist", IOS, release)
        check_plist(args.ios_app / "PlugIns/WidgetExtension.appex/Info.plist", IOS + ".Widget", release)
    if args.mac_app:
        check_plist(args.mac_app / "Contents/Info.plist", MACOS, release)
    if args.android_badging:
        # aapt2 dump badging emits other package names below the package: line.
        lines = [line for line in args.android_badging.read_text().splitlines() if line.startswith("package: ")]
        require(len(lines) == 1, "Expected a single Android package declaration")
        fields = dict(re.findall(r" (\w+)='([^']*)'", lines[0]))
        expected = (PACKAGE, release["version"], release["build"])
        actual = (fields.get("name"), fields.get("versionName"), fields.get("versionCode"))
        require(actual == expected, f"APK: expected {expected}, got {actual}")
    if args.linux_dir:
        info = json.loads((args.linux_dir / "version.json").read_text())
        require(info == release, f"Linux: expected {release}, got {info}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tag", help="Reject any other stable release tag, including build-N")
    parser.add_argument("--ios-app", type=Path)
    parser.add_argument("--mac-app", type=Path)
    parser.add_argument("--android-badging", type=Path, help="File containing aapt2 dump badging output")
    parser.add_argument("--linux-dir", type=Path)
    output = parser.add_mutually_exclusive_group()
    output.add_argument("--field", choices=("version", "build", "tag"))
    output.add_argument("--json", action="store_true")
    args = parser.parse_args()
    release = source_release()
    if args.tag is not None:
        require(args.tag == release["tag"], f"Expected stable tag {release['tag']}")
    check_products(args, release)
    if args.field:
        print(release[args.field])
    elif args.json:
        print(json.dumps(release, sort_keys=True))
    else:
        print("Teum {version} ({build}), stable tag {tag}: release contract passed".format(**release))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, plistlib.InvalidFileException, ElementTree.ParseError) as error:
        sys.exit(f"Release contract error: {error}")
