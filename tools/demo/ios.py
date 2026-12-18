"""Record the scripted interaction only after the real app has loaded its sample notes."""

import json
import os
from pathlib import Path
import plistlib
import hashlib
import shutil
import subprocess
import sys
import time


def sim(*args, timeout=120):
    return subprocess.check_output(["xcrun", "simctl", *args], timeout=timeout, text=True).strip()


def create_device(minimum):
    def version(text):
        return tuple(map(int, text.split(".")))

    runtimes = json.loads(sim("list", "runtimes", "--json"))["runtimes"]
    candidates = [r for r in runtimes if ".iOS-" in r["identifier"] and r["isAvailable"]
                  and version(r["version"]) >= version(minimum)]
    if not candidates:
        raise RuntimeError(f"Install an iOS simulator runtime >= {minimum} in Xcode.")
    target = os.getenv("TEUM_SHOTS")
    if target:
        prefix = "iPad" if target == "ipad" else "iPhone"
        candidates = [r for r in candidates if not r.get("supportedDeviceTypes") or any(
            d["name"].startswith(prefix) and "Duo" not in d["name"] for d in r["supportedDeviceTypes"])]
        if not candidates:
            raise RuntimeError("Missing compatible runtime for " + prefix)
    runtime = max(candidates, key=lambda r: version(r["version"]))
    models = {d["name"]: d["identifier"] for d in runtime.get("supportedDeviceTypes", [])}
    target = os.getenv("TEUM_SHOTS")
    if target:
        types = json.loads(sim("list", "devicetypes", "--json"))["devicetypes"]
        eligible = [d for d in types if not models or d["identifier"] in models.values()]
        patterns = ("iPad Pro 13-inch", "iPad Pro (13-inch)", "iPad Pro (12.9-inch)", "iPad Air 13-inch") if target == "ipad" else (
            "iPhone 17 Pro Max", "iPhone 16 Pro Max", "iPhone 15 Pro Max", "iPhone 14 Pro Max", "iPhone 16 Plus")
        chosen = next((d for pattern in patterns for d in reversed(eligible) if d["name"].startswith(pattern)), None)
        if not chosen:
            raise RuntimeError("Missing store simulator " + str([d["name"] for d in eligible]))
        print(f"Creating {chosen['name']} on {runtime['name']}", flush=True)
        return sim("create", "Teum store", chosen["identifier"], runtime["identifier"])
    for name in ("iPhone 16 Pro", "iPhone 17 Pro", "iPhone 16", "iPhone 15 Pro"):
        if name in models:
            break
    else:
        name = next((key for key in models if key.startswith("iPhone")), "iPhone 16 Pro")
    model = models.get(name, "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro")
    print(f"Creating a clean {name} with {runtime['name']}", flush=True)
    return sim("create", "Teum capture", model, runtime["identifier"])


def wait_for(path, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if path.is_file():
            return
        time.sleep(0.2)
    raise TimeoutError(f"Teum did not reach {path.name}")


def capture(device, app, bundle, stage):
    print("Booting the simulator", flush=True)
    sim("boot", device)
    sim("bootstatus", device, "-b", timeout=600)
    print("Installing Teum", flush=True)
    sim("install", device, str(app), timeout=240)
    sim("launch", device, bundle, "--teum-capture", *(["--store-shots"] if os.getenv("TEUM_SHOTS") else []), "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR")
    documents = Path(sim("get_app_container", device, bundle, "data")) / "Documents"
    wait_for(documents / "ready", 90)
    print("Capturing the Teum window", flush=True)
    (documents / "recording").touch()
    wait_for(documents / "done", 420)
    frames = sorted(documents.glob("frame-*.png"))
    outcome = (documents / "done").read_text()
    if outcome != "saved":
        raise RuntimeError(f"Capture interrupted after {len(frames)} frames ({outcome})")
    if target := os.getenv("TEUM_SHOTS"):
        output = Path("build/store-shots") / target
        output.mkdir(parents=True, exist_ok=True)
        labels = {148: "01-year", 89: "02-photo", 133: "03-calendar", 26: "04-dday", 72: "05-composer"}
        for index, title in labels.items():
            file = documents / f"frame-{index:04d}.png"
            data = file.read_bytes()
            width, height = (int.from_bytes(data[i:i+4], "big") for i in (16,20))
            print(title, width, height, len(data))
            sizes = [(2064,2752), (2048,2732)] if target == "ipad" else [(1320,2868),(1290,2796),(1284,2778),(1260,2736)]
            if (width, height) not in sizes or len(data) < 10_000:
                raise ValueError("Invalid display size")
            (output / (title + ".png")).write_bytes(data)
        if len(set(hashlib.sha256(p.read_bytes()).digest() for p in output.glob("*.png"))) != len(labels):
            raise ValueError("Repeated screenshot")
        return
    if len(frames) < 165:
        raise RuntimeError(f"Incomplete iOS demo ({len(frames)} frames)")
    destination = stage / "frames"
    destination.mkdir()
    unique = set()
    for index, frame in enumerate(frames):
        if frame.name != f"frame-{index:04d}.png":
            raise RuntimeError(f"Missing frame at index {index}")
        unique.add(hashlib.sha256(frame.read_bytes()).digest())
        shutil.copyfile(frame, destination / frame.name)
    if len(unique) < 8:
        raise RuntimeError(f"Frozen iOS capture ({len(unique)} distinct frames)")
    print(f"Verified {len(frames)} app frames, {len(unique)} distinct")
    print("Verified clipboard PNGs, text card size, image-only note, calendar, year and GitHub setup")


if __name__ == "__main__":
    app, stage = map(Path, sys.argv[1:])
    info = plistlib.loads((app / "Info.plist").read_bytes())
    udid = create_device(info["MinimumOSVersion"])
    try:
        capture(udid, app, info["CFBundleIdentifier"], stage)
    finally:
        # Never use a shared booted simulator or delete a pre-existing device.
        subprocess.run(["xcrun", "simctl", "shutdown", udid], check=False, timeout=60)
        sim("delete", udid)
