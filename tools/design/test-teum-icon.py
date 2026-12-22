"""Check the shipped icons themselves, including the sizes where spokes used to merge."""
import math
from pathlib import Path

from PIL import Image

CATALOG = Path(__file__).resolve().parents[2] / "ios/App/Assets.xcassets/AppIcon.appiconset"


def sampler(name):
    image = Image.open(CATALOG / name).convert("L")
    half = image.width / 2

    def at(degree, radius):
        # The radius uses the 1024 px drawing. Zero degrees is 12 o'clock.
        angle = math.radians(degree - 90)
        reach = radius * image.width / 1024
        return image.getpixel((min(image.width - 1, int(half + reach * math.cos(angle))),
                               min(image.width - 1, int(half + reach * math.sin(angle)))))
    return at


px = sampler("Icon-1024.png")
for degree in (0, 90, 180, 270):
    assert px(degree, 325) < 80, f"{degree}: the cardinal hand is too short"
    assert px(degree, 360) > 220, f"{degree}: the hand must stop before the ring"
for degree in (*range(15, 90, 15), *range(105, 180, 15), *range(285, 360, 15)):
    assert px(degree, 250) < 80, f"{degree}: missing spoke"
    assert px(degree, 300) > 220, f"{degree}: only 12, 3, 6 and 9 reach this far"
for degree in range(195, 270, 15):
    for radius in (80, 150, 250, 330):
        assert px(degree, radius) > 220, f"{degree}: 6 to 9 o'clock must stay empty"
assert px(225, 45) < 80, "the center hub is missing"

for name in ("Icon-29.png", "Icon-40.png"):
    px = sampler(name)
    for degree in (30, 60, 120, 150, 300, 330):
        gap = min(px(degree - 15, 235), px(degree + 15, 235))
        assert gap - px(degree, 235) > 60, f"{name}: spokes merge near {degree} degrees"
print("Teum icon geometry passed")
