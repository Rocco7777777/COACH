#!/bin/bash
# Picks the Xcode on a GitHub Mac.
set -e
ls /Applications | grep Xcode
# App Store Connect only accepts builds made with the iOS 26 SDK (Xcode 26) or later
XC=$(ls -d /Applications/Xcode_26*.app | sort -V | tail -1)
sudo xcode-select -s "$XC"
xcodebuild -version
xcrun simctl list runtimes | grep -i ios || true
