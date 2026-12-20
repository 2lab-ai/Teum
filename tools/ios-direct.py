"""Assemble an unsigned iPhoneOS build when SwiftPM manifest execution is unavailable."""

import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def run(*args):
    subprocess.run(args, check=True)


demo = sys.argv[1:2] == ["--simulator-demo"]
stage, native = map(Path, sys.argv[2:] if demo else sys.argv[1:])
platform = "iphonesimulator" if demo else "iphoneos"
project = json.loads(output("plutil", "-convert", "json", "-o", "-", "ios/Teum.xcodeproj/project.pbxproj"))
objects = project["objects"]


def release(target):
    config = objects[target["buildConfigurationList"]]
    return next(objects[k]["buildSettings"] for k in config["buildConfigurations"] if objects[k]["name"] == "Release")


settings = {t["name"]: release(t) for t in objects.values() if t["isa"] == "PBXNativeTarget"}
minimum = release(objects[project["rootObject"]])["IPHONEOS_DEPLOYMENT_TARGET"]
triple = f"arm64-apple-ios{minimum}" + ("-simulator" if demo else "")
sdk = output("xcrun", "--sdk", platform, "--show-sdk-path")
os.environ["SDKROOT"] = sdk
swiftc = Path(output("xcrun", "--sdk", platform, "--find", "swiftc"))
app = stage / "Mono.app"
widget = app / "PlugIns/WidgetExtension.appex"
(app if demo else widget).mkdir(parents=True)
flags = [swiftc, "-sdk", sdk, "-target", triple, "-parse-as-library",
         "-I", native / "Headers", "-I", stage, "-whole-module-optimization",
         "-module-cache-path", os.environ["CLANG_MODULE_CACHE_PATH"],
         "-Xfrontend", "-disable-sandbox"]


def sources(folder):
    return sorted(Path(folder).resolve().rglob("*.swift"))


# The recording LiveActivityIntent is shared. Extract its static package metadata
# first so the system can resolve the widget button in the host application.
protocols = stage / "protocols.json"
protocols.write_text(json.dumps(["AppIntent", "AppShortcutsProvider", "LiveActivityIntent", "WidgetConfigurationIntent",
                                 "AppEntity", "AppEnum", "EntityQuery", "DynamicOptionsProvider", "AppIntentsPackage"]))
static_list = stage / "static-metadata.files"


def gather(name):
    if demo:
        return []
    return ["-Xfrontend", "-const-gather-protocols-file", "-Xfrontend", protocols,
            "-emit-const-values-path", stage / f"{name}.swiftconstvalues"]


def metadata(name, files, output_url):
    filelist, constlist = stage / f"{name}.files", stage / f"{name}.constfiles"
    filelist.write_text("".join(f"{f}\n" for f in files))
    constlist.write_text(f"{stage / (name + '.swiftconstvalues')}\n")
    output_url.mkdir(parents=True, exist_ok=True)
    dependencies = [] if name == "TeumWidgetSupport" else ["--static-metadata-file-list", static_list]
    run("xcrun", "appintentsmetadataprocessor", "--toolchain-dir", swiftc.parents[2],
        "--module-name", name, "--sdk-root", sdk,
        "--xcode-version", output("xcodebuild", "-version").split()[-1],
        "--platform-family", "iOS", "--deployment-target", minimum, "--target-triple", triple,
        "--output", output_url, "--source-file-list", filelist, "--swift-const-vals-list", constlist,
        "--deployment-aware-processing", *dependencies)
    actions = output_url / "Metadata.appintents/extract.actionsdata"
    intents = json.loads(actions.read_text())["actions"]
    if name == "Mono" and "StartRecordingIntent" not in intents:
        raise RuntimeError("Missing recording shortcut action metadata")
    if "StopRecordingIntent" not in intents:
        raise RuntimeError(f"Missing stop action metadata for {name}")
    if name == "TeumWidgetSupport":
        static_list.write_text(f"{actions}\n")


for name in ("TeumCore", "TeumWidgetSupport", "TeumApple", "BrainGames", "FluidIsland"):
    package = "TeumApple" if name == "TeumWidgetSupport" else name
    files = sources(f"ios/Packages/{package}/Sources/{name}")
    intent_flags = gather(name) if name == "TeumWidgetSupport" else []
    run(*flags, "-swift-version", "6" if name == "BrainGames" else "5",
        "-module-name", name, "-package-name", package, "-emit-module",
        *(["-D", "TEUM_CAPTURE"] if demo and name == "TeumApple" else []),
        *(["-application-extension"] if name == "TeumWidgetSupport" else []),
        "-emit-module-path", stage / f"{name}.swiftmodule", "-emit-object",
        "-o", stage / f"{name}.o", *intent_flags, *files)
    if intent_flags:
        metadata(name, files, stage / "TeumWidgetSupport-intents")

common = [*flags, "-swift-version", "5", "-Xlinker", "-dead_strip",
          stage / "TeumCore.o", stage / "TeumWidgetSupport.o", native / "libteum.a"]
if not demo:
    files = sources("ios/Widget")
    run(*common, "-module-name", "WidgetExtension", "-D", "EXTENSION", "-application-extension",
        "-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", *gather("WidgetExtension"),
        *files, "-o", widget / "WidgetExtension")
    metadata("WidgetExtension", files, widget)

files = sources("ios/App")
if demo:
    files.append(Path("tools/demo/ios.swift").resolve())
    common.extend(["-D", "TEUM_CAPTURE"])
run(*common, "-module-name", "Mono", stage / "TeumApple.o", stage / "BrainGames.o", stage / "FluidIsland.o",
    *gather("Mono"), *files, "-o", app / "Mono")
if not demo:
    metadata("Mono", files, app)


def bundle(name, destination, resource_flag, setting):
    config = settings[name]
    plist = Path("ios") / config["INFOPLIST_FILE"]
    info = plistlib.loads(plist.read_bytes())
    assets = stage / f"{name}.plist"
    run("xcrun", "actool", plist.parent / "Assets.xcassets", "--compile", destination,
        "--output-partial-info-plist", assets, "--platform", platform,
        "--minimum-deployment-target", minimum, "--target-device", "iphone",
        "--target-device", "ipad", "--accent-color", config["ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME"],
        resource_flag, config[setting])
    info.update(plistlib.loads(assets.read_bytes()))
    info.update(CFBundleExecutable=name, CFBundleIdentifier=config["PRODUCT_BUNDLE_IDENTIFIER"],
                CFBundleShortVersionString=config["MARKETING_VERSION"], CFBundleVersion=config["CURRENT_PROJECT_VERSION"],
                CFBundleSupportedPlatforms=["iPhoneSimulator" if demo else "iPhoneOS"], MinimumOSVersion=minimum, CFBundleInfoDictionaryVersion="6.0",
                CFBundleDevelopmentRegion="en", UIDeviceFamily=[int(x) for x in config["TARGETED_DEVICE_FAMILY"].split(",")])
    if destination == app:
        info.update(UILaunchScreen={}, UIApplicationSupportsIndirectInputEvents=True, LSRequiresIPhoneOS=True,
                    UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes": True, "UISceneConfigurations": {}},
                    UISupportedInterfaceOrientations=config["INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone"].split())
        info["UISupportedInterfaceOrientations~ipad"] = config["INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad"].split()
    else:
        info.update(CFBundleName=name, CFBundlePackageType="XPC!", CFBundleDisplayName=config["INFOPLIST_KEY_CFBundleDisplayName"])
    run("ditto", plist.parent / "PrivacyInfo.xcprivacy", destination / "PrivacyInfo.xcprivacy")
    (destination / "Info.plist").write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    for localization in plist.parent.rglob("*.lproj"):
        run("ditto", localization, destination / localization.name)


bundle("Mono", app, "--app-icon", "ASSETCATALOG_COMPILER_APPICON_NAME")
if not demo:
    bundle("WidgetExtension", widget, "--widget-background-color", "ASSETCATALOG_COMPILER_WIDGET_BACKGROUND_COLOR_NAME")
