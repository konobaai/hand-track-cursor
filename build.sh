#!/bin/zsh
# Builds and signs build/Hand Tuner.app
set -euo pipefail
cd "${0:A:h}"

swift build -c release --product HandTuner

app="build/Hand Tuner.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/HandTuner" "$app/Contents/MacOS/"

# A stable identity keeps macOS permissions across rebuilds; "-" (ad hoc) loses them.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
