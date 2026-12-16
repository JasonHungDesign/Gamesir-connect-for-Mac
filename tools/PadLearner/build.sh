#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
app="build/PadLearner.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
mkdir -p "$app/Contents/Helpers"
helper="$PWD/$app/Contents/Helpers/GameSir Connect.app"
if [[ "${SKIP_HELPER:-0}" != 1 || ! -d "$helper" ]]; then
    GAMESIR_APP_PATH="$helper" bash ../../SwiftUI/build.sh
fi
codesign --verify --strict "$helper"
python3 filter_catalog.py
codesign --force --sign - "$helper"
codesign --verify --strict "$helper"
cp Info.plist "$app/Contents/"
mkdir -p build/AppIcon.iconset
for n in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [[ $scale == 2 ]]; then suffix="@2x"; fi
    size=$((n*scale))
    sips -z "$size" "$size" ../../SwiftUI/Resources/AppIcon.png --out "build/AppIcon.iconset/icon_${n}x${n}${suffix}.png" >/dev/null
  done
done
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
xcrun swiftc -parse-as-library -swift-version 5 -O -target arm64-apple-macos13.0 -sdk "$(xcrun --show-sdk-path)" *.swift -o "$app/Contents/MacOS/PadLearner"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/PadLearner" --selftest
