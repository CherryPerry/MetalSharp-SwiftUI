#!/usr/bin/env bash
# Cloud Agent install checks for the SwiftUI launcher.
# The macOS image already ships Xcode, Swift, clang, and make.
set -euo pipefail

xcodebuild -version
swift --version
xcrun --sdk macosx --show-sdk-version
xcrun --find actool
clang --version
clang++ --version
make --version

python3 - <<'PY'
import re, subprocess, sys

def out(cmd):
    return subprocess.check_output(cmd, text=True, stderr=subprocess.STDOUT)

xcode = out(["xcodebuild", "-version"])
m = re.search(r"Xcode (\d+)", xcode)
if not m or int(m.group(1)) < 27:
    sys.exit("SwiftUI packaging needs Xcode 27 or later for Swift 6.4, the macOS 27 SDK, and actool.")

swift = out(["swift", "--version"])
m = re.search(r"Apple Swift version (\d+)\.(\d+)", swift)
if not m or (int(m.group(1)), int(m.group(2))) < (6, 4):
    sys.exit("SwiftUI Package.swift needs Swift 6.4 or later.")

sdk = out(["xcrun", "--sdk", "macosx", "--show-sdk-version"]).strip()
major = int(sdk.split(".", 1)[0])
if major < 27:
    sys.exit("SwiftUI targets the macOS 27 SDK.")

print("SwiftUI build tools are present.")
print("The launcher requires macOS 27 to run tests or the packaged app.")
print("Hosted macOS Cloud Agents currently run macOS 26, so compile and package can succeed while swift test and the app abort.")
PY
