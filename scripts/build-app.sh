#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$PROJECT_DIR/dist/用量提示球.app"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$PROJECT_DIR/.build/UsageBall.iconset"

cd "$PROJECT_DIR"

# Optional overrides support machines using Command Line Tools rather than Xcode.
SWIFT_OPTIONS=()
if [[ -n "${USAGEBALL_SDK:-}" ]]; then
    SWIFT_OPTIONS+=(--sdk "$USAGEBALL_SDK")
fi
if [[ -n "${USAGEBALL_BUILD_SYSTEM:-}" ]]; then
    SWIFT_OPTIONS+=(--build-system "$USAGEBALL_BUILD_SYSTEM")
fi
if [[ "${USAGEBALL_DISABLE_BUILD_SANDBOX:-0}" == "1" ]]; then
    SWIFT_OPTIONS+=(--disable-sandbox)
fi
SWIFT_OPTIONS+=(--cache-path "$PROJECT_DIR/.build-cache" --scratch-path "$PROJECT_DIR/.build-native")

ARCH_BINARIES=()
for ARCH in arm64 x86_64; do
    swift build -c release --arch "$ARCH" "${SWIFT_OPTIONS[@]}"
    BIN_DIR="$(swift build -c release --arch "$ARCH" "${SWIFT_OPTIONS[@]}" --show-bin-path)"
    ARCH_BINARIES+=("$BIN_DIR/UsageBall")
done

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

lipo -create "${ARCH_BINARIES[@]}" -output "$MACOS_DIR/UsageBall"
cp "$PROJECT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

if [[ -n "${USAGEBALL_ICON:-}" ]]; then
    cp "$USAGEBALL_ICON" "$RESOURCES_DIR/AppIcon.icns"
else
    rm -rf "$ICONSET_DIR"
    ICON_OPTIONS=()
    if [[ -n "${USAGEBALL_SDK:-}" ]]; then
        ICON_OPTIONS+=(-sdk "$USAGEBALL_SDK")
    fi
    xcrun swift "${ICON_OPTIONS[@]}" "$PROJECT_DIR/scripts/make-icon.swift" "$ICONSET_DIR"
    iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
fi

codesign --force --deep --sign - "$APP_DIR"

echo "$APP_DIR"
