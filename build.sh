#!/bin/zsh
# Builds and signs build/Hand Track Cursor.app
set -euo pipefail
cd "${0:A:h}"

swift build -c release --product HandTrackCursor

app="build/Hand Track Cursor.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
cp "$(swift build -c release --show-bin-path)/HandTrackCursor" "$app/Contents/MacOS/"

cp Resources/*.svg "$app/Contents/Resources/"
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$app/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 26.0 \
    --output-partial-info-plist "$PWD/build/icon.plist" --errors --warnings >&2

# A stable identity keeps macOS permissions across rebuilds; "-" (ad hoc) loses them.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $app"
