#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

APP_NAME="PadTester"
DISPLAY_NAME="手柄测试"
BUILD="$HERE/build"
APP="${PADTESTER_APP_PATH:-$BUILD/$APP_NAME.app}"
ICNS="$BUILD/AppIcon.icns"
ICON_PNG="$BUILD/AppIcon.png"

typecheck_ok() {
    local swiftc="$1" sdk="$2" tmp
    tmp="$(mktemp -d)"
    cat > "$tmp/p.swift" <<'EOF'
import SwiftUI
struct Probe: View { @State private var x = 0; var body: some View { Text("\(x)") } }
EOF
    local rc=0
    "$swiftc" -typecheck -disable-sandbox -swift-version 5 \
        -target arm64-apple-macos13.0 -sdk "$sdk" "$tmp/p.swift" >/dev/null 2>&1 || rc=$?
    rm -rf "$tmp"
    return $rc
}

SWIFTC=""; SDK=""
for base in /Applications/Xcode.app /Applications/Xcode-beta.app; do
    cand_swiftc="$base/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/swiftc"
    cand_sdk="$base/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    [[ -x "$cand_swiftc" && -d "$cand_sdk" ]] || continue
    if typecheck_ok "$cand_swiftc" "$cand_sdk"; then
        SWIFTC="$cand_swiftc"; SDK="$cand_sdk"; break
    fi
done
if [[ -z "$SWIFTC" ]]; then
    echo "找不到能展开 SwiftUI 宏的工具链" >&2
    exit 1
fi
echo "工具链  $SWIFTC"

mkdir -p "$BUILD"

if [[ ! -f "$ICNS" || "tools/gen_icon.swift" -nt "$ICNS" ]]; then
    echo "生成图标…"
    "$SWIFTC" -O -disable-sandbox -target arm64-apple-macos13.0 -sdk "$SDK" \
        tools/gen_icon.swift -o "$BUILD/gen_icon" >/dev/null
    "$BUILD/gen_icon" "$ICON_PNG" >/dev/null
    mkdir -p "$BUILD/AppIcon.iconset"
    for spec in "16 icon_16x16.png" "32 icon_16x16@2x.png" "32 icon_32x32.png" "64 icon_32x32@2x.png" \
                "128 icon_128x128.png" "256 icon_128x128@2x.png" "256 icon_256x256.png" \
                "512 icon_256x256@2x.png" "512 icon_512x512.png" "1024 icon_512x512@2x.png"; do
        set -- $spec
        sips -z "$1" "$1" "$ICON_PNG" --out "$BUILD/AppIcon.iconset/$2" >/dev/null
    done
    iconutil -c icns "$BUILD/AppIcon.iconset" -o "$ICNS"
fi

echo "编译…"
STAGING="$(mktemp -d "$BUILD/.pad.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
BUILT="$STAGING/$APP_NAME.app"
mkdir -p "$BUILT/Contents/MacOS" "$BUILT/Contents/Resources"
cp Info.plist "$BUILT/Contents/Info.plist"
cp "$ICNS" "$BUILT/Contents/Resources/AppIcon.icns"
cp ../../SwiftUI/Resources/pad_cover.png "$BUILT/Contents/Resources/pad_cover.png"
printf 'APPL????' > "$BUILT/Contents/PkgInfo"

"$SWIFTC" -parse-as-library -disable-sandbox -swift-version 5 -O \
    -target arm64-apple-macos13.0 -sdk "$SDK" \
    -framework SwiftUI -framework AppKit -framework IOKit -framework GameController \
    Sources/*.swift -o "$BUILT/Contents/MacOS/$APP_NAME"

codesign --force --deep --sign - "$BUILT"
codesign --verify --strict "$BUILT"
if [[ -e "$APP" ]]; then mv "$APP" "$STAGING/previous.app"; fi
mv "$BUILT" "$APP"
printf '产物    %s\n' "$APP"

case "${1:-}" in
    --run) exec open "$APP" ;;
    --selftest) exec "$APP/Contents/MacOS/$APP_NAME" --selftest ;;
    --install)
        mkdir -p "$HOME/Applications"
        pkill -f "MacOS/$APP_NAME" 2>/dev/null || true
        ditto "$APP" "$HOME/Applications/$APP_NAME.app"
        codesign --verify --strict "$HOME/Applications/$APP_NAME.app"
        printf '已安装  %s\n' "$HOME/Applications/$APP_NAME.app"
        ;;
esac
