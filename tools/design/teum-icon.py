#!/usr/bin/env python3
"""Render Teum's seven clock hands for the Apple, Android and Linux launchers."""

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
CATALOG = ROOT / "ios/App/Assets.xcassets/AppIcon.appiconset"
ANDROID = ROOT / "android/res/drawable-xxxhdpi/ic_teum.jpg"
MARK = ROOT / "desktop/ui/teum-mark.svg"


def render() -> tuple[Image.Image, str]:
    scale = 4
    image = Image.new("L", (1024 * scale, 1024 * scale), 255)
    draw = ImageDraw.Draw(image)
    x = y = 512 * scale
    radius, half = 336 * scale, 10 * scale
    svg = ['<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">']
    # Two circular boundaries form a ring with a transparent interior in SVG.
    contours = []
    for r, color in ((408, 0), (380, 255)):
        span = r * scale
        draw.ellipse((x - span, y - span, x + span - 1, y + span - 1), fill=color)
        contours.append(
            f"M {512 - r} 512 a {r} {r} 0 1 0 {2 * r} 0 a {r} {r} 0 1 0 {-2 * r} 0 Z"
        )
    svg.append(f'  <path fill="#000" fill-rule="evenodd" d="{" ".join(contours)}"/>')
    for degrees in range(0, 91, 15):
        angle = math.radians(degrees)
        dx, dy = -math.sin(angle), math.cos(angle)
        end_x, end_y = x + radius * dx, y + radius * dy
        # A perpendicular offset keeps the flat tips and stroke widths uniform.
        a, b = half * dy, -half * dx
        hand = [
            (x - a, y - b), (x + a, y + b),
            (end_x + a, end_y + b), (end_x - a, end_y - b),
        ]
        draw.polygon(hand, fill=0)
        points = " ".join(f"{u / scale:.4f},{v / scale:.4f}" for u, v in hand)
        svg.append(f'  <polygon points="{points}" fill="#000"/>')
    draw.ellipse((x - half, y - half, x + half - 1, y + half - 1), fill=0)
    svg.extend([
        f'  <circle cx="{x // scale}" cy="{y // scale}" r="{half // scale}" fill="#000"/>',
        '</svg>',
    ])
    source = image.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")
    return source, "\n".join(svg) + "\n"


def main():
    slots = json.loads((CATALOG / "Contents.json").read_text())["images"]
    sizes = {}
    for slot in slots:
        name = slot["filename"]
        size = int(float(slot["size"].split("x")[0]) * int(slot["scale"].rstrip("x")))
        if sizes.setdefault(name, size) != size:
            raise ValueError(f"conflicting icon sizes for {name}")

    source, svg = render()
    MARK.write_text(svg)
    for name, size in sizes.items():
        source.resize((size, size), Image.Resampling.LANCZOS).save(CATALOG / name, optimize=True)
    source.resize((180, 180), Image.Resampling.LANCZOS).save(
        ANDROID, quality=100, subsampling=0, optimize=True
    )
    print(f"Generated {len(sizes)} Apple PNGs, one Android/Linux JPEG and one desktop SVG")


if __name__ == "__main__":
    main()
