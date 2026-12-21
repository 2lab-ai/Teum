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
    """Render the Teum mark using the 2lab.ai radial language.

    The lower-left 6→9 arc stays open. The four cardinal hands reach almost
    to the outer ring. The other spokes occupy the remaining three quadrants,
    echoing the public 2lab-ai avatar without copying its full-circle rays.
    """
    scale = 4
    size = 1024 * scale
    image = Image.new("L", (size, size), 255)
    draw = ImageDraw.Draw(image)
    cx = cy = 512 * scale
    outer, inner = 408 * scale, 380 * scale
    # Ring. The white center is the same high-contrast 2lab.ai treatment.
    draw.ellipse((cx-outer, cy-outer, cx+outer-1, cy+outer-1), fill=0)
    draw.ellipse((cx-inner, cy-inner, cx+inner-1, cy+inner-1), fill=255)
    contours = [
        "M 104 512 a 408 408 0 1 0 816 0 a 408 408 0 1 0 -816 0 Z",
        "M 132 512 a 380 380 0 1 0 760 0 a 380 380 0 1 0 -760 0 Z",
    ]
    svg = [
        '<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">',
        f'  <path fill="#000" fill-rule="evenodd" d="{" ".join(contours)}"/>',
    ]
    cardinal = {0, 90, 180, 270}  # 12, 3, 6 and 9 o'clock
    for degree in range(0, 360, 15):
        # Clock coordinates. 0=12, 90=3, 180=6, 270=9.
        in_open_arc = 180 < degree < 270
        if in_open_arc:
            continue
        length = outer - 8 * scale if degree in cardinal else 338 * scale
        width = 11 * scale if degree in cardinal else 7 * scale
        theta = math.radians(degree - 90)
        ex, ey = cx + length * math.cos(theta), cy + length * math.sin(theta)
        px, py = -math.sin(theta) * width / 2, math.cos(theta) * width / 2
        points = [(cx-px,cy-py),(cx+px,cy+py),(ex+px,ey+py),(ex-px,ey-py)]
        draw.polygon(points, fill=0)
        svg.append('  <polygon points="' + ' '.join(f'{x/scale:.4f},{y/scale:.4f}' for x,y in points) + '" fill="#000"/>')
    draw.ellipse((cx-12*scale, cy-12*scale, cx+12*scale-1, cy+12*scale-1), fill=0)
    svg.append('  <circle cx="512" cy="512" r="12" fill="#000"/>')
    svg.append('</svg>')
    return image.resize((1024,1024), Image.Resampling.LANCZOS).convert("RGB"), "\n".join(svg)+"\n"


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
