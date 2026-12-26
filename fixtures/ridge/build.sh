#!/usr/bin/env bash
# Builds Ridge, the made-up trail app of the pictures: mac/Ridge.app and ios/Ridge.app.
set -euo pipefail
cd "$(dirname "$0")"; ID=io.github.therogue76.ridge
plist(){ cat <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>$ID</string><key>CFBundleName</key><string>Ridge</string><key>CFBundleExecutable</key><string>Ridge</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>$1</dict></plist>
P
}
mac(){ mkdir -p mac/Ridge.app/Contents/MacOS; swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos15.0 Ridge.swift -o mac/Ridge.app/Contents/MacOS/Ridge; plist '<key>LSMinimumSystemVersion</key><string>15.0</string>' > mac/Ridge.app/Contents/Info.plist; codesign -s - -f mac/Ridge.app; }
ios(){ mkdir -p ios/Ridge.app; swiftc -O -swift-version 5 -parse-as-library -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" -target arm64-apple-ios18.0-simulator Ridge.swift -o ios/Ridge.app/Ridge; plist '<key>UILaunchScreen</key><dict/><key>UIDeviceFamily</key><array><integer>1</integer></array><key>LSRequiresIPhoneOS</key><true/><key>MinimumOSVersion</key><string>18.0</string>' > ios/Ridge.app/Info.plist; codesign -s - -f ios/Ridge.app; }
mac & a=$!; ios & b=$!; wait $a; wait $b
