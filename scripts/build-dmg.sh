#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$PROJECT_DIR/dist"
APP_DIR="$DIST_DIR/用量提示球.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PROJECT_DIR/Resources/Info.plist")
DMG_NAME="用量提示球-$VERSION-universal.dmg"
FINAL_DMG="$DIST_DIR/$DMG_NAME"
STAGING_DIR="$PROJECT_DIR/.build/dmg-stage"
RW_DMG="$PROJECT_DIR/.build/用量提示球-rw.dmg"
MOUNT_DIR="$(mktemp -d /private/tmp/usageball-dmg-mount.XXXXXX)"
BACKGROUND_DIR="$STAGING_DIR/.background"
MOUNTED=0

cleanup() {
    if [[ "$MOUNTED" == "1" ]]; then
        hdiutil detach "$MOUNT_DIR" -quiet || true
    fi
    rmdir "$MOUNT_DIR" 2>/dev/null || true
}
trap cleanup EXIT

cd "$PROJECT_DIR"
bash "$PROJECT_DIR/scripts/build-app.sh"

rm -rf "$STAGING_DIR" "$RW_DMG" "$FINAL_DMG"
mkdir -p "$BACKGROUND_DIR"

ditto "$APP_DIR" "$STAGING_DIR/用量提示球.app"
ln -s /Applications "$STAGING_DIR/Applications"
if [[ "${USAGEBALL_DMG_LAYOUT:-1}" == "0" ]]; then
    # A headless build does not open or automate Finder.
    hdiutil create -volname "用量提示球" -srcfolder "$STAGING_DIR" \
        -format UDZO -ov -o "$FINAL_DMG" -quiet
    rm -rf "$STAGING_DIR"
    echo "$FINAL_DMG"
    exit 0
fi
ICON_OPTIONS=()
if [[ -n "${USAGEBALL_SDK:-}" ]]; then
    ICON_OPTIONS+=(-sdk "$USAGEBALL_SDK")
fi
xcrun swift "${ICON_OPTIONS[@]}" \
    "$PROJECT_DIR/scripts/make-dmg-background.swift" \
    "$BACKGROUND_DIR/background.png"

hdiutil create \
    -volname "用量提示球" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDRW \
    "$RW_DMG" \
    -quiet

hdiutil attach \
    "$RW_DMG" \
    -readwrite \
    -noverify \
    -noautoopen \
    -mountpoint "$MOUNT_DIR" \
    -quiet
MOUNTED=1

osascript <<APPLESCRIPT
set diskFolder to POSIX file "$MOUNT_DIR" as alias
set backgroundFile to POSIX file "$MOUNT_DIR/.background/background.png" as alias
tell application "Finder"
    open diskFolder
    delay 1
    set dmgWindow to container window of diskFolder
    set current view of dmgWindow to icon view
    set toolbar visible of dmgWindow to false
    set statusbar visible of dmgWindow to false
    set pathbar visible of dmgWindow to false
    set bounds of dmgWindow to {180, 180, 840, 580}
    set arrangement of icon view options of dmgWindow to not arranged
    set icon size of icon view options of dmgWindow to 96
    set text size of icon view options of dmgWindow to 13
    set background picture of icon view options of dmgWindow to backgroundFile
    set position of item "用量提示球.app" of diskFolder to {190, 220}
    set position of item "Applications" of diskFolder to {470, 220}
    update diskFolder without registering applications
    delay 1
    close dmgWindow
    open diskFolder
    delay 1
end tell
APPLESCRIPT

sync
hdiutil detach "$MOUNT_DIR" -quiet
MOUNTED=0

hdiutil convert \
    "$RW_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -ov \
    -o "$FINAL_DMG" \
    -quiet

rm -rf "$STAGING_DIR" "$RW_DMG"
echo "$FINAL_DMG"
