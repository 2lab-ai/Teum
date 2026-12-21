"""Check the actual permission templates embedded in each shipped app, offline."""
from pathlib import Path
import re
import sys
from urllib.parse import parse_qs, urlsplit
from zipfile import ZipFile


TOKEN_URL = re.compile(rb"https://github[.]com/settings/personal-access-tokens/new[?][a-zA-Z0-9%&=_+-]+")


def check(path):
    if path.suffix == ".apk":
        with ZipFile(path) as apk:
            binaries = (apk.read(name) for name in apk.namelist() if name.endswith(".dex"))
            links = {link for data in binaries for link in TOKEN_URL.findall(data)}
    else:
        links = set(TOKEN_URL.findall(path.read_bytes()))

    kinds = set()
    for link in links:
        params = parse_qs(urlsplit(link.decode("ascii")).query, strict_parsing=True, keep_blank_values=True)
        rights = {key: value for key, value in params.items() if key not in ("name", "description")}
        if rights == {"contents": ["write"]}:
            kinds.add("existing")
        elif rights == {"contents": ["write"], "administration": ["write"]}:
            kinds.add("create")
        else:
            raise ValueError(f"{path.name} contains unexpected token permissions")
    missing = {"create", "existing"} - kinds
    if missing:
        raise ValueError(f"{path.name} lacks a token template for {', '.join(sorted(missing))}")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Specify the app executables and/or APK to inspect.")
    for file in sys.argv[1:]:
        check(Path(file))
        print(f"{file} contains separate create and existing-backup token permissions")

