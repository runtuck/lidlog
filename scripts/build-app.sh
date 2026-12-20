#!/bin/bash
# Builds dist/Lidlog.app (universal if possible), the lidlog CLI, and a release zip with SHA-256 checksums.
# Ad hoc signed only. Never notarized. Usage: scripts/build-app.sh [--arch-native]
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="$(tr -d '[:space:]' < VERSION)"
DIST="dist"
APP="$DIST/Lidlog.app"
ARCH_FLAGS=(--arch arm64 --arch x86_64)
if [[ "${1:-}" == "--arch-native" ]]; then ARCH_FLAGS=(); fi

echo "==> Building Lidlog $VERSION"
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product LidlogApp
swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --product lidlog
BIN="$(swift build -c release ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/LidlogApp" "$APP/Contents/MacOS/Lidlog"
cp Sources/LidlogCore/Resources/ReasonCatalog.json "$APP/Contents/Resources/ReasonCatalog.json"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleDisplayName</key><string>Lidlog</string>
    <key>CFBundleExecutable</key><string>Lidlog</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>com.runtuck.lidlog</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>Lidlog</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>Copyright (c) 2026 runtuck. MIT License.</string>
    <key>NSSupportsAutomaticTermination</key><false/>
</dict>
</plist>
PLIST

# The CLI ships next to the app in the zip, with its catalog bundle.
rm -rf "$DIST/cli" && mkdir -p "$DIST/cli"
cp "$BIN/lidlog" "$DIST/cli/lidlog"
if [[ -d "$BIN/Lidlog_LidlogCore.bundle" ]]; then cp -R "$BIN/Lidlog_LidlogCore.bundle" "$DIST/cli/"; fi
# The app carries the CLI too, so Details > Settings can link it onto your PATH. It reads the app's
# Resources/ReasonCatalog.json.
mkdir -p "$APP/Contents/Helpers"
cp "$BIN/lidlog" "$APP/Contents/Helpers/lidlog"

echo "==> Ad hoc signing"
codesign --force --sign - --options runtime --timestamp=none "$DIST/cli/lidlog"
codesign --force --sign - --identifier com.runtuck.lidlog.cli --options runtime --timestamp=none "$APP/Contents/Helpers/lidlog"
codesign --force --sign - --options runtime --timestamp=none "$APP"
codesign --verify --strict --verbose=2 "$APP"

echo "==> Zipping"
ZIP="Lidlog-$VERSION.zip"
CLIZIP="lidlog-cli-$VERSION.zip"
rm -f "$DIST/$ZIP" "$DIST/$CLIZIP" "$DIST/SHA256SUMS.txt"
(cd "$DIST" && ditto -c -k --norsrc --noextattr --noqtn --keepParent Lidlog.app "$ZIP")
(cd "$DIST/cli" && ditto -c -k --norsrc --noextattr --noqtn . "../$CLIZIP")
(cd "$DIST" && shasum -a 256 "$ZIP" "$CLIZIP" > SHA256SUMS.txt)
cat "$DIST/SHA256SUMS.txt"
echo "==> Done: $APP"
