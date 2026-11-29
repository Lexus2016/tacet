#!/usr/bin/env python3
"""Build a neutral, non-shipping canvas for actual keyboard screenshots.
Зібрати нейтральне поле для справжніх знімків клавіатури; воно не входить до продукту.
"""
from pathlib import Path
import subprocess
import plistlib
import argparse

parser = argparse.ArgumentParser()
parser.add_argument("--output", type=Path, default=Path("/tmp/TacetStoreCapture84.app"))
args = parser.parse_args()
repo = Path(__file__).resolve().parents[1]
app = args.output
app.mkdir(parents=True, exist_ok=True)
info = {"CFBundleIdentifier": "ua.rawira.tacet.StoreCapture84", "CFBundleName": "Capture canvas", "CFBundleExecutable": "StoreCapture", "CFBundleVersion": "1", "CFBundleShortVersionString": "1.0", "CFBundlePackageType": "APPL", "LSRequiresIPhoneOS": True, "UILaunchScreen": {}, "UIDeviceFamily": [1], "UIRequiresFullScreen": True}
(app / "Info.plist").write_bytes(plistlib.dumps(info))
sdk = subprocess.check_output(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"], text=True).strip()
subprocess.run(["xcrun", "swiftc", "-O", "-parse-as-library", "-sdk", sdk, "-target", "arm64-apple-ios17.0-simulator", str(repo / "marketing/app-store84/capture/StoreCapture.swift"), "-o", str(app / "StoreCapture")], check=True)
subprocess.run(["codesign", "--force", "--sign", "-", str(app)], check=True)
print(app)
