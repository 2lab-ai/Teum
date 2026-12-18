"""Record the scripted interaction only after the real app has loaded its sample notes."""

import json
from pathlib import Path
import plistlib
import signal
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
    runtime = max(candidates, key=lambda r: version(r["version"]))
    models = {d["name"]: d["identifier"] for d in runtime.get("supportedDeviceTypes", [])}
    for name in ("iPhone 16 Pro", "iPhone 17 Pro", "iPhone 16", "iPhone 15 Pro"):
        if name in models:
            break
    else:
        name = next((key for key in models if key.startswith("iPhone")), "iPhone 16 Pro")
    model = models.get(name, "com.apple.CoreSimulator.SimDeviceType.iPhone-16-Pro")
    print(f"Creating a clean {name} with {runtime['name']}", flush=True)
    return sim("create", "Teum capture", model, runtime["identifier"])


def wait_for(path, seconds, process=None):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        if process and process.poll() is not None:
            raise RuntimeError("Simulator recording exited early")
        if path.is_file():
            return
        time.sleep(0.2)
    raise TimeoutError(f"Teum did not reach {path.name}")


def capture(device, app, bundle, stage):
    sim("boot", device)
    sim("bootstatus", device, "-b", timeout=300)
    sim("install", device, str(app))
    sim("launch", device, bundle, "--teum-capture", "-AppleLanguages", "(ko)", "-AppleLocale", "ko_KR")
    documents = Path(sim("get_app_container", device, bundle, "data")) / "Documents"
    wait_for(documents / "ready", 90)
    movie = stage / "recording.mov"
    recorder = subprocess.Popen(["xcrun", "simctl", "io", device, "recordVideo", "--codec=h264", str(movie)])
    try:
        time.sleep(1.5)
        (documents / "recording").touch()
        wait_for(documents / "done", 60, recorder)
        if (documents / "done").read_text() != "saved":
            raise RuntimeError("Quick-note save verification failed")
    finally:
        if recorder.poll() is None:
            recorder.send_signal(signal.SIGINT)
        try:
            recorder.wait(30)
        except subprocess.TimeoutExpired:
            recorder.kill()
            recorder.wait()
            raise
    if not movie.is_file() or movie.stat().st_size < 25000:
        raise RuntimeError("No usable recording")
    print("Recorded the home screen, D-Day, new note, calendar and updated year grid")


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
