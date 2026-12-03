#!/bin/zsh
# Builds ShotClip, installs it to /Applications and starts it.
set -euo pipefail
cd "${0:A:h}"

swift build -c release
APP=build/ShotClip.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ShotClip "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"

pkill -x ShotClip 2>/dev/null || true
rm -rf /Applications/ShotClip.app
cp -R "$APP" /Applications/
open /Applications/ShotClip.app
echo "Installed /Applications/ShotClip.app"
