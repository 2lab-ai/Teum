"""Capture the real packaged Teum GTK host in a temporary X11 display."""
import json, os, runpy, sys, time, traceback
from pathlib import Path
import gi, cairo
gi.require_version('Gtk','3.0')
gi.require_version('Gdk','3.0')
gi.require_version('WebKit2','4.1')
gi.require_foreign('cairo')
from gi.repository import GLib, Gtk, Gdk, WebKit2

app = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(app.parent))
host = runpy.run_path(str(app), run_name="TeumDesktopHost")
driver = Path(__file__).with_name('scenario.js').read_text()
out = Path(os.environ['TEUM_FRAMES'])
start = time.monotonic()
def clock():
    return round((time.monotonic()-start)*1000)

class Capture(host["Teum"]):
    __gtype_name__ = "TeumProductCapture"
    complete = active = False
    waits = frame = 0
    def do_activate(self):
        super().do_activate()
        self.web.connect('load-changed', self.loaded)
        self.web.connect('web-process-terminated', self.terminated)
        print("GTK activated", Gtk.get_major_version(), Gtk.get_minor_version(), "WebKitGTK", WebKit2.get_major_version(),WebKit2.get_minor_version(), "GDK scale", self.web.get_scale_factor(), flush=True)

    def terminated(self, _web, reason):
        print("WebKit exited", reason, flush=True)
        self.quit()

    def loaded(self, web, event):
        if event == WebKit2.LoadEvent.FINISHED and web.get_uri() == host['PAGE'] and not self.active:
            self.active = True
            print('Page loaded',flush=True)
            web.evaluate_javascript(driver,-1,None,None,None,self.process,None)

    def step(self):
        self.web.evaluate_javascript("window.recordTeumStep()", -1,None,None,None,self.process,None)
        return False

    def process(self, web, result, *_):
        try:
            action = web.evaluate_javascript_finish(result).to_string()
            if action == "done":
                self.complete = True
                self.quit()
            elif action in ('ready','wait') and self.waits < 250:
                self.waits += 1
                GLib.timeout_add(300 if self.waits in (2,3) else 75,self.step)
            else:
                self.waits = 0
                self.info = json.loads(action)
                if self.info['frame'] != self.frame:
                    raise ValueError('Out-of-order frame')
                self.info['wall_ms'] = clock()
                GLib.timeout_add(28,self.snapshot)
        except Exception:
            print('Failure at frame', self.frame, flush=True)
            traceback.print_exc()
            self.quit()

    def snapshot(self):
        self.web.get_snapshot(WebKit2.SnapshotRegion.VISIBLE, WebKit2.SnapshotOptions.TRANSPARENT_BACKGROUND,
                              None, self.save, None)
        return False

    def save(self, web, result, *_):
        try:
            surface = web.get_snapshot_finish(result)
            target = out / f'{self.frame:04d}.png'
            self.info['snapshot_ms'] = clock()
            expected = tuple(n*int(os.environ["GDK_SCALE"]) for n in self.info['viewport'])
            size = (surface.get_width(),surface.get_height())
            if size == expected:
                self.info['source'] = 'WebKitGTK.get_snapshot'
                surface.write_to_png(str(target))
            else:
                # GDK may expose physical pixels where a WebKit build exposes only logical pixels.
                pix = Gdk.pixbuf_get_from_window(web.get_window(),0,0,*self.info['viewport'])
                physical = (pix.get_width(),pix.get_height())
                if physical != expected:
                    raise ValueError(f'Expected device pixels {expected}, got WebKit {size} / GDK {physical}')
                self.info['source'] = 'GDK.native_window'
                pix.savev(str(target),'png',[],[])
                size = physical
            self.info['pixels'] = size
            self.info['saved_ms'] = clock()
            with (out.parent/'markers.jsonl').open('a') as m:
                print(json.dumps(self.info,ensure_ascii=False),file=m)
            if self.info['mark']:
                print('Captured',self.frame,self.info['mark'],size,self.info['source'],flush=True)
            self.frame += 1
            GLib.timeout_add(max(1,80-clock()+self.info['wall_ms']),self.step)
        except Exception:
            print('Failure saving frame', self.frame, flush=True)
            traceback.print_exc()
            self.quit()

capture = Capture()
code = capture.run([str(app)])
sys.exit(code if capture.complete else 1)
