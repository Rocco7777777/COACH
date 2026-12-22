#!/bin/bash
# Makes COACH.xcodeproj. usage (in ios/): bash ci/project.sh project.yml
set -e
# ready-made: seconds, while brew has to build it on an Intel Mac (5 min)
V=2.49.1
if curl -fsSL -o /tmp/xcodegen.zip "https://github.com/yonaskolb/XcodeGen/releases/download/$V/xcodegen.zip" \
  && echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  /tmp/xcodegen.zip" | shasum -a 256 -c -; then
  unzip -q -o /tmp/xcodegen.zip -d /tmp
  PATH="/tmp/xcodegen/bin:$PATH"
else
  brew install xcodegen
fi
xcodegen generate --spec "$1"
