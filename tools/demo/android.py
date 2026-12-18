#!/usr/bin/env python3
"""Record a fresh Android emulator running the shipped APK. Requires adb and FFmpeg."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import subprocess
import threading
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PACKAGE = "ai.twolab.teum"
OUTPUT = ROOT / "build/demos/android.mp4"
NOTE = "A walk by the river"


def adb(*args, timeout=30):
    return subprocess.check_output(["adb", *args], timeout=timeout)


def shell(*args):
    return adb("shell", *args).decode().strip()


def find(nodes, label):
    """Match visible app controls by their native label, never a fixed device position."""
    for node in nodes.iter("node"):
        if node.get("package") != PACKAGE:
            continue
        if label not in (node.get("text"), node.get("content-desc")):
            continue
        x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", node.attrib["bounds"]))
        if x2 > x1 and y2 > y1:
            return str((x1 + x2) // 2), str((y1 + y2) // 2)
    return None


def wait_for(label, timeout=20):
    xml = "/data/local/tmp/teum-demo.xml"
    deadline = time.monotonic() + timeout
    reason = "no hierarchy"
    while time.monotonic() < deadline:
        time.sleep(0.35)
        # Never reuse coordinates from a previous window if the UI is still changing.
        try:
            shell("rm", "-f", xml)
            report = shell("uiautomator", "dump", xml)
            if "ERROR:" in report:
                reason = report[:180]
                continue
            tree = ET.fromstring(adb("exec-out", "cat", xml))
        except (subprocess.SubprocessError, ET.ParseError) as exc:
            reason = str(exc)
            continue
        if point := find(tree, label):
            return tree, point
        packages = sorted({node.get("package", "") for node in tree.iter("node")})
        reason = f"visible packages {packages}"
    raise RuntimeError(f"Teum did not show {label!r} within {timeout}s ({reason})")


def launch():
    # sys.boot_completed can precede user unlock and the first launcher frame.
    # Only retry before recording, never replay a partially completed note.
    for attempt in range(1, 4):
        try:
            shell("input", "keyevent", "KEYCODE_WAKEUP")
            shell("wm", "dismiss-keyguard")
            if shell("getprop", "sys.boot_completed") != "1":
                raise RuntimeError("Android is still starting")
            if attempt > 1:
                # Collapse a transient system overlay without accepting any dialog.
                shell("input", "keyevent", "KEYCODE_BACK")
                shell("input", "keyevent", "KEYCODE_HOME")
                time.sleep(1)
            result = shell("am", "start", "-W", "-S", "-n", PACKAGE + "/.MainActivity",
                           "--es", "route", "home")
            print(f"Teum launch {attempt}: {result}", flush=True)
            wait_for("빠른 메모", timeout=30)
            return
        except (subprocess.SubprocessError, RuntimeError) as exc:
            print(f"Teum startup attempt {attempt} failed: {exc}", flush=True)
            try:
                # No screenshots, UI text, account information or full system logs.
                for line in shell("dumpsys", "window").splitlines():
                    if any(key in line for key in ("mCurrentFocus=", "mFocusedApp=",
                                                  "mShowingLockscreen=", "mKeyguardShowing=")):
                        print(line.strip()[:200], flush=True)
            except subprocess.SubprocessError as error:
                print(f"Window diagnostics unavailable: {error}", flush=True)
            if attempt == 3:
                raise
            time.sleep(2 * attempt)


def tap(label):
    _, point = wait_for(label)
    print("Teum control:", label, flush=True)
    shell("input", "tap", *point)


def exercise():
    tap("빠른 메모")
    time.sleep(0.8)
    words = NOTE.split()
    for i, word in enumerate(words):
        shell("input", "text", ("%s" if i else "") + word)
        time.sleep(0.18)
    tap("전송")
    tree, point = wait_for("이미지 복사 및 공유")
    if not find(tree, NOTE):
        raise RuntimeError("The saved note did not match the typed text")
    shell("input", "tap", *point)
    tap("취소")  # Image copied locally. Do not open any social app.
    tap("달력")
    tap("연간")
    wait_for("연간 기록, 날짜 선택")
    tap("홈")
    wait_for("오늘 노트 1개")
    time.sleep(0.8)


def record(folder, stop):
    # Read the emulator display continuously. This also works on headless AVDs
    # without a working MediaCodec encoder. Keep the actual presentation times.
    frames = []
    while not stop.is_set():
        png = adb("exec-out", "screencap", "-p", timeout=12)
        if not png.startswith(b"\x89PNG\r\n\x1a\n"):
            raise RuntimeError("Failed to capture the Android display")
        name = f"{len(frames):05d}.png"
        (folder / name).write_bytes(png)
        frames.append((name, time.monotonic()))
    return frames


def encode(folder, frames, output):
    if len(frames) < 12 or frames[-1][1] - frames[0][1] < 5:
        raise RuntimeError("Incomplete Android recording")
    timeline = folder / "capture.ffconcat"
    with timeline.open("w") as stream:
        print("ffconcat version 1.0", file=stream)
        for (name, before), (_, after) in zip(frames, frames[1:]):
            print(f"file {name}\nduration {after - before:.6f}", file=stream)
        print(f"file {frames[-1][0]}", file=stream)
    subprocess.run([
        "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-f", "concat",
        "-i", str(timeline), "-an", "-vf", "fps=24,scale=720:-2:flags=lanczos",
        "-c:v", "libx264", "-crf", "18", "-pix_fmt", "yuv420p",
        "-movflags", "+faststart", str(output),
    ], check=True)
    print(f"Recorded {len(frames)} Android frames to {output}")


def main():
    apk = Path(os.environ.get("TEUM_APK", ROOT / "build/android/Teum-debug.apk"))
    if not apk.is_file():
        raise FileNotFoundError(apk)
    if not adb("get-serialno").strip().startswith(b"emulator-") or not any(
        shell("getprop", prop) == "1" for prop in ("ro.kernel.qemu", "ro.boot.qemu")
    ):
        raise RuntimeError("Only a disposable Android emulator may be recorded")
    if shell("pm", "list", "packages", PACKAGE):
        raise RuntimeError("Start a fresh AVD without existing Teum data")
    adb("install", "-g", str(apk), timeout=120)
    launch()
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    previous = shell("settings", "get", "system", "show_touches")
    try:
        shell("settings", "put", "system", "show_touches", "1")
        with TemporaryDirectory() as temp, ThreadPoolExecutor(1) as executor:
            stop = threading.Event()
            task = executor.submit(record, Path(temp), stop)
            try:
                exercise()
            finally:
                stop.set()
            encode(Path(temp), task.result(), OUTPUT)
    finally:
        if previous == "null":
            shell("settings", "delete", "system", "show_touches")
        else:
            shell("settings", "put", "system", "show_touches", previous)


if __name__ == "__main__":
    main()
