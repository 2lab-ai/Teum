"""Check the actual token links embedded in each shipped app, offline."""
from pathlib import Path
import re
import sys
from urllib.parse import parse_qs, urlsplit
from zipfile import ZipFile


# Read up to the end of the string literal. A narrower pattern would cut
# "scopes=repo,delete_repo" at the comma and accept the rest unseen.
TOKEN_URL = re.compile(rb"https://github[.]com/settings/(?:personal-access-tokens|tokens)/new[^\x00-\x20\"'<>\\\x7f-\xff]*")
TEMPLATES = {
    ("/settings/tokens/new", (("scopes", ("repo",)),)): "one-click",
    ("/settings/personal-access-tokens/new", (("contents", ("write",)),)): "single repository",
}


def check(path):
    if path.suffix == ".apk":
        with ZipFile(path) as apk:
            binaries = (apk.read(name) for name in apk.namelist() if name.endswith(".dex"))
            links = {link for data in binaries for link in TOKEN_URL.findall(data)}
    else:
        links = set(TOKEN_URL.findall(path.read_bytes()))

    kinds = set()
    for link in links:
        url = urlsplit(link.decode("ascii"))
        params = parse_qs(url.query, keep_blank_values=True)
        rights = tuple(sorted((key, tuple(value)) for key, value in params.items() if key not in ("name", "description")))
        kind = TEMPLATES.get((url.path, rights))
        if kind is None:
            raise ValueError(f"{path.name} contains unexpected token permissions: {link.decode('ascii')}")
        kinds.add(kind)
    missing = set(TEMPLATES.values()) - kinds
    if missing:
        raise ValueError(f"{path.name} lacks a token link for {', '.join(sorted(missing))}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Specify the app executables and/or APK to inspect.")
    for file in sys.argv[1:]:
        check(Path(file))
        print(f"{file} contains only the repo-scope link and the single-repository Contents link")
