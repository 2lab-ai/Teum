#!/usr/bin/env python3
"""Check the single Teum 1.0 release contract across source and packaging tools.

This is intentionally read-only. It catches a version/build drift before a
platform build or a release workflow can publish mixed products.
"""

from pathlib import Path
import plistlib
import re
import sys
from xml.etree import ElementTree


ROOT = Path(__file__).resolve().parents[1]
VERSION = "1.0"
BUILD = "10"
ANDROID_PACKAGE = "ai.twolab.teum"


def require(condition: bool, message: str) -> None:
    if not condition:
        raise SystemExit(message)


def text(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


def check_ios() -> None:
    project = text("ios/Teum.xcodeproj/project.pbxproj")
    builds = re.findall(r"^\s*CURRENT_PROJECT_VERSION\s*=\s*([^;]+);", project, re.MULTILINE)
    versions = re.findall(r"^\s*MARKETING_VERSION\s*=\s*([^;]+);", project, re.MULTILINE)
    require(builds and versions, "iOS project has no version settings")
    require(all(value.strip() == BUILD for value in builds) and
            all(value.strip() == VERSION for value in versions),
            f"iOS version drift: expected {VERSION} ({BUILD}), found builds={builds}, versions={versions}")
    require(len(builds) == 8 and len(versions) == 8,
            f"Expected eight iOS target/config version pairs, found builds={len(builds)}, versions={len(versions)}")


def check_android() -> None:
    manifest = ElementTree.parse(ROOT / "android/AndroidManifest.xml").getroot()
    android = "http://schemas.android.com/apk/res/android"
    require(manifest.get("package") == ANDROID_PACKAGE, "Android package ID drift")
    require(manifest.get(f"{{{android}}}versionCode") == BUILD and
            manifest.get(f"{{{android}}}versionName") == VERSION,
            "Android version drift")


def check_macos() -> None:
    info = plistlib.loads((ROOT / "desktop/mac/Info.plist").read_bytes())
    require(info.get("CFBundleShortVersionString") == VERSION and
            info.get("CFBundleVersion") == BUILD,
            "macOS version drift")


def check_tools_and_docs() -> None:
    checks = {
        "tools/verify-packages.sh": [f"= {VERSION}", f"= {BUILD}",
                                     f"versionCode='{BUILD}' versionName='{VERSION}'"],
        "tools/android-play.sh": [f"TEUM_VERSION_CODE:-{BUILD}", f"TEUM_VERSION_NAME:-{VERSION}"],
        "store/README.md": [f"버전 코드는 {BUILD}이다", f"TEUM_VERSION={VERSION} TEUM_BUILD={BUILD}"],
        "README.md": [f"# Teum {VERSION} ·"],
        ".github/workflows/release.yml": ["TAG: build-${{ github.run_number }}"],
    }
    for path, needles in checks.items():
        body = text(path)
        for needle in needles:
            require(needle in body, f"Release contract text missing from {path}: {needle}")


def main() -> None:
    check_ios()
    check_android()
    check_macos()
    check_tools_and_docs()
    print(f"Teum release contract passed: {VERSION} ({BUILD}), package {ANDROID_PACKAGE}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, ElementTree.ParseError) as error:
        print(f"Release contract error: {error}", file=sys.stderr)
        raise SystemExit(1)
