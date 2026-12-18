"""Encode independently playable chapter clips from verified native captures."""
import json
import subprocess
import sys
from pathlib import Path

platform = sys.argv[1]
movie = f"{platform}.mp4"
duration = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries",
    "format=duration", "-of", "csv=p=0", movie]))
if duration < 9:
    raise ValueError("Capture too short")
if platform == "ios":
    # 8 fps. Work from the end for scenes following the variable-length text.
    chapters = {"notes": (3.5, duration - 11.5), "photo": (duration - 14, duration - 8.625),
                "days": (duration - 8.625, duration - 4.5), "github": (duration - 4.5, duration)}
elif platform == "android":
    t = json.loads(Path("android-scenes.json").read_text())
    chapters = {"notes": (0, t["photo"]), "photo": (t["photo"], t["days"]),
                "days": (t["days"], t["github"]), "github": (t["github"], duration)}
else:
    chapters = {"notes": (0, 8.9), "photo": (8.9, 16.9), "days": (16.9, 21.4),
                "github": (21.4, 23.1)}
for chapter, (start, end) in chapters.items():
    if not 0 <= start < end <= duration + 0.1:
        raise ValueError((chapter, start, end, duration))
    output = f"{platform}-{chapter}.mp4"
    length = end - start
    # Slow short scenes enough to let the viewer read the controls.
    rate = max(1, 4 / length)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", str(start), "-t", str(length),
        "-i", movie, "-vf", f"setpts=PTS*{rate:.6f},fps=24", "-an", "-c:v", "libx264",
        "-pix_fmt", "yuv420p", "-crf", "18", "-movflags", "+faststart", output], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", output, "-f", "null", "-"], check=True)
    if Path(output).stat().st_size < 4096:
        raise ValueError(f"Empty clip {output}")
    print(f"{output}  {start:.2f}–{end:.2f} s")
subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", movie, "-vf",
    f"fps={12/duration:.7f},scale=280:-2,tile=4x3:padding=3:color=gray", "-frames:v",
    "1", "-q:v", "3", f"{platform}-scenes.jpg"], check=True)
