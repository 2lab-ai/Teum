#!/usr/bin/env python3
"""Render the Teum clock for the Apple, Android, Linux and Mac Island marks."""

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "ios/App/Assets.xcassets/AppIcon.appiconset"
ANDROID = ROOT / "android/res/drawable-xxxhdpi/ic_teum.jpg"
MARK = ROOT / "desktop/ui/teum-mark.svg"

# The weight and hub follow the 2lab.ai avatar: 24 spokes, a solid center.
# Teum keeps the ring, leaves 6 to 9 o'clock empty and extends 12, 3, 6 and 9.
LARGE = dict(ring=(408, 380), cardinal=338, spoke=276, cardinal_width=17, spoke_width=15, hub=58, step=15)
# 24 spokes merge into grey at 40 px and below. Draw every other one, thicker.
SMALL = dict(ring=(412, 372), cardinal=322, spoke=270, cardinal_width=28, spoke_width=24, hub=50, step=30)
SMALL_MAX = 40


def spokes(look):
    for degree in range(0, 360, look["step"]):
        if 180 < degree < 270:
            continue
        cardinal = degree % 90 == 0
        length = look["cardinal" if cardinal else "spoke"]
        half = look["cardinal_width" if cardinal else "spoke_width"] / 2
        angle = math.radians(degree - 90)
        x, y = 512 + length * math.cos(angle), 512 + length * math.sin(angle)
        px, py = -math.sin(angle) * half, math.cos(angle) * half
        yield [(512 - px, 512 - py), (512 + px, 512 + py), (x + px, y + py), (x - px, y - py)]


def render(look) -> Image.Image:
    scale = 4
    image = Image.new("L", (1024 * scale, 1024 * scale), 255)
    draw = ImageDraw.Draw(image)

    def disc(radius, fill):
        draw.ellipse([(512 - radius) * scale] * 2 + [(512 + radius) * scale - 1] * 2, fill=fill)

    outer, inner = look["ring"]
    disc(outer, 0)
    disc(inner, 255)
    for points in spokes(look):
        draw.polygon([(x * scale, y * scale) for x, y in points], fill=0)
    disc(look["hub"], 0)
    return image.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")


def svg(look) -> str:
    def circle(radius):
        return f"M {512 - radius} 512 a {radius} {radius} 0 1 0 {radius * 2} 0 a {radius} {radius} 0 1 0 {-radius * 2} 0 Z"

    outer, inner = look["ring"]
    lines = ['<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">',
             f'  <path fill="#000" fill-rule="evenodd" d="{circle(outer)} {circle(inner)}"/>']
    for points in spokes(look):
        lines.append('  <polygon points="' + " ".join(f"{x:.4f},{y:.4f}" for x, y in points) + '" fill="#000"/>')
    lines += [f'  <circle cx="512" cy="512" r="{look["hub"]}" fill="#000"/>', "</svg>"]
    return "\n".join(lines) + "\n"


def main():
    slots = json.loads((CATALOG / "Contents.json").read_text())["images"]
    sizes = {}
    for slot in slots:
        name = slot["filename"]
        size = int(float(slot["size"].split("x")[0]) * int(slot["scale"].rstrip("x")))
        if sizes.setdefault(name, size) != size:
            raise ValueError(f"conflicting icon sizes for {name}")

    large, small = render(LARGE), render(SMALL)
    # The menu bar and the Island show this mark at 16 to 19 points.
    MARK.write_text(svg(SMALL))
    for name, size in sizes.items():
        source = small if size <= SMALL_MAX else large
        source.resize((size, size), Image.Resampling.LANCZOS).save(CATALOG / name, optimize=True)
    large.resize((180, 180), Image.Resampling.LANCZOS).save(ANDROID, quality=100, subsampling=0, optimize=True)
    print(f"Generated {len(sizes)} Apple PNGs, one Android/Linux JPEG and one desktop SVG")


if __name__ == "__main__":
    main()
