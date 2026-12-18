#!/usr/bin/env python3
"""Validate store copy locally. Print raw fields or Play release notes without uploading."""
import argparse
import json
import plistlib
import re
import sys
from pathlib import Path
from xml.etree import ElementTree

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
APPLE = {"name": 30, "subtitle": 30, "promotional_text": 170,
         "keywords": 100, "description": 4000, "whats_new": 4000}
PLAY = {"title": 30, "short_description": 80, "full_description": 4000,
        "release_notes": 500}
LOCALES = {"ios": ("ko", "en-US"), "macos": ("ko", "en-US"),
           "android": ("ko-KR", "en-US")}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return (HERE / path).read_text(encoding="utf-8")


def unique_fields(pairs):
    data = dict(pairs)
    require(len(data) == len(pairs), "Duplicate JSON field")
    return data


def load(path):
    return json.loads(read(path), object_pairs_hook=unique_fields)


def check(label, value, maximum, *, minimum=1, byte_count=False):
    require(isinstance(value, str) and value == value.strip(),
            f"{label} must be text without surrounding whitespace")
    size = len(value.encode("utf-8")) if byte_count else len(value)
    unit = "UTF-8 bytes" if byte_count else "characters"
    require(minimum <= size <= maximum,
            f"{label} has {size} {unit}, expected {minimum}..{maximum}")
    require(not re.search(r"[\x00-\x09\x0b-\x1f]|<[^>]+>|\b(?:TODO|FIXME|TBD)\b", value),
            f"{label} contains control characters, markup or placeholders")
    require(not re.search(r"Teum Plus|Teum 플러스|유료|구독|auto-renew|paid plan", value, re.I),
            f"{label} mentions an obsolete paid option")
    require(not re.search(r"github_pat_|gh[pousr]_[a-zA-Z0-9]{15,}|BEGIN .*PRIVATE KEY", value),
            f"{label} appears to contain a credential")


def check_listing(platform, locale, data):
    label = f"{platform}/{locale}"
    fields = PLAY if platform == "android" else APPLE
    require(set(fields) == set(data), f"{label} unexpected or missing fields: {set(fields) ^ set(data)}")
    for key, cap in fields.items():
        value = data[key]
        check(f"{label}/{key}", value, cap, minimum=2 if key == "name" else 1,
              byte_count=key == "keywords")
        if key not in {"full_description", "description", "whats_new", "release_notes"}:
            require("\n" not in value, f"{label}/{key} must fit on one line")
    if "keywords" in data:
        words = data["keywords"].casefold().split(",")
        require(len(set(words)) == len(words), f"{label} repeats a keyword")
        for word in words:
            require(len(word) >= 3 and word == word.strip() and word not in data["name"].casefold(),
                    f"{label} invalid or redundant keyword: {word!r}")


def check_catalog(catalog):
    project = (ROOT / "ios/Teum.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
    require("PRODUCT_BUNDLE_IDENTIFIER = " + catalog["ios"]["bundle_id"] + ";" in project,
            "iOS bundle ID differs from Xcode project")
    mac = plistlib.loads((ROOT / "desktop/mac/Info.plist").read_bytes())
    require(mac["CFBundleIdentifier"] == catalog["macos"]["bundle_id"], "macOS ID mismatch")
    category = "public.app-category." + catalog["macos"]["primary_category"].lower()
    require(mac["LSApplicationCategoryType"] == category, "Mac category mismatch")
    manifest = ElementTree.parse(ROOT / "android/AndroidManifest.xml").getroot()
    require(manifest.get("package") == catalog["android"]["package_name"], "Android ID mismatch")
    email = catalog["android"]["support_email"]
    require(re.fullmatch(r"[^@\s]+@[^@\s]+\.[^@\s]+", email), "Invalid support email")
    for key in ("privacy", "support"):
        name = key.upper() + ".md"
        url = "https://github.com/2lab-ai/Teum/blob/main/store/site/" + name
        require(catalog[key + "_url"] == url and email in (ROOT / "store/site" / name).read_text(),
                f"Check {key} URL and its source file")


def validate():
    catalog = load("catalog.json")
    check_catalog(catalog)
    listings = {}
    for platform, locales in LOCALES.items():
        config = catalog[platform]
        require(config["price"] == "Free" and config["in_app_purchases"] is False,
                f"Unexpected pricing policy for {platform}")
        review = read(f"{platform}/review-notes.txt").removesuffix("\n")
        check(platform + " review", review, 4000, byte_count=True)
        for locale in locales:
            data = load(f"{platform}/{locale}.json")
            check_listing(platform, locale, data)
            listings[platform, locale] = data
    # Keep the separate English access instructions short enough to paste in one field.
    check("Play access", read("android/app-access.txt").removesuffix("\n"), 500)
    return listings


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    options = parser.add_mutually_exclusive_group()
    options.add_argument("--field", nargs=3, metavar=("PLATFORM", "LOCALE", "FIELD"))
    options.add_argument("--play-notes", action="store_true")
    args = parser.parse_args()
    try:
        data = validate()
        if args.field:
            platform, locale, field = args.field
            sys.stdout.write(data[platform, locale][field])
        elif args.play_notes:
            for locale in LOCALES["android"]:
                notes = data["android", locale]["release_notes"]
                print(f"<{locale}>\n{notes}\n</{locale}>")
        else:
            print(f"Validated {len(data)} localized listings, review copy, identifiers and local URL targets.")
    except (OSError, ValueError, KeyError, TypeError, ElementTree.ParseError) as error:
        parser.error(f"Check the listing data or field selection: {error}")


if __name__ == "__main__":
    main()
