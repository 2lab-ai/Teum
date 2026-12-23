"""Native microphone and playback. GStreamer is loaded only when requested."""

from pathlib import Path
from uuid import uuid4
import os
import re
import wave

import gi
from gi.repository import GLib


def failure(reason):
    return {"ok": False, "error": reason}


RATE = 24000
NAME = re.compile(r"[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}"
                  r"\.(?:wav|m4a|mp3|aac|caf|ogg|opus|webm|mp4|flac|3gp|amr|oga|aiff|m4b)")


def playable(folder, name):
    if not isinstance(name, str) or not NAME.fullmatch(name):
        return None
    path = folder / name
    return path if path.is_file() and not path.is_symlink() else None


def restore(path, folder):
    """Put a cut-off take into the attachments, with the length its samples really have.

    wavenc writes the lengths into the header only at the end, so a killed recorder leaves zeros there.
    The original stays in the capture folder until a note owns the take."""
    part = path.with_suffix(".part")
    try:
        data = path.read_bytes()
        start = data.find(b"data", 12) if data[:4] == b"RIFF" else -1
        samples = data[start + 8:] if start > 0 else b""
        samples = samples[:len(samples) // 2 * 2]
        duration = len(samples) / 2 / RATE
        if not samples or not NAME.fullmatch(path.name):
            path.unlink(missing_ok=True)
            return None
        # The take began this long before its last write.
        date = int((path.stat().st_mtime - duration) * 1000)
        with wave.open(str(part), "wb") as fixed:
            fixed.setnchannels(1)
            fixed.setsampwidth(2)
            fixed.setframerate(RATE)
            fixed.writeframes(samples)
        part.replace(folder / path.name)
        return {"name": path.name, "duration": duration, "date": date}
    except (OSError, wave.Error) as error:
        part.unlink(missing_ok=True)
        raise OSError("take not restored") from error


class Audio:
    def __init__(self, home):
        self.folder = Path(home) / "attachments"
        if Path(home).is_symlink() or self.folder.is_symlink():
            raise OSError("Invalid data path")
        self.unsaved = self.broken = None
        self.folder.mkdir(mode=0o700, parents=True, exist_ok=True)
        # A take stays here until it is complete. Whatever is left at the next start was cut off.
        self.capture = Path(home) / "capture"
        if self.capture.is_symlink():
            raise OSError("Invalid data path")
        self.capture.mkdir(mode=0o700, exist_ok=True)
        self.pipeline = self.bus = self.path = self.timer = self.pending = None
        self.mode = None

    @property
    def busy(self):
        return self.mode in ("starting", "recording", "saving")

    def _clear(self, discard=False):
        if self.timer is not None:
            GLib.source_remove(self.timer)
            self.timer = None
        if self.bus is not None:
            self.bus.remove_signal_watch()
            self.bus = None
        if self.pipeline is not None:
            self.pipeline.set_state(self.gst.State.NULL)
            self.pipeline = None
        if discard and self.path is not None:
            self.path.unlink(missing_ok=True)
        self.mode = self.path = None

    def _complete(self, value):
        callback, self.pending = self.pending, None
        if callback:
            callback(value)

    def cancel(self):
        self._clear(discard=True)
        self._complete(failure("녹음을 취소했어요."))

    def _cut_off(self):
        """The take ended by itself. Whatever it recorded stays, now or at the next start."""
        path = self.path
        self._clear()
        try:
            self.broken = restore(path, self.folder)
        except OSError:
            self.broken = None

    def _timeout(self):
        self.timer = None
        if self.mode == "saving":
            self._cut_off()
            self._complete(self._publish_broken())
            return False
        self._clear(discard=True)
        self._complete(failure("녹음 장치가 응답하지 않아요."))
        return False

    def _message(self, bus, message):
        if bus != self.bus:
            return
        gst = self.gst
        if self.mode in ("recording", "saving") and (message.type == gst.MessageType.ERROR or
                                                     message.type == gst.MessageType.EOS and self.mode == "recording"):
            # An unplugged microphone ends the take. What it recorded stays.
            stopping = self.mode == "saving"
            self._cut_off()
            if stopping:
                self._complete(self._publish_broken())
        elif message.type == gst.MessageType.ERROR:
            self._clear(discard=True)
            self._complete(failure("오디오 장치와 GStreamer 플러그인을 확인해 주세요."))
        elif message.type == gst.MessageType.STATE_CHANGED and message.src == self.pipeline:
            if self.mode == "starting" and message.parse_state_changed()[1] == gst.State.PLAYING:
                self.mode = "recording"
                GLib.source_remove(self.timer)
                self.timer = None
                self._complete({"ok": True})
        elif message.type == gst.MessageType.EOS:
            # wavenc patches the WAV header on EOS. Only publish a file after that.
            if self.mode != "saving":
                self._clear(discard=True)
                self._complete(failure("녹음이 중단됐어요."))
                return
            path = self.path
            self._clear()
            try:
                with wave.open(str(path), "rb") as audio:
                    duration = audio.getnframes() / audio.getframerate()
                if duration <= 0:
                    raise wave.Error("empty recording")
                # Both names lead to one file until the note is saved.
                saved = self.folder / path.name
                os.link(path, saved)
                self.unsaved = saved
                self._complete({"ok": True, "name": path.name, "duration": duration})
            except (OSError, EOFError, wave.Error, ZeroDivisionError):
                self._complete(failure("녹음 파일을 저장하지 못했어요. Teum을 다시 켜면 되살려 볼게요."))

    def _publish_broken(self):
        take, self.broken = self.broken, None
        if not take:
            return failure("녹음이 중단됐어요. 입력 장치를 확인하세요.")
        self.unsaved = self.folder / take["name"]
        return {"ok": True, "interrupted": True, "name": take["name"], "duration": take["duration"]}

    def handle(self, request, complete):
        action = request.get("action")
        name = request.get("name")
        if action == "recover":
            if self.busy:
                return complete({"ok": True, "recordings": []})
            files = sorted(self.capture.glob("*.wav"), key=lambda path: path.stat().st_mtime)
            takes, failed = [], 0
            for path in files:
                try:
                    takes.append(restore(path, self.folder))
                except OSError:
                    failed += 1
            return complete({"ok": True, "recordings": [take for take in takes if take], "failed": failed})
        if action == "commit":
            if isinstance(name, str) and NAME.fullmatch(name):
                (self.capture / name).unlink(missing_ok=True)
            if self.unsaved and self.unsaved.name == name:
                self.unsaved = None
            return complete({"ok": True})
        if action == "stopPlayback":
            if self.mode == "playing":
                self._clear()
            return complete({"ok": True})
        if action == "cancel":
            if name is not None:
                if self.busy or not self.unsaved or self.unsaved.name != name:
                    return complete(failure("작성 중인 녹음만 버릴 수 있어요."))
                self._clear()
                try:
                    self.unsaved.unlink()
                    (self.capture / name).unlink(missing_ok=True)
                    self.unsaved = None
                except OSError:
                    return complete(failure("녹음을 지우지 못했어요."))
            else:
                self.cancel()
            return complete({"ok": True})
        if action == "stop":
            if self.broken:
                return complete(self._publish_broken())
            if self.mode != "recording":
                return complete(failure("녹음 중이 아니에요."))
            self.mode, self.pending = "saving", complete
            self.timer = GLib.timeout_add_seconds(8, self._timeout)
            if not self.pipeline.send_event(self.gst.Event.new_eos()):
                self._cut_off()
                self._complete(self._publish_broken())
            return
        if self.busy:
            return complete(failure("이미 녹음 중이에요."))
        try:
            gi.require_version("Gst", "1.0")
            from gi.repository import Gst
            Gst.init(None)
            self.gst = Gst
            self._clear()
            if action == "start":
                self.broken = None
                self.path = self.capture / (str(uuid4()).upper() + ".wav")
                self.pipeline = Gst.parse_launch(
                    "autoaudiosrc ! audioconvert ! audioresample ! "
                    "audio/x-raw,format=S16LE,rate=%d,channels=1 ! wavenc ! filesink name=output" % RATE
                )
                self.pipeline.get_by_name("output").set_property("location", str(self.path))
                self.mode, self.pending = "starting", complete
                self.timer = GLib.timeout_add_seconds(8, self._timeout)
            elif action == "play":
                source = playable(self.folder, request.get("name"))
                if not source:
                    return complete(failure("재생할 녹음을 찾을 수 없어요."))
                self.pipeline = Gst.ElementFactory.make("playbin")
                self.pipeline.set_property("video-sink", Gst.ElementFactory.make("fakesink"))
                self.pipeline.set_property("uri", source.as_uri())
                self.mode = "playing"
            else:
                return complete(failure("지원하지 않는 동작이에요."))
            self.bus = self.pipeline.get_bus()
            self.bus.add_signal_watch()
            self.bus.connect("message", self._message)
            if self.pipeline.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
                raise RuntimeError("audio device unavailable")
            if action == "play":
                complete({"ok": True})
        except (ImportError, ValueError, RuntimeError, AttributeError, OSError, GLib.Error):
            self._clear(discard=True)
            self.pending = None
            complete(failure("오디오 장치와 GStreamer 설치를 확인해 주세요."))


def transcribe(folder, name):
    """Use only an installed Vosk model. Path-based loading never fetches a model."""
    import json
    path = playable(folder, name)
    if not path:
        return failure("녹음을 찾을 수 없어요.")
    model = Path(os.environ.get("TEUM_VOSK_MODEL", folder.parent / "vosk-ko"))
    if not model.is_absolute() or not (model / "am" / "final.mdl").is_file():
        return failure("오프라인 전사에는 한국어 Vosk 모델이 필요해요. Linux 실행 안내를 확인하세요.")
    try:
        from vosk import Model, KaldiRecognizer
    except (ImportError, OSError):
        return failure("이 기기에 Python vosk 패키지가 필요해요.")
    try:
        with wave.open(str(path), "rb") as stream:
            if stream.getnchannels() != 1 or stream.getsampwidth() != 2:
                return failure("모노 PCM 녹음만 전사할 수 있어요.")
            recognizer = KaldiRecognizer(Model(str(model)), stream.getframerate())
            parts = []
            while samples := stream.readframes(8000):
                if recognizer.AcceptWaveform(samples):
                    parts.append(json.loads(recognizer.Result())["text"])
            parts.append(json.loads(recognizer.FinalResult())["text"])
            text = " ".join(filter(None, parts)).strip()
            if not text:
                return failure("인식된 말이 없어요.")
            return {"ok": True, "text": text}
    except (wave.Error, EOFError):
        return failure("이 기기에서 녹음한 WAV만 전사할 수 있어요.")
    except Exception:
        return failure("기기에서 전사하지 못했어요. 녹음과 Vosk 모델을 확인하세요.")
