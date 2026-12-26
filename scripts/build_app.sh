#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/LinkFlow.app"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICNS_FILE="$BUILD_DIR/AppIcon.icns"

echo "==> 1. Running LinkFlowSelfTest..."
cd "$ROOT_DIR"
swift run LinkFlowSelfTest

echo "==> 2. Building release binary..."
swift build -c release
BIN_PATH="$(swift build -c release --show-bin-path)/LinkFlow"

echo "==> 3. Generating AppIcon.icns..."
mkdir -p "$BUILD_DIR"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_FILE"

echo "==> 4. Assembling LinkFlow.app bundle..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/LinkFlow"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ICNS_FILE" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
chmod +x "$APP_BUNDLE/Contents/MacOS/LinkFlow"

SIGN_IDENTITY="${LINKFLOW_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    CERT_HASH="$(security find-certificate -c "LinkFlow Code Signing" -a -Z 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}')"
    if [[ -n "$CERT_HASH" ]]; then
        SIGN_IDENTITY="$CERT_HASH"
    else
        SIGN_IDENTITY="-"
    fi
fi

if [[ "$SIGN_IDENTITY" == "-" ]]; then
    echo "==> 5. Ad-hoc codesigning LinkFlow.app..."
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    echo "==> 5. Codesigning LinkFlow.app with fixed certificate ($SIGN_IDENTITY)..."
    codesign --force --deep --sign "$SIGN_IDENTITY" --identifier com.linkflow.app "$APP_BUNDLE"
fi
codesign --verify --deep --strict "$APP_BUNDLE"
codesign -dr - "$APP_BUNDLE"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")"
ZIP_ARCHIVE="$BUILD_DIR/LinkFlow-${VERSION}-macOS-arm64.zip"
rm -f "$ZIP_ARCHIVE"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_ARCHIVE"

echo "==> Built: $APP_BUNDLE"
echo "==> Archive: $ZIP_ARCHIVE"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> 6. Installing to /Applications/LinkFlow.app..."
    pkill -x LinkFlow 2>/dev/null || true
    sleep 0.4
    rm -rf "/Applications/LinkFlow.app"
    cp -R "$APP_BUNDLE" "/Applications/LinkFlow.app"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/LinkFlow.app"
    echo "==> Installed and registered with LaunchServices: /Applications/LinkFlow.app"
fi
