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
    killed(recorder.capture / name, 2.5, tail=b"\x01"); killed(recorder.capture / (str(uuid.uuid4()) + ".wav"), 0)
    (recorder.capture / "notes.wav").write_bytes(b"RIFF")
    takes = ask(recorder, action="recover")["recordings"]
    assert [t["name"] for t in takes] == [name] and abs(takes[0]["duration"] - 2.5) < 0.001, takes
    with wave.open(str(recorder.folder / name)) as file: assert file.getnframes() == int(audio.RATE * 2.5)
    # A take that cannot be stored now stays for the next start, and the user is told.
    late = str(uuid.uuid4()).upper() + ".wav"; killed(recorder.capture / late, 1); (recorder.folder / late).mkdir()
    answer = ask(recorder, action="recover"); assert answer["failed"] == 1 and (recorder.capture / late).is_file(), answer
    (recorder.folder / late).rmdir(); (recorder.capture / late).unlink()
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

    # GStreamer refuses to finish the file, or never answers.
    audio.GLib.timeout_add_seconds = lambda *_: 1
    recorder.gst.Event = types.SimpleNamespace(new_eos=lambda: None); recorder.gst.State = types.SimpleNamespace(NULL=0)
    for refuses in (True, False):
        name = str(uuid.uuid4()).upper() + ".wav"; recorder.path = recorder.capture / name; recorder.mode = "recording"
        recorder.pipeline = types.SimpleNamespace(send_event=lambda _: not refuses, set_state=lambda _: None)
        killed(recorder.path, 1); answers = []; recorder.handle({"action": "stop"}, answers.append)
        if not refuses: assert not answers; recorder._timeout()
        assert len(answers) == 1 and answers[0]["interrupted"] and answers[0]["name"] == name, answers
        assert (recorder.folder / name).is_file() and ask(recorder, action="commit", name=name)["ok"]
print("Linux recorder: killed take, second crash, short take and unplugged microphone checks passed")
