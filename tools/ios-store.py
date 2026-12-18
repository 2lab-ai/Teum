"""Inspect, build, or locally export a device IPA. No app uploads.

Run make apple-core before building. The smoke build uses the iPhoneOS SDK
directly, without provisioning or SwiftPM manifest execution. Only export
invokes Xcode's automatic signing. Provisioning changes require an explicit flag.
"""

import argparse
import datetime as dt
import json
import os
from pathlib import Path
import plistlib
import re
import struct
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/store/ios"
PROJECT = ROOT / "ios/Teum.xcodeproj"
NATIVE = ROOT / "ios/Packages/TeumCore/TeumNative.xcframework/ios-arm64"
ARCHIVE = OUT / "Teum.xcarchive"
APP_ID = "study.labforadvanced.Mono"
APP_GROUP = "group." + APP_ID
GROUP_KEY = "com.apple.security.application-groups"
TARGETS = (("Mono", "App", APP_ID), ("WidgetExtension", "Widget", APP_ID + ".Widget"))
USAGE = ("NSMicrophoneUsageDescription", "NSPhotoLibraryUsageDescription",
         "NSSpeechRecognitionUsageDescription", "NSCalendarsFullAccessUsageDescription")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_plist(path):
    return plistlib.loads(path.read_bytes())


def read_xcode(path):
    return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def check_privacy(folder, app):
    manifest = read_plist(folder / "PrivacyInfo.xcprivacy")
    require(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyTrackingDomains"],
            f"Unexpected tracking in {folder}")
    declared = {entry["NSPrivacyAccessedAPIType"]: set(entry["NSPrivacyAccessedAPITypeReasons"])
                for entry in manifest["NSPrivacyAccessedAPITypes"]}
    expected = {"NSPrivacyAccessedAPICategoryUserDefaults": {"CA92.1", "1C8F.1"},
                "NSPrivacyAccessedAPICategoryFileTimestamp": {"C617.1"}}
    if app:
        expected["NSPrivacyAccessedAPICategoryFileTimestamp"].add("3B52.1")
        expected["NSPrivacyAccessedAPICategorySystemBootTime"] = {"35F9.1"}
    require(declared == expected, f"Review required reason API declarations in {folder}")


def check_app_info(folder, localized):
    info = read_plist(folder / "Info.plist")
    require(info["NSSupportsLiveActivities"], "Live Activities disabled")
    require("audio" in info["UIBackgroundModes"] and "processing" in info["UIBackgroundModes"]
            and "com.teum.github.sync" in info["BGTaskSchedulerPermittedIdentifiers"],
            "Recording or background sync configuration missing")
    require(all(info.get(key, "").strip() for key in USAGE), "Missing permission descriptions")
    for language in ("ko", "en"):
        strings = localized / f"{language}.lproj"
        purposes = read_xcode(strings / "InfoPlist.strings")
        require(all(purposes.get(key, "").strip() for key in USAGE), f"Missing {language} usage strings")
        labels = read_xcode(strings / "Localizable.strings")
        require(labels.get("settings_privacy_policy") and labels.get("settings.link_previews.notice"),
                f"Missing {language} privacy labels")


def check_icons():
    folder = ROOT / "ios/App/Assets.xcassets/AppIcon.appiconset"
    slots = json.loads((folder / "Contents.json").read_text())["images"]
    require(any(slot["idiom"] == "ios-marketing" and slot["size"] == "1024x1024" for slot in slots),
            "Missing App Store icon")
    for slot in slots:
        path = folder / slot["filename"]
        data = path.read_bytes()
        size = int(float(slot["size"].split("x")[0]) * int(slot["scale"].rstrip("x")))
        require(data[:8] == b"\x89PNG\r\n\x1a\n" and struct.unpack(">IIBB", data[16:26]) == (size, size, 8, 2)
                and b"tRNS" not in data, f"Expected an opaque {size}px RGB PNG at {path}")


def check_sources():
    objects = read_xcode(PROJECT / "project.pbxproj")["objects"]
    versions = set()
    for name, source, bundle_id in TARGETS:
        target = next(t for t in objects.values() if t["isa"] == "PBXNativeTarget" and t["name"] == name)
        configs = objects[target["buildConfigurationList"]]["buildConfigurations"]
        cfg = next(objects[k]["buildSettings"] for k in configs if objects[k]["name"] == "Release")
        require(cfg["PRODUCT_BUNDLE_IDENTIFIER"] == bundle_id, f"Changed {name} identifier")
        groups = read_plist(ROOT / "ios" / cfg["CODE_SIGN_ENTITLEMENTS"])[GROUP_KEY]
        require(groups == [APP_GROUP], f"Unexpected {name} App Group")
        versions.add((cfg["MARKETING_VERSION"], cfg["CURRENT_PROJECT_VERSION"]))
        check_privacy(ROOT / "ios" / source, name == "Mono")
    require(len(versions) == 1, "App and widget versions differ")
    app_config = ROOT / "ios/Packages/TeumApple/Sources/TeumWidgetSupport/AppConfig.swift"
    require(f'appGroupSuite = "{APP_GROUP}"' in app_config.read_text(), "Swift and entitlement App Groups differ")
    check_icons()
    check_app_info(ROOT / "ios/App", ROOT / "ios/App/Views")
    version, build = versions.pop()
    print(f"iOS source checks passed for {APP_ID} and its widget, version {version} ({build})", flush=True)
    return version, build


def check_signature(bundle, bundle_id, team):
    run("codesign", "--verify", "--strict", "--verbose=2", bundle)
    signed = plistlib.loads(subprocess.check_output(["codesign", "-d", "--entitlements", "-", "--xml", bundle]))
    profile = plistlib.loads(subprocess.check_output(
        ["security", "cms", "-D", "-i", bundle / "embedded.mobileprovision"]))
    require(not profile.get("ProvisionedDevices") and not profile.get("ProvisionsAllDevices")
            and team in profile["TeamIdentifier"], f"Expected App Store profile for team {team}")
    expiry = profile["ExpirationDate"].replace(tzinfo=dt.timezone.utc)
    require(expiry > dt.datetime.now(dt.timezone.utc), f"Expired profile in {bundle}")
    # A transferred app can have a historical prefix different from the signing team.
    ids = {prefix + "." + bundle_id for prefix in profile["ApplicationIdentifierPrefix"]}
    for ent in (profile["Entitlements"], signed):
        require(not ent.get("get-task-allow") and ent["application-identifier"] in ids
                and ent["com.apple.developer.team-identifier"] == team and APP_GROUP in ent[GROUP_KEY],
                f"Unexpected distribution entitlements in {bundle}")


def check_product(app, version, build, team=None):
    for name, _, bundle_id in TARGETS:
        host = name == "Mono"
        bundle = app if host else app / "PlugIns/WidgetExtension.appex"
        info = read_plist(bundle / "Info.plist")
        require(info["CFBundleIdentifier"] == bundle_id and info["CFBundleShortVersionString"] == version
                and info["CFBundleVersion"] == build, f"Unexpected version or ID in {bundle}")
        require("iPhoneOS" in info["CFBundleSupportedPlatforms"] and set(info["UIDeviceFamily"]) == {1, 2},
                f"Expected an iPhone and iPad device build in {bundle}")
        binary = bundle / info["CFBundleExecutable"]
        run("xcrun", "lipo", binary, "-verify_arch", "arm64")
        libraries = subprocess.check_output(["xcrun", "otool", "-L", binary])
        require(b"StoreKit.framework" not in libraries, f"Free product unexpectedly links StoreKit in {bundle}")
        check_privacy(bundle, host)
        require((bundle / "Metadata.appintents/extract.actionsdata").stat().st_size > 0,
                f"Missing shortcut metadata in {bundle}")
        if host:
            check_app_info(bundle, bundle)
            require((bundle / "Assets.car").stat().st_size and info["CFBundleIcons"]["CFBundlePrimaryIcon"],
                    "Missing app icon")
            require(not any(bundle.rglob("*.storekit")), "Test StoreKit configuration included")
        else:
            symbols = subprocess.check_output(["xcrun", "nm", "-u", binary])
            for symbol in (b"$_UIApplication", b"$_AVAudioRecorder", b"$_SFSpeechRecognizer", b"$_UIPasteboard"):
                require(symbol not in symbols, f"Widget links app-only functionality {symbol!r}")
            for language in ("ko", "en"):
                require(read_xcode(bundle / f"{language}.lproj/Localizable.strings").get("widget.week.displayname"),
                        f"Missing {language} widget labels")
            require(info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
                    "Unexpected widget extension point")
        if team:
            check_signature(bundle, bundle_id, team)
    print(f"Validated iOS app and widget {version} ({build}) in {app}")


def signing_flags(args):
    require(re.fullmatch("[A-Z0-9]{10}", args.team or ""), "Set APPLE_TEAM_ID or pass --team")
    auth = [os.getenv(k) for k in ("ASC_KEY_PATH", "ASC_KEY_ID", "ASC_ISSUER_ID")]
    if not args.allow_provisioning_updates:
        return []
    flags = ["-allowProvisioningUpdates"]
    if any(auth):
        require(all(auth) and Path(auth[0]).is_file(), "Supply ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID together")
        flags.extend(["-authenticationKeyPath", auth[0], "-authenticationKeyID", auth[1],
                      "-authenticationKeyIssuerID", auth[2]])
    return flags


def export_ipa(args, version, auth):
    options = OUT / "ExportOptions.plist"
    options.write_bytes(plistlib.dumps(dict(method="app-store-connect", destination="export",
                                            signingStyle="automatic", teamID=args.team,
                                            manageAppVersionAndBuildNumber=False, uploadSymbols=True)))
    with tempfile.TemporaryDirectory(dir=OUT) as tmp:
        export = Path(tmp) / "export"
        run("xcodebuild", "-exportArchive", "-archivePath", ARCHIVE, "-exportOptionsPlist", options,
            "-exportPath", export, *auth)
        packages = list(export.glob("*.ipa"))
        require(len(packages) == 1, "Expected one exported IPA")
        run("ditto", "-x", "-k", packages[0], Path(tmp) / "unpacked")
        check_product(Path(tmp) / "unpacked/Payload/Mono.app", version, args.build, args.team)
        destination = OUT / "export" / f"Teum-{version}-{args.build}.ipa"
        destination.parent.mkdir(exist_ok=True)
        packages[0].replace(destination)
        print(f"Verified signed IPA at {destination}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    actions.add_parser("check", help="Validate source configuration and assets")
    actions.add_parser("smoke", help="Compile unsigned arm64 device bundles using the iPhoneOS SDK")
    archive = actions.add_parser("archive", help="Create and inspect an unsigned Release Xcode archive")
    export = actions.add_parser("export", help="Create a signed Xcode archive and export a local App Store IPA")
    for action in (archive, export):
        action.add_argument("--version", help="New marketing version for an existing App Store listing")
        action.add_argument("--build", required=True, help="New CFBundleVersion for both app and extension")
    export.add_argument("--team", default=os.getenv("APPLE_TEAM_ID"))
    export.add_argument("--allow-provisioning-updates", action="store_true",
                        help="Allow Xcode to create or update Apple signing assets")
    args = parser.parse_args()
    os.chdir(ROOT)
    version, build = check_sources()
    if args.action == "check":
        return
    signed = args.action == "export"
    auth = signing_flags(args) if signed else []
    require((NATIVE / "libteum.a").is_file(), "Run make apple-core first")
    OUT.mkdir(parents=True, exist_ok=True)
    if args.action == "smoke":
        with tempfile.TemporaryDirectory(dir=OUT) as stage:
            run(sys.executable, "tools/ios-direct.py", stage, NATIVE,
                env=dict(os.environ, CLANG_MODULE_CACHE_PATH=str(OUT / "cache")))
            app = Path(stage) / "Mono.app"
            check_product(app, version, build)
            target = OUT / "smoke/Mono.app"
            target.parent.mkdir(exist_ok=True)
            if target.exists():
                target.rename(Path(stage) / "previous.app")
            app.rename(target)
            print(f"Unsigned smoke product at {target}")
        return
    require(re.fullmatch(r"[1-9][0-9]{0,3}(?:\.[0-9]{1,2}){0,2}", args.build),
            "Invalid iOS build number")
    if args.version:
        require(re.fullmatch(r"[1-9][0-9]*(?:\.[0-9]+){1,2}", args.version), "Invalid marketing version")
        version = args.version
    signing = ([f"DEVELOPMENT_TEAM={args.team}", "CODE_SIGN_STYLE=Automatic", *auth] if signed else
               ["CODE_SIGNING_ALLOWED=NO", "CODE_SIGNING_REQUIRED=NO"])
    run("xcodebuild", "-project", PROJECT, "-scheme", "Teum", "-configuration", "Release",
        "-destination", "generic/platform=iOS", "-derivedDataPath", OUT / "DerivedData",
        "-archivePath", ARCHIVE, "-disableAutomaticPackageResolution", "-skipPackageUpdates",
        f"CURRENT_PROJECT_VERSION={args.build}", f"MARKETING_VERSION={version}", *signing, "archive")
    check_product(ARCHIVE / "Products/Applications/Mono.app", version, args.build)
    if signed:
        export_ipa(args, version, auth)


if __name__ == "__main__":
    try:
        main()
    except (KeyError, OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"iOS store check failed: {error}")
