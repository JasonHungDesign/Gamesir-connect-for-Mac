#!/usr/bin/env bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"

PLIST="$HERE/Info.plist"
APP_NAME="$(/usr/libexec/PlistBuddy -c "Print :CFBundleName" "$PLIST")"
EXECUTABLE="$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" "$PLIST")"
BUILD="$HERE/build"
APP="${GAMESIR_APP_PATH:-$BUILD/$APP_NAME.app}"
ICNS="$BUILD/AppIcon.icns"
ICON_SOURCE="$HERE/Resources/AppIcon.png"

# ── 工具链探测：Xcode-beta 的 swift-plugin-server 在受限环境会挂，必须实跑 typecheck 验证 ──
typecheck_ok() {
    local swiftc="$1" sdk="$2" tmp
    tmp="$(mktemp -d)"
    cat > "$tmp/p.swift" <<'EOF'
import SwiftUI
struct Probe: View { @State private var x = 0; var body: some View { Text("\(x)") } }
EOF
    local rc=0
    # 受限环境里 swift-plugin-server 会被沙箱拦死，-disable-sandbox 让它能起来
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

mkdir -p "$BUILD" "$(dirname "$APP")"

# ── 图标 ──
if [[ ! -f "$ICNS" || "$ICON_SOURCE" -nt "$ICNS" || "$HERE/build.sh" -nt "$ICNS" ]]; then
    echo "转换应用图标…"
    mkdir -p "$BUILD/AppIcon.iconset"
    emit() {
        local size="$1" name="$2"
        if [[ "$size" == 256 ]]; then
            cp "$ICON_SOURCE" "$BUILD/AppIcon.iconset/$name"
        else
            sips -z "$size" "$size" "$ICON_SOURCE" --out "$BUILD/AppIcon.iconset/$name" >/dev/null
        fi
    }
    emit 16   icon_16x16.png
    emit 32   icon_16x16@2x.png
    emit 32   icon_32x32.png
    emit 64   icon_32x32@2x.png
    emit 128  icon_128x128.png
    emit 256  icon_128x128@2x.png
    emit 256  icon_256x256.png
    emit 512  icon_256x256@2x.png
    emit 512  icon_512x512.png
    emit 1024 icon_512x512@2x.png
    iconutil -c icns "$BUILD/AppIcon.iconset" -o "$ICNS"
fi

# ── 编译 ──
echo "编译…"
STAGING="$(mktemp -d "$(dirname "$APP")/.gamesir-build.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
BUILT_APP="$STAGING/$APP_NAME.app"
mkdir -p "$BUILT_APP/Contents/MacOS" "$BUILT_APP/Contents/Resources"
cp "$PLIST" "$BUILT_APP/Contents/Info.plist"
cp "$ICNS" "$BUILT_APP/Contents/Resources/AppIcon.icns"
cp Resources/pad_cover.png "$BUILT_APP/Contents/Resources/pad_cover.png"
cp Resources/driver_l10n.json "$BUILT_APP/Contents/Resources/driver_l10n.json"
cp Resources/controller-identities.json "$BUILT_APP/Contents/Resources/controller-identities.json"
DEVELOPER_DIR="${SDK%/Platforms/*}" xcrun actool --compile "$BUILT_APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 13.0 Resources/Brand.xcassets
ditto Resources/ControllerArt "$BUILT_APP/Contents/Resources/ControllerArt"
for artwork in Resources/*Art; do
    [[ -f "$artwork/parts.json" ]] || continue
    ditto "$artwork" "$BUILT_APP/Contents/Resources/${artwork##*/}"
done
printf 'APPL????' > "$BUILT_APP/Contents/PkgInfo"

"$SWIFTC" -parse-as-library -disable-sandbox -swift-version 5 -O \
    -target arm64-apple-macos13.0 -sdk "$SDK" \
    -framework SwiftUI -framework AppKit -framework IOKit -framework CoreGraphics \
    Sources/*.swift -o "$BUILT_APP/Contents/MacOS/$EXECUTABLE"

if [[ -n "${GAMESIR_SIGN_IDENTITY:-}" ]]; then
    codesign --force --sign "$GAMESIR_SIGN_IDENTITY" --options runtime --timestamp "$BUILT_APP"
else
    codesign --force --sign - "$BUILT_APP"
fi
codesign --verify --strict "$BUILT_APP"
if [[ -e "$APP" ]]; then mv "$APP" "$STAGING/previous.app"; fi
if ! mv "$BUILT_APP" "$APP"; then
    if [[ -e "$STAGING/previous.app" ]]; then mv "$STAGING/previous.app" "$APP"; fi
    exit 1
fi
printf '产物    %s\n' "$APP"

# ── 测试小工具（截图 / 点击 / 窗口定位），build/ 被清掉时补编译 ──
build_tool() {
    local name="$1" src="$2"
    [[ -x "$BUILD/$name" && "$src" -ot "$BUILD/$name" ]] && return 0
    [[ -f "$src" ]] || return 0
    "$SWIFTC" -O -disable-sandbox -target arm64-apple-macos13.0 -sdk "$SDK" "$src" -o "$BUILD/$name" >/dev/null 2>&1 || true
}
build_tool activate tools/activate.swift
build_tool click    tools/click.swift
build_tool clickpid tools/clickpid.swift
build_tool winshot  tools/winshot.swift

# ── 可选动作 ──
case "${1:-}" in
    --selftest)
        exec "$APP/Contents/MacOS/$EXECUTABLE" --selftest
        ;;
    --probe)
        exec "$APP/Contents/MacOS/$EXECUTABLE" --probe
        ;;
    --install)
        mkdir -p "$HOME/Applications"
        install_target="$HOME/Applications/$APP_NAME.app"
        if [[ "$APP" != "$install_target" ]]; then
            ditto "$APP" "$install_target"
        fi
        codesign --verify --strict "$install_target"
        printf '已安装  %s\n' "$install_target"
        ;;
    --run)
        open "$APP"
        ;;
esac
