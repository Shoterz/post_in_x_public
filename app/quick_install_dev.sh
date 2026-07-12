#!/usr/bin/env bash
# Dev install: no bundled Python. Uses venv and live scripts from the repo.
# LSEnvironment in Info.plist tells the app where to find scripts at runtime.
# Run this whenever you change Swift code. Python edits take effect immediately.

set -euo pipefail

APP_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$APP_DIR/.." && pwd)"
APP_NAME="PostInX"
DISPLAY_NAME="Post in X"
BUNDLE="$APP_DIR/.build/PostInX.app"
MACOS="$BUNDLE/Contents/MacOS"
RESOURCES="$BUNDLE/Contents/Resources"
ICON_SRC="$APP_DIR/build_assets/AppIcon.icns"
INSTALL_DST="/Applications/$DISPLAY_NAME.app"

step() { printf "\n\033[1;34m==> %s\033[0m\n" "$*"; }

if [ -x "$ROOT/venv/bin/python" ]; then
    PYTHON_BIN="$ROOT/venv/bin/python"
else
    PYTHON_BIN="$(command -v python3 || echo "/usr/bin/python3")"
fi

step "swift build (release)"
cd "$APP_DIR"
swift build -c release

step "create .app bundle"
rm -rf "$BUNDLE"
mkdir -p "$MACOS" "$RESOURCES"
cp "$APP_DIR/.build/release/$APP_NAME" "$MACOS/$APP_NAME"
chmod +x "$MACOS/$APP_NAME"

GIT_SHA=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo "dev")

cat > "$BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>com.shoterz.postinx</string>
    <key>CFBundleName</key><string>$DISPLAY_NAME</string>
    <key>CFBundleDisplayName</key><string>$DISPLAY_NAME</string>
    <key>CFBundleVersion</key><string>0.1.0+${GIT_SHA}</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSEnvironment</key>
    <dict>
        <key>POST_IN_X_DEV_ROOT</key>
        <string>$ROOT</string>
        <key>POST_IN_X_PYTHON</key>
        <string>$PYTHON_BIN</string>
    </dict>
</dict>
</plist>
EOF

if [ -f "$ICON_SRC" ]; then
    cp "$ICON_SRC" "$RESOURCES/AppIcon.icns"
fi

step "codesign (ad-hoc)"
codesign --sign - --force --deep "$BUNDLE"

step "install to /Applications"
rm -rf "$INSTALL_DST"
cp -R "$BUNDLE" "$INSTALL_DST"

printf "\n\033[1;32mInstalled → %s\033[0m\n" "$INSTALL_DST"
printf "Launch:  open '%s'\n" "$INSTALL_DST"
printf "Rebuild: bash '%s/quick_install_dev.sh'\n" "$APP_DIR"
