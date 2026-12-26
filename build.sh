#!/bin/zsh
# Builds and signs build/Hand Track Cursor.app
set -euo pipefail
cd "${0:A:h}"

swift build -c release --product HandTrackCursor

app="build/Hand Track Cursor.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/HandTrackCursor" "$app/Contents/MacOS/"

# A stable identity keeps macOS permissions across rebuilds; "-" (ad hoc) loses them.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
