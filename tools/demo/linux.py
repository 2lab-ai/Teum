"""Capture only WebKit's rendered surface from Teum's GTK host on a temporary X display."""
import os
from pathlib import Path
import runpy
import sys
import traceback

import cairo
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("WebKit2", "4.1")
gi.require_foreign("cairo")
from gi.repository import GLib, WebKit2

app = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(app.parent))
# PyGObject builds GType names from the module. runpy's default "<run_path>"
# contains invalid GType characters. Never run as __main__ (launches a second app).
host = runpy.run_path(str(app), run_name="TeumDesktopHost")
driver = Path(os.environ["TEUM_DRIVER"]).read_text()
folder = Path(os.environ["TEUM_FRAMES"])


class Capture(host["Teum"]):
    __gtype_name__ = "TeumDemoCapture"
    frame = 0
    waits = 0
    complete = False

    def do_activate(self):
        super().do_activate()
        self.web.connect("load-changed", self.loaded)

    def loaded(self, web, event):
        if event == WebKit2.LoadEvent.FINISHED and web.get_uri() == host["PAGE"]:
            web.evaluate_javascript(driver, -1, None, None, None, self.process, None)

    def step(self):
        self.web.evaluate_javascript("window.recordTeumStep()", -1, None, None,
                                     None, self.process, None)
        return False

    def process(self, web, result, *_):
        try:
            action = web.evaluate_javascript_finish(result).to_string()
            if action == "done":
                self.complete = True
                self.quit()
            elif action == "capture":
                self.waits = 0
                GLib.timeout_add(25, self.snapshot)
            elif action in ("ready", "wait") and self.waits < 120:
                self.waits += 1
                GLib.timeout_add(70, self.step)
            else:
                raise RuntimeError(f"Unexpected action {action} at frame {self.frame}")
        except Exception:
            print(f"WebKit capture failed at frame {self.frame}", file=sys.stderr)
            traceback.print_exc()
            self.quit()

    def snapshot(self):
        self.web.get_snapshot(WebKit2.SnapshotRegion.VISIBLE,
                              WebKit2.SnapshotOptions.TRANSPARENT_BACKGROUND,
                              None, self.save_frame, None)
        return False

    def save_frame(self, web, result, *_):
        try:
            surface = web.get_snapshot_finish(result)
            canvas = cairo.ImageSurface(cairo.FORMAT_RGB24, 768, 512)
            context = cairo.Context(canvas)
            context.set_source_rgb(0.90, 0.925, 0.95)
            context.paint()
            context.set_source_surface(surface, (768 - surface.get_width()) // 2, 0)
            context.paint()
            canvas.write_to_png(str(folder / f"{self.frame:04d}.png"))
            self.frame += 1
            GLib.timeout_add(70, self.step)
        except Exception:
            print(f"WebKit capture failed at frame {self.frame}", file=sys.stderr)
            traceback.print_exc()
            self.quit()


capture = Capture()
code = capture.run([str(app)])
sys.exit(code if capture.complete else 1)
