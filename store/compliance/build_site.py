#!/usr/bin/env python3
"""Render the two public Markdown files without network access or dependencies."""
import argparse
import re
from html import escape
from pathlib import Path

SITE = Path(__file__).resolve().parents[1] / "site"
PAGES = {"privacy": "개인정보 처리방침 · Privacy Policy", "support": "고객지원 · Support"}
CSS = """
:root{color-scheme:light dark;--bg:#fafaf8;--fg:#191919;--muted:#5e5e5d;--line:#d6d6d4}
@media(prefers-color-scheme:dark){:root{--bg:#131313;--fg:#fafafa;--muted:#b3b3b3;--line:#383838}}
*{box-sizing:border-box}
body{background:var(--bg);color:var(--fg);font:1rem/1.8 system-ui,-apple-system,sans-serif;
     max-width:49rem;margin:auto;padding:0 clamp(1.25rem,5vw,3.25rem);word-break:keep-all;overflow-wrap:anywhere}
header,footer{display:flex;align-items:center;justify-content:space-between;gap:1rem;flex-wrap:wrap;
              padding:1.6rem 0;border-bottom:1px solid var(--line)}
header a,footer a{color:inherit}
header a:first-child{font-weight:800;font-size:1.3rem;letter-spacing:-.06em;text-decoration:none}
header a:first-child:before{display:inline-block;content:"";width:.55rem;height:.55rem;border-radius:50%;
                           background:currentColor;margin-inline-end:.6rem}
nav{display:flex;gap:1.2rem;flex-wrap:wrap}
section{padding:clamp(2.1rem,6vw,4.8rem) 0 4rem;border-bottom:1px solid var(--line)}
h1,h2{line-height:1.3;letter-spacing:-.04em;text-wrap:balance;scroll-margin-top:1.5rem}
h1{font-size:clamp(1.85rem,5.5vw,3.1rem);margin:0}
h1+p{color:var(--muted);font-size:.92rem;margin:.75rem 0 2.6rem}
h2{font-size:1.36rem;margin:2.4rem 0 .5rem}
p,li{margin:.75rem 0}
ul,ol{padding-inline-start:1.6rem}
a{color:inherit;text-underline-offset:.22em;text-decoration-thickness:1px}
a:hover{text-decoration-thickness:2px}
a:focus-visible{outline:2px solid;outline-offset:4px}
footer{border-bottom:0;font-size:.9rem;color:var(--muted)}
@media print{header,footer{display:none}h2{break-after:avoid}}
"""


def inline(line):
    markup = escape(line, quote=False)
    markup = re.sub(r"(PRIVACY|SUPPORT)\.md", lambda m: m[1].lower() + ".html", markup)
    markup = re.sub(r"\[([^\]]+)\]\(([^\s)\"]+)\)", r'<a href="\2">\1</a>', markup)
    markup = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", markup)
    return re.sub(r"\x60([^\x60]+)\x60", r"<code>\1</code>", markup)


def render(doc):
    """Each block is a heading, a single paragraph or a single-level list."""
    blocks = []
    for block in doc.strip().split("\n\n"):
        if block.startswith("#"):
            mark, title = block.split(" ", 1)
            if mark == "#":
                blocks.append('<section lang="en">' if blocks else '<section lang="ko">')
            tag = "h" + str(len(mark))
            slug = re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-")
            blocks.append(f'<{tag} id="{slug}">{escape(title)}</{tag}>')
        elif block.startswith(("- ", "1. ")):
            tag = "ul" if block.startswith("- ") else "ol"
            items = [f'<li>{inline(line.split(" ", 1)[1])}</li>' for line in block.splitlines()]
            blocks += [f"<{tag}>", *items, f"</{tag}>"]
        else:
            blocks.append(f"<p>{inline(block)}</p>")
    blocks.append("</section>")
    return "\n".join(blocks).replace('<section lang="en">', '</section>\n<section lang="en">')


def page(title, body):
    return f"""<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="no-referrer">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
<title>Teum · {title}</title>
<style>{CSS}</style>
</head>
<body>
<header>
<a href="index.html">Teum</a>
<nav><a href="support.html">고객지원</a><a href="privacy.html">개인정보 처리방침</a></nav>
</header>
<main>
{body}
</main>
<footer><a href="https://2lab.ai">2lab.ai</a><nav lang="en"><a href="support.html#teum-support">Support</a><a href="privacy.html#teum-privacy-policy">Privacy</a></nav></footer>
</body>
</html>
"""


def main():
    args = argparse.ArgumentParser()
    args.add_argument("--check", action="store_true")
    check = args.parse_args().check
    files = {"index.html": page("틈", """<section>
<h1>하루 한 점, 나의 기록</h1>
<p>Teum · 틈</p>
<p>메모와 녹음을 기기에 남기고, 기록한 날을 한 화면에서 확인하세요.</p>
<nav><a href="support.html">고객지원</a><a href="privacy.html">개인정보 처리방침</a></nav>
</section>
<section lang="en">
<h1>A dot for each day</h1>
<p>Teum</p>
<p>Keep notes and voice recordings on your device. See the days you captured at a glance.</p>
<nav><a href="support.html#teum-support">Support</a><a href="privacy.html#teum-privacy-policy">Privacy policy</a></nav>
</section>""")}
    for name, title in PAGES.items():
        doc = (SITE / (name.upper() + ".md")).read_text(encoding="utf-8")
        files[name + ".html"] = page(title, render(doc))
    for name, html in files.items():
        path = SITE / name
        for href in re.findall(r'href="([^"]+)"', html):
            if href.startswith("https://"):
                continue
            target, _, fragment = href.partition("#")
            dest = files[target or name]
            if fragment and f'id="{fragment}"' not in dest:
                raise SystemExit(f"Broken anchor in {name}: {href}")
        if check:
            if not path.exists() or path.read_text(encoding="utf-8") != html:
                raise SystemExit(f"Regenerate {name} with {Path(__file__).name}")
        else:
            path.write_text(html, encoding="utf-8")


if __name__ == "__main__":
    main()
