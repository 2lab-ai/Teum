#!/usr/bin/env python3
"""Small read-only tests for tools/release-contract.py."""

import json
from pathlib import Path
import plistlib
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
CHECK = ROOT / "tools/release-contract.py"


def run(*args, expected=0):
    result = subprocess.run(["python3", str(CHECK), *map(str, args)], cwd=ROOT,
                            text=True, capture_output=True)
    assert result.returncode == expected, result.stderr or result.stdout
    return result.stdout.strip()


def main():
    assert run("--field", "version") == "1.0.1"
    assert run("--field", "build") == "17"
    assert run("--field", "tag") == "v1.0.1"
    assert "release contract passed" in run("--tag", "v1.0.1")
    run("--tag", "v1.0.0", expected=1)

    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        ios = root / "Mono.app"
        widget = ios / "PlugIns/WidgetExtension.appex"
        mac = root / "Teum.app/Contents"
        linux = root / "Teum-linux-x86_64"
        widget.mkdir(parents=True)
        mac.mkdir(parents=True)
        linux.mkdir()
        app_info = {"CFBundleIdentifier": "study.labforadvanced.Mono",
                    "CFBundleShortVersionString": "1.0.1", "CFBundleVersion": "17"}
        widget_info = {"CFBundleIdentifier": "study.labforadvanced.Mono.Widget",
                       "CFBundleShortVersionString": "1.0.1", "CFBundleVersion": "17"}
        mac_info = {"CFBundleIdentifier": "ai.twolab.teum.desktop",
                    "CFBundleShortVersionString": "1.0.1", "CFBundleVersion": "17"}
        for path, info in ((ios / "Info.plist", app_info),
                           (widget / "Info.plist", widget_info),
                           (mac / "Info.plist", mac_info)):
            path.write_bytes(plistlib.dumps(info))
        (root / "badging.txt").write_text(
            "package: name='ai.twolab.teum' versionCode='17' versionName='1.0.1'\n")
        (linux / "version.json").write_text(json.dumps({"version": "1.0.1", "build": "17", "tag": "v1.0.1"}))
        assert "release contract passed" in run(
            "--ios-app", ios, "--mac-app", root / "Teum.app",
            "--android-badging", root / "badging.txt", "--linux-dir", linux)

    print("release contract tests passed")


if __name__ == "__main__":
    main()
