"""Write or check the SHA-256 list for tracked sources outside the product docs."""
import hashlib
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=root).decode().split("\0")
manifest = root / ".prd/mobile/sources.sha256"
content = "".join(
    f"{hashlib.sha256((root / path).read_bytes()).hexdigest()}  {path}\n"
    for path in paths if path and not path.startswith(".prd/")
)
if sys.argv[1:] == ["--check"]:
    if not content or manifest.read_text() != content:
        raise SystemExit("Source manifest differs. Run make source-manifest.")
elif len(sys.argv) == 1:
    manifest.write_text(content)
else:
    raise SystemExit("Usage: source-manifest.py [--check]")
