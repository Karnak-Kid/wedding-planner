#!/usr/bin/env python3
"""Prepare the iPhone and Mac archives locally. Upload is a separate action."""

import argparse
import datetime
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "build/testflight"
BUNDLE = "studio.everafter.everafter"
PLATFORMS = {"ios": "iOS", "macos": "macOS"}


def check_mac_resources(contents):
    # Xcode re-signs the app and its code during distribution. A signature on
    # a codeless resource bundle survives that step with the wrong certificate.
    for bundle in (contents / "Resources").glob("*.bundle"):
        metadata = bundle / "Contents" / "Info.plist"
        if not metadata.exists():
            continue
        if plistlib.loads(metadata.read_bytes()).get("CFBundleExecutable"):
            continue
        if (metadata.parent / "_CodeSignature").exists():
            sys.exit(f"{bundle.name} has its own signature. Check Runner's signing settings.")


def validate(archive, platform, team):
    props = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    app = archive / "Products" / props["ApplicationPath"]
    mac = platform == "macos"
    contents = app / "Contents" if mac else app
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != BUNDLE or props["CFBundleIdentifier"] != BUNDLE:
        sys.exit(f"Unexpected bundle ID in {archive}")
    if mac and not info.get("LSApplicationCategoryType"):
        sys.exit("Missing Mac application category.")
    if mac:
        check_mac_resources(contents)
    if team:
        if props.get("Team") != team or not props.get("SigningIdentity"):
            sys.exit(f"Unexpected signing team in {archive}")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        if not mac:
            profile = plistlib.loads(subprocess.check_output(
                ["security", "cms", "-D", "-i", app / "embedded.mobileprovision"]
            ))
            if profile.get("LocalProvision"):
                sys.exit("Xcode signed with a free Personal Team. Refresh the enrolled account in Xcode.")
            if team not in profile.get("TeamIdentifier", []):
                sys.exit("Wrong provisioning team for iOS.")
    elif props.get("Team") or props.get("SigningIdentity"):
        sys.exit(f"Unexpected signing identity in local check of {archive}")

    binaries = contents / "MacOS" if mac else contents
    frameworks = contents / "Frameworks"
    engine = "FlutterMacOS" if mac else "Flutter"
    archs = ["arm64", "x86_64"] if mac else ["arm64"]
    for binary in (binaries / info["CFBundleExecutable"],
                   frameworks / "App.framework/App",
                   frameworks / f"{engine}.framework" / engine):
        subprocess.run(["xcrun", "lipo", binary, "-verify_arch", *archs], check=True)

    # Scan only packaged resources. Never open a user's plan or host configuration.
    for file in app.rglob("*"):
        if file.is_symlink() or not file.is_file():
            continue
        if (file.name.lower() in {"host-code.txt", "plan.json", "plan.json.new", "secrets.json", ".env"}
                or re.search(rb"E[AV]1\.[A-Za-z0-9_-]{32,}", file.read_bytes())):
            sys.exit(f"Possible private data in {archive.name}, see {file.relative_to(app)}")
    return info["CFBundleShortVersionString"], info["CFBundleVersion"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--team", help="Paid Apple Developer team ID. Omit for unsigned checks.")
    parser.add_argument("--platform", choices=PLATFORMS, help="Rebuild just one platform.")
    parser.add_argument("--build-number", type=int, help="Override the Flutter build number.")
    args = parser.parse_args()
    if args.team is not None and not re.fullmatch("[A-Z0-9]{10}", args.team):
        parser.error("Expected a ten-character Apple team ID.")
    if args.build_number is not None and args.build_number < 1:
        parser.error("Build numbers must be positive.")

    os.chdir(ROOT)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    out = OUTPUT / "signed" / stamp if args.team else OUTPUT / "preflight"
    out.mkdir(parents=True, exist_ok=True)
    versions = set()
    for platform, display_name in PLATFORMS.items():
        if args.platform and platform != args.platform:
            continue
        print(f"Preparing {display_name}…", flush=True)
        config = ["flutter", "build", platform, "--config-only", "--release", "--no-pub"]
        if platform == "ios":
            config.append("--no-codesign")
        if args.build_number:
            config.append(f"--build-number={args.build_number}")
        subprocess.run(config, check=True)
        archive = out / f"Everafter-{platform}.xcarchive"
        cmd = ["xcodebuild", "-workspace", f"{platform}/Runner.xcworkspace",
               "-scheme", "Runner", "-configuration", "Release",
               "-destination", f"generic/platform={display_name}",
               "-derivedDataPath", OUTPUT / "derived" / platform,
               "-archivePath", archive, "-quiet", "archive"]
        if args.team:
            cmd.append("-allowProvisioningUpdates")
            if platform == "macos":
                cmd.extend([f"EVERAFTER_MAC_TEAM={args.team}",
                            "EVERAFTER_MAC_IDENTITY=Apple Development"])
            else:
                cmd.append(f"DEVELOPMENT_TEAM={args.team}")
        else:
            cmd.extend(["CODE_SIGNING_ALLOWED=NO", "DEVELOPMENT_TEAM="])
        subprocess.run(cmd, check=True)
        version, build = validate(archive, platform, args.team)
        versions.add((version, build))
        if args.build_number and str(args.build_number) != build:
            sys.exit(f"{display_name} used an unexpected build number.")
        print(f"Checked {display_name} {version} ({build}) in {archive}", flush=True)
    if len(versions) != 1:
        sys.exit("The two archives have different versions. Check the Flutter build settings.")
    print("Ready for Xcode Organizer. Nothing uploaded." if args.team else
          "Unsigned checks passed. Rebuild with --team before distributing.")


if __name__ == "__main__":
    main()
