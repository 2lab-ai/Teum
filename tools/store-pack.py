"""Package only Play-signed artifacts and checked public store materials on the maintainer's Mac."""
from hashlib import sha256
from pathlib import Path
import json
import os
import struct
import subprocess
import sys
import zipfile

ROOT = Path(__file__).resolve().parents[1]
os.chdir(ROOT)
BUILD = Path("build")
PLAY = BUILD / "play"
ART = BUILD / "store-art"
OUT = BUILD / "store-package"
LAYOUT = {"iphone": (5, (1320, 2868)), "ipad": (5, (2064, 2752)),
          "macos": (6, (1440, 900)), "android": (5, (1080, 1920))}


def verify(condition, message):
    if not condition:
        raise SystemExit(message)


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def png(file, size, alpha=False):
    data = file.read_bytes()
    verify(data.startswith(b"\x89PNG\r\n\x1a\n") and struct.unpack(">II", data[16:24]) == size,
           f"Wrong dimensions or format in {file}")
    verify(data[24] == 8 and (alpha or data[25] == 2), f"Unexpected transparency in {file}")


def package():
    subprocess.run([sys.executable, "store/listings/validate.py"], check=True)
    subprocess.run([sys.executable, "store/compliance/build_site.py", "--check"], check=True)
    report = PLAY / "Teum-play-checks.json"
    checks = json.loads(report.read_bytes())
    verify(checks["signed"] and not checks["debuggable"] and not checks["testOnly"]
           and checks["package"] == "ai.twolab.teum" and checks["apkZipAlignment"] == 16384,
           "Rebuild and sign the production Android bundle first")
    files = {"android/" + report.name: report}
    for name in ("Teum-release.aab", "Teum-native-symbols.zip"):
        source = PLAY / name
        verify(checks["sha256"][name] == digest(source), "Inconsistent " + name)
        files["android/" + name] = source
    subprocess.run(["jarsigner", "-verify", PLAY / "Teum-release.aab"], check=True, stdout=subprocess.DEVNULL)
    certificate = subprocess.check_output(["keytool", "-printcert", "-jarfile", PLAY / "Teum-release.aab", "-rfc"])
    import base64
    der = base64.b64decode(certificate.split(b"-----BEGIN CERTIFICATE-----")[1].split(b"-----END")[0])
    verify(sha256(der).hexdigest() == checks["uploadCertificateSha256"], "Unexpected upload certificate")
    video = BUILD / "store-shots/android/microphone.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-xerror", "-i", video, "-map", "0:v", "-f", "null", "-"], check=True)
    files["android/microphone.mp4"] = video
    icon = ART / "android/icon.png"
    png(icon, (512, 512), True)
    verify(icon.stat().st_size <= 1024**2, "Play icon exceeds 1 MB")
    files["images/android/icon.png"] = icon
    for device, (count, size) in LAYOUT.items():
        for locale in ("ko-KR", "en-US"):
            folder = ART / device / locale
            shots = sorted(folder.glob("[0-9][0-9]-*.png"))
            verify(len(shots) == len(set(map(digest, shots))) == count, "Missing or repeated screenshots in " + str(folder))
            for shot in shots:
                png(shot, size)
                files["images/" + str(shot.relative_to(ART))] = shot
            if device == "android":
                feature = folder / "feature.png"
                png(feature, (1024, 500))
                files["images/" + str(feature.relative_to(ART))] = feature
    # Do not walk arbitrary directories or include private console files.
    tracked = subprocess.check_output(["git", "ls-files", "-z", "--", "store"]).decode().split("\0")
    for name in tracked:
        if name and Path(name).suffix in {".txt", ".json", ".md", ".html", ".py"}:
            files[name] = Path(name)
    for name in ["LICENSE", "THIRD_PARTY_NOTICES.md", ".prd/mobile/sources.sha256"]:
        files[name] = Path(name)
    OUT.mkdir(parents=True, exist_ok=True)
    target = OUT / "Teum-Store-Submission.zip"
    temp = target.with_suffix(".partial")
    with zipfile.ZipFile(temp, "w", zipfile.ZIP_DEFLATED, compresslevel=5) as archive:
        hashes = []
        for name, source in sorted(files.items()):
            verify(source.is_file() and not source.is_symlink() and source.resolve().is_relative_to(ROOT), name)
            archive.write(source, name)
            hashes.append(f"{digest(source)}  {name}\n")
        archive.writestr("SHA256SUMS.txt", "".join(hashes))
    with zipfile.ZipFile(temp) as check:
        verify(check.testzip() is None, "Bad ZIP entry")
        for line in check.read("SHA256SUMS.txt").decode().splitlines():
            expected, name = line.split("  ", 1)
            verify(sha256(check.read(name)).hexdigest() == expected, "Bad checksum for " + name)
    temp.replace(target)
    print(f"Checked {len(files)} files in {target}. SHA256 {digest(target)}")


if __name__ == "__main__":
    package()
