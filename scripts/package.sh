#!/bin/bash
set -e

CONFIGURATION="${1:-release}"
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
APP_DIR="$BUILD_DIR/DuoLife.app"

echo "==> Building DuoLife in $CONFIGURATION mode..."
cd "$PROJECT_ROOT"
SDK_ARG=""
if [ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" ]; then
    SDK_ARG="--sdk /Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
fi
LINKER_ARGS=""
if [ "$CONFIGURATION" = "release" ]; then
    LINKER_ARGS="-Xlinker -dead_strip"
fi
swift build -c "$CONFIGURATION" $SDK_ARG $LINKER_ARGS

BINARY_PATH="$PROJECT_ROOT/.build/$CONFIGURATION/DuoLife"
if [ ! -f "$BINARY_PATH" ]; then
    echo "Error: Binary not found at $BINARY_PATH"
    exit 1
fi

echo "==> Creating macOS App bundle structure at $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BINARY_PATH" "$APP_DIR/Contents/MacOS/DuoLife"
if [ "$CONFIGURATION" = "release" ]; then
    echo "==> Stripping local symbols from release binary..."
    strip -x "$APP_DIR/Contents/MacOS/DuoLife"
fi
cp "$PROJECT_ROOT/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
if [ -f "$PROJECT_ROOT/Resources/AppIcon.icns" ]; then
    cp "$PROJECT_ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
fi
echo -n "APPL????" > "$APP_DIR/Contents/PkgInfo"

echo "==> Signing app bundle with ad-hoc signature..."
codesign --force --deep --sign - "$APP_DIR"

echo "==> DuoLife.app successfully packaged!"
echo "App location: $APP_DIR"
