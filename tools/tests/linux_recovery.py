#!/usr/bin/env python3
"""Kill the packaged Linux app while it records, start it again, and check that the take comes back and says so.

The app, its engine, WebKitGTK and GStreamer are real. Only the microphone is a tone on a virtual sound device.
Usage: linux_recovery.py path/to/Teum [screenshot.png]      Needs an X display, a session bus and PulseAudio."""
import array
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import wave

RECORD_SECONDS = 6
LOOK = """(() => {
  try {
    if (%s && !window.testStarted && !document.getElementById('compact').hidden) {
      window.testStarted = true;
      document.querySelector('#compact .voice').click();
    }
    const toast = document.getElementById('toast'), seen = toast.getBoundingClientRect();
    return JSON.stringify({recording, notes: state.notes, open: !document.getElementById('panel').hidden,
      toast: seen.width && seen.top >= 0 && seen.bottom <= innerHeight ? toast.textContent : ''});
  } catch (error) { return JSON.stringify({error: String(error)}); }
})()"""


def drive(app, record, out, picture):
    """Runs inside the app's process. Press Record if asked, and keep writing down what the page shows."""
    import runpy
    import gi
    gi.require_version("Gtk", "3.0")
    gi.require_version("WebKit2", "4.1")
    from gi.repository import GLib, WebKit2
    sys.path.insert(0, str(Path(app).parent))
    host = runpy.run_path(app, run_name="TeumDesktopHost")

    class Driven(host["Teum"]):
        __gtype_name__ = "TeumRecoveryTest"

        def do_activate(self):
            super().do_activate()
            GLib.timeout_add(200, self.look)

        def look(self):
            if self.web.get_uri() == host["PAGE"] and not self.web.is_loading():
                self.web.evaluate_javascript(LOOK % ("true" if record else "false"), -1, None, None, None, self.seen, None)
            return True

        def seen(self, web, result, *_):
            part = Path(out + ".part")
            part.write_text(web.evaluate_javascript_finish(result).to_string())
            part.replace(out)
            if picture and Path(out + ".picture").exists():
                Path(out + ".picture").unlink()
                web.get_snapshot(WebKit2.SnapshotRegion.VISIBLE, WebKit2.SnapshotOptions.NONE, None,
                                 lambda view, done, *_: view.get_snapshot_finish(done).write_to_png(picture), None)

    Driven().run([app])


def start(app, home, record, picture=""):
    out = Path(home) / ("record.json" if record else "look.json")
    out.unlink(missing_ok=True)
    process = subprocess.Popen([sys.executable, __file__, "--drive", app, str(int(record)), str(out), picture],
                               env={**os.environ, "TEUM_HOME": str(Path(home) / "data")})
    return process, out


def wait(process, out, ready, seconds=60):
    seen = None
    for _ in range(seconds * 5):
        assert process.poll() is None, f"The app ended by itself: {process.returncode}"
        if out.exists():
            seen = json.loads(out.read_text())
            if ready(seen):
                return seen
        time.sleep(0.2)
    raise AssertionError(f"Not reached in {seconds} s. Last seen: {seen}")


def kill(process):
    process.send_signal(signal.SIGKILL)
    process.wait(10)


def main(app, picture=""):
    app = str(Path(app).resolve())
    with tempfile.TemporaryDirectory() as home:
        data = Path(home) / "data"
        data.mkdir(mode=0o700)
        process, out = start(app, home, record=True)
        wait(process, out, lambda page: page.get("recording") == "active")
        time.sleep(RECORD_SECONDS)
        kill(process)
        cut = list((data / "capture").glob("*.wav"))
        assert len(cut) == 1 and not list((data / "attachments").iterdir()), "The take is not in the capture folder"
        name = cut[0].name

        process, out = start(app, home, record=False, picture=picture)
        wait(process, out, lambda page: "되살렸어요" in page.get("toast", ""))
        time.sleep(5)  # Ordinary messages are gone after 3.6 s.
        page = wait(process, out, lambda page: "notes" in page, 5)
        assert page["open"] and "녹음 1개를 되살렸어요" in page["toast"], page
        if picture:
            Path(str(out) + ".picture").touch()
            for _ in range(50):
                if Path(picture).exists():
                    break
                time.sleep(0.2)
            time.sleep(1)
        kill(process)
        assert [note["audio"] for note in page["notes"]] == [name], page["notes"]
        assert not list((data / "capture").iterdir()), "The copy is still there after the note was saved"
        with wave.open(str(data / "attachments" / name)) as take:
            seconds = take.getnframes() / take.getframerate()
            peak = max(map(abs, array.array("h", take.readframes(take.getnframes()))))
        assert RECORD_SECONDS - 2 < seconds < RECORD_SECONDS + 4, seconds
        assert peak > 1000, f"The take is silent: {peak}"

        process, out = start(app, home, record=False)
        page = wait(process, out, lambda page: page.get("notes"))
        time.sleep(3)
        page = wait(process, out, lambda page: "notes" in page, 5)
        kill(process)
        assert len(page["notes"]) == 1 and not page["toast"] and not page["open"], page
    print(f"Linux app: killed after {RECORD_SECONDS} s of recording, {seconds:.1f} s came back once, peak {peak}, and the page says so")


if sys.argv[1] == "--drive":
    drive(sys.argv[2], sys.argv[3] == "1", sys.argv[4], sys.argv[5])
else:
    main(*sys.argv[1:])
