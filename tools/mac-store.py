"""Build and inspect a local Mac App Store product. No upload or account changes."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/mac-store"
MAC = ROOT / "desktop/mac"
INFO = plistlib.loads((MAC / "Info.plist").read_bytes())


def run(*args, capture=False, **kwargs):
    return subprocess.run(args, check=True, stdout=subprocess.PIPE if capture else None, **kwargs).stdout


def read(*args, **kwargs):
    return run(*args, capture=True, **kwargs).decode().strip()


def require(test, reason):
    if not test:
        raise ValueError(reason)


def select_identity(records, team, kind, override, certificates=None):
    # find-identity only reports identities backed by a private key.
    candidates = []
    for digest, name in re.findall(r'([A-Fa-f0-9]{40}) "([^"]+)"', records):
        if not (name.startswith(kind) and name.endswith(f"({team})")):
            continue
        if certificates is not None and digest.upper() not in certificates:
            continue
        selected = os.environ.get(override)
        if not selected or selected == name or selected.upper() == digest.upper():
            candidates.append((digest, name))
    require(len(candidates) == 1,
            f"Expected one matching {kind[0]} identity in Keychain. Found {len(candidates)}. "
            f"Use {override} to select one.")
    return candidates[0]


def validate_profile(profile):
    # A development or Developer ID profile cannot authorize a Mac App Store product.
    platforms = profile.get("Platform", [])
    require(not platforms or "OSX" in platforms or "macOS" in platforms, "Expected a macOS profile")
    require(profile["ExpirationDate"].replace(tzinfo=timezone.utc) > datetime.now(timezone.utc),
            "Expired macOS profile")
    ent = profile["Entitlements"]
    require(not (profile.get("ProvisionedDevices") or profile.get("ProvisionsAllDevices") or
                 ent.get("get-task-allow") or ent.get("com.apple.security.get-task-allow")),
            "Expected a Mac App Store distribution profile")
    team = profile["TeamIdentifier"][0]
    app_id = ent["com.apple.application-identifier"]
    require(ent.get("com.apple.developer.team-identifier", team) == team and
            app_id in [f"{prefix}.{INFO['CFBundleIdentifier']}" for prefix in profile["ApplicationIdentifierPrefix"]],
            "The macOS team or explicit App ID does not match the target")
    return {"com.apple.application-identifier": app_id, "com.apple.developer.team-identifier": team}


def distribution(work):
    path = os.environ.get("TEUM_MAC_PROFILE")
    require(path and Path(path).is_file(), "Set TEUM_MAC_PROFILE to a Mac App Store .provisionprofile")
    profile = work / "embedded.provisionprofile"
    shutil.copyfile(path, profile)
    metadata = plistlib.loads(run("security", "cms", "-D", "-i", profile, capture=True))
    entitlements = validate_profile(metadata)
    team = entitlements["com.apple.developer.team-identifier"]
    allowed = {hashlib.sha1(c).hexdigest().upper() for c in metadata["DeveloperCertificates"]}
    cert, _ = select_identity(read("security", "find-identity", "-v", "-p", "codesigning"), team,
                              ("Apple Distribution:", "3rd Party Mac Developer Application:"),
                              "TEUM_MAC_SIGN_IDENTITY", allowed)
    _, installer = select_identity(read("security", "find-identity", "-v"), team,
                                   ("3rd Party Mac Developer Installer:", "Mac Installer Distribution:"),
                                   "TEUM_MAC_INSTALLER_IDENTITY")
    return cert, installer, entitlements


def write_info(dest):
    version = os.environ.get("TEUM_VERSION", INFO["CFBundleShortVersionString"])
    build = os.environ.get("TEUM_BUILD", INFO["CFBundleVersion"])
    require(re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", version), "Invalid TEUM_VERSION")
    require(re.fullmatch(r"[1-9][0-9]*", build), "Use a positive integer for TEUM_BUILD")
    xcode, revision = read("xcodebuild", "-version").splitlines()
    parts = [int(v) for v in xcode.split()[1].split(".")] + [0, 0]
    sdk = read("xcrun", "--sdk", "macosx", "--show-sdk-version")
    sdk_build = read("xcrun", "--sdk", "macosx", "--show-sdk-build-version")
    info = dict(INFO, CFBundleShortVersionString=version, CFBundleVersion=build,
                BuildMachineOSBuild=read("sw_vers", "-buildVersion"),
                DTPlatformName="macosx", DTPlatformVersion=sdk, DTPlatformBuild=sdk_build,
                DTSDKName=f"macosx{sdk}", DTSDKBuild=sdk_build, DTXcodeBuild=revision.split()[-1],
                DTXcode=f"{parts[0]:02d}{parts[1]}{parts[2]}", DTCompiler="com.apple.compilers.llvm.clang.1_0")
    dest.write_bytes(plistlib.dumps(info))


def check_signature(path, entitlements, team):
    run("codesign", "--verify", "--strict", "--deep", path)
    signed = run("codesign", "-d", "--entitlements", "-", "--xml", path, capture=True, stderr=subprocess.PIPE)
    require(plistlib.loads(signed) == entitlements, "Signed entitlements differ from the allowlist")
    details = read("codesign", "-dvv", path, stderr=subprocess.STDOUT)
    require("runtime" in details and (not team or f"TeamIdentifier={team}" in details),
            "Hardened Runtime or signing team verification failed")


def build(mode, work):
    cert, installer, profile_ent = distribution(work) if mode == "package" else ("-", None, {})
    team = profile_ent.get("com.apple.developer.team-identifier")
    os.environ["MACOSX_DEPLOYMENT_TARGET"] = INFO["LSMinimumSystemVersion"]
    os.environ["COPYFILE_DISABLE"] = "1"
    run("cargo", "build", "--release", "--locked", "--manifest-path", "desktop/engine/Cargo.toml",
        "--target", "aarch64-apple-darwin", "--target-dir", OUT / "cargo")
    run("bash", "tools/desktop-hosts.sh", "macos-store", work)
    app = work / "host/Teum.app"
    contents = app / "Contents"
    engine = contents / "MacOS/teum-engine"
    # A sandbox-inheriting executable must only be launched by its parent once signed.
    run("xcrun", "swiftc", "-swift-version", "5", "-D", "TEUM_MAC_STORE",
        "-module-cache-path", work / "host/cache", MAC / "Engine.swift", MAC / "tests/EngineProbe.swift",
        "-o", work / "probe")
    run(work / "probe", engine, env=dict(os.environ, TMPDIR=str(work) + "/"), timeout=30)
    write_info(contents / "Info.plist")
    run("plutil", "-lint", contents / "Info.plist", contents / "Resources/PrivacyInfo.xcprivacy",
        MAC / "Engine.entitlements", MAC / "Teum.entitlements")
    for binary in (engine, contents / "MacOS/Teum"):
        run("xcrun", "lipo", binary, "-verify_arch", "arm64")
    if installer:
        shutil.copyfile(work / "embedded.provisionprofile", contents / "embedded.provisionprofile")
    host_ent = plistlib.loads((MAC / "Teum.entitlements").read_bytes())
    host_ent.update(profile_ent)
    host_file = work / "Teum.entitlements"
    host_file.write_bytes(plistlib.dumps(host_ent))
    sign = ("codesign", "--force", "--sign", cert, "--options", "runtime")
    run(*sign, "--identifier", INFO["CFBundleIdentifier"] + ".engine", "--entitlements",
        MAC / "Engine.entitlements", engine)
    run(*sign, "--entitlements", host_file, app)
    check_signature(engine, plistlib.loads((MAC / "Engine.entitlements").read_bytes()), team)
    check_signature(app, host_ent, team)

    pkg = work / ("Teum.pkg" if installer else "Teum-stage.pkg")
    args = ["--sign", installer] if installer else []
    run("productbuild", *args, "--component", app, "/Applications", pkg)
    if installer:
        status = read("pkgutil", "--check-signature", pkg)
        require(installer in status, "Unexpected installer signature")
    expanded = work / "expanded"
    run("pkgutil", "--expand-full", pkg, expanded)
    products = list(expanded.glob("*/Payload/Teum.app"))
    require(len(products) == 1, "Expected one Teum.app in the installer payload")
    check_signature(products[0], host_ent, team)
    check_signature(products[0] / "Contents/MacOS/teum-engine",
                    plistlib.loads((MAC / "Engine.entitlements").read_bytes()), team)

    dest = OUT / mode
    dest.mkdir(exist_ok=True)
    if (dest / app.name).exists():
        (dest / app.name).rename(work / "old.app")
    app.rename(dest / app.name)
    pkg.replace(dest / pkg.name)
    print("Distribution signed" if installer else "Ad hoc app and unsigned installer. Local validation only.")
    print(dest / pkg.name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=("stage", "package"))
    args = parser.parse_args()
    try:
        require(platform.system() == "Darwin" and platform.machine() == "arm64",
                "Run on an Apple Silicon Mac with Xcode")
        os.chdir(ROOT)
        OUT.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=OUT, prefix="work.") as scratch:
            build(args.mode, Path(scratch))
    except (ValueError, KeyError, IndexError, OSError, subprocess.SubprocessError) as exc:
        sys.exit(f"Mac App Store build failed. {exc}")
