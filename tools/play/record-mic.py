#!/usr/bin/env python3
"""Record the Play foreground-service demonstration on a new disposable AVD."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import subprocess
import sys
import threading
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "tools/demo"))
import android as demo  # Reuse the live screen capture, encoding and app launch checks.

OUTPUT = ROOT / "build/store-shots/android/microphone.mp4"
PACKAGE = demo.PACKAGE
adb, shell = demo.adb, demo.shell


def snapshot():
    path = "/data/local/tmp/teum-play.xml"
    shell("rm", "-f", path)
    if "ERROR:" in shell("uiautomator", "dump", path):
        return []
    try:
        return list(ET.fromstring(adb("exec-out", "cat", path)).iter("node"))
    except (ET.ParseError, subprocess.SubprocessError):
        return []


def center(node):
    x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", node.attrib["bounds"]))
    return (str((x1 + x2) // 2), str((y1 + y2) // 2))


def tap_notification_stop():
    shell("cmd", "statusbar", "expand-notifications")
    time.sleep(1.5)
    expanded = False
    shown = False
    for _ in range(4):
        nodes = [n for n in snapshot() if n.get("package") in {"com.android.systemui", "android", PACKAGE}]
        title = next((n for n in nodes if "Teum 녹음 중" in n.get("text", "")), None)
        if title is None:
            time.sleep(1)
            continue
        shown = True
        stop = next((n for n in nodes if n.get("text", "").strip() == "중지하고 저장"
                     and n.get("package") != PACKAGE), None)
        if stop is not None:
            shell("input", "tap", *center(stop))
            print("Used Stop and save in the foreground notification", flush=True)
            break
        # The AVD may collapse a low-importance notification. Expand only this row.
        if not expanded:
            candidates = [n for n in nodes if "expand_button" in n.get("resource-id", "")]
            if candidates:
                y = int(center(title)[1])
                button = min(candidates, key=lambda n: abs(int(center(n)[1]) - y))
                if abs(int(center(button)[1]) - y) < 180:
                    shell("input", "tap", *center(button))
                    expanded = True
        time.sleep(1)
    if not shown:
        raise RuntimeError("The recording notification was not visible in the drawer")
    time.sleep(1)
    shell("cmd", "statusbar", "collapse")
    time.sleep(1)
    if "isForeground=true" in shell("dumpsys", "activity", "services", PACKAGE):
        # Some Android skins show the title but omit the action on a collapsed row.
        try:
            demo.tap("중지하고 저장")
        except RuntimeError:
            demo.wait_for("빠른 메모")


def verify_saved_audio():
    # While the playback counter animates, UIAutomator can never reach idle.
    # Verify the persisted card after a cold start and decode the AVD's own attachment.
    shell("am", "start", "-W", "-S", "-n", PACKAGE + "/.MainActivity", "--es", "route", "notes")
    demo.wait_for("이미지 복사 및 공유")
    for node in snapshot():
        if node.get("package") != PACKAGE:
            continue
        match = re.fullmatch(r"▶\s*녹음\s+(\d+):(\d{2})", node.get("text", ""))
        if match and int(match[1]) * 60 + int(match[2]) >= 3:
            files = shell("run-as", PACKAGE, "ls", "files/attachments").splitlines()
            name, = [n for n in files if re.fullmatch(r"recording_[a-zA-Z0-9_-]+\.m4a", n)]
            data = adb("exec-out", "run-as", PACKAGE, "cat", "files/attachments/" + name)
            duration = float(subprocess.check_output(
                ["ffprobe","-v","error","-show_entries","format=duration","-of","csv=p=0","-i","pipe:0"],
                input=data))
            if not duration >= 3:
                raise RuntimeError("Short microphone output")
            with TemporaryDirectory() as work:
                audio = Path(work) / name
                audio.write_bytes(data)
                subprocess.run(["ffmpeg","-v","error","-xerror","-i",str(audio),"-map","0:a:0","-f","null","-"],check=True)
            print(f"Verified {duration:.1f} seconds of saved audio after a cold launch", flush=True)
            return
    raise RuntimeError("No saved recording with a nonzero duration")


def exercise():
    demo.tap("바로 녹음")
    demo.wait_for("녹음 중")
    time.sleep(2)
    services = shell("dumpsys", "activity", "services", PACKAGE)
    if ".VoiceService" not in services or "isForeground=true" not in services:
        raise RuntimeError("VoiceService is not in the foreground")
    print("Verified live VoiceService foreground state", flush=True)
    tap_notification_stop()
    demo.wait_for("빠른 메모")
    time.sleep(1.5)
    demo.tap("노트")
    demo.wait_for("이미지 복사 및 공유")
    time.sleep(1.5)


def main():
    apk = Path(os.environ.get("TEUM_APK", ROOT / "build/android/Teum-debug.apk"))
    if not apk.is_file():
        raise FileNotFoundError(apk)
    if not adb("get-serialno").strip().startswith(b"emulator-") or not any(
        shell("getprop", prop) == "1" for prop in ("ro.kernel.qemu", "ro.boot.qemu")
    ) or shell("pm", "list", "packages", PACKAGE):
        raise RuntimeError("Use a new disposable AVD without Teum installed")
    adb("install", "-g", str(apk), timeout=120)
    demo.launch()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    previous = shell("settings", "get", "system", "show_touches")
    try:
        shell("settings", "put", "system", "show_touches", "1")
        with TemporaryDirectory() as temp, ThreadPoolExecutor(1) as executor:
            folder = Path(temp)
            stop = threading.Event()
            task = executor.submit(demo.record, folder, stop)
            try:
                exercise()
            finally:
                stop.set()
            frames = task.result()
            verify_saved_audio()
            movie = folder / OUTPUT.name
            demo.encode(folder, frames, movie)
            subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", str(movie), "-f", "null", "-"], check=True)
            OUTPUT.write_bytes(movie.read_bytes())
    finally:
        if previous == "null":
            shell("settings", "delete", "system", "show_touches")
        else:
            shell("settings", "put", "system", "show_touches", previous)


if __name__ == "__main__":
    main()
