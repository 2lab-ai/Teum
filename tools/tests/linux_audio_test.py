#!/usr/bin/env python3
"""A recorder that was killed or lost its microphone keeps what it recorded. Runs without GTK or GStreamer."""
import importlib.util, math, pathlib, struct, sys, tempfile, types, uuid, wave

gi = types.ModuleType("gi"); gi.require_version = lambda *_: None
repository = types.ModuleType("gi.repository")
repository.GLib = types.SimpleNamespace(source_remove=lambda _: None, Error=Exception)
gi.repository = repository; sys.modules.update({"gi": gi, "gi.repository": repository})
root = pathlib.Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("audio", root / "desktop/linux/audio.py")
audio = importlib.util.module_from_spec(spec); sys.dont_write_bytecode = True; spec.loader.exec_module(audio)

def killed(path, seconds, tail=b""):
    """What wavenc leaves behind: its header still says zero bytes."""
    samples = b"".join(struct.pack("<h", int(8000 * math.sin(i / 9))) for i in range(int(audio.RATE * seconds)))
    header = b"RIFF" + struct.pack("<I", 0) + b"WAVEfmt " + struct.pack("<IHHIIHH", 16, 1, 1, audio.RATE, audio.RATE * 2, 2, 16)
    path.write_bytes(header + b"data" + struct.pack("<I", 0) + samples + tail)

def ask(recorder, **request):
    answers = []; recorder.handle(request, answers.append); assert len(answers) == 1; return answers[0]

with tempfile.TemporaryDirectory() as home:
    recorder = audio.Audio(home); name = str(uuid.uuid4()).upper() + ".wav"
    killed(recorder.capture / name, 2.5, tail=b"\x01"); killed(recorder.capture / (str(uuid.uuid4()) + ".wav"), 0.1)
    (recorder.capture / "notes.wav").write_bytes(b"RIFF")
    takes = ask(recorder, action="recover")["recordings"]
    assert [t["name"] for t in takes] == [name] and abs(takes[0]["duration"] - 2.5) < 0.001, takes
    with wave.open(str(recorder.folder / name)) as file: assert file.getnframes() == int(audio.RATE * 2.5)
    # A second crash before the note is saved: the take comes back once more, and not after the commit.
    assert len(ask(audio.Audio(home), action="recover")["recordings"]) == 1
    assert ask(recorder, action="commit", name=name) == {"ok": True}
    assert ask(recorder, action="recover")["recordings"] == [] and (recorder.folder / name).is_file()
    assert ask(recorder, action="commit", name="../" + name) == {"ok": True}

    # The microphone is unplugged: no answer is waiting, and Stop then returns the take.
    types_ = types.SimpleNamespace(ERROR=1, EOS=2, STATE_CHANGED=3)
    recorder.gst = types.SimpleNamespace(MessageType=types_); recorder.bus = types.SimpleNamespace(remove_signal_watch=lambda: None)
    name = str(uuid.uuid4()).upper() + ".wav"; recorder.path = recorder.capture / name; recorder.mode = "recording"
    killed(recorder.path, 1.5); recorder._message(recorder.bus, types.SimpleNamespace(type=types_.ERROR))
    answer = ask(recorder, action="stop")
    assert answer["ok"] and answer["interrupted"] and answer["name"] == name and abs(answer["duration"] - 1.5) < 0.001, answer
    assert ask(recorder, action="commit", name=name) == {"ok": True} and recorder.unsaved is None
    assert ask(recorder, action="stop")["ok"] is False
print("Linux recorder: killed take, second crash, short take and unplugged microphone checks passed")
