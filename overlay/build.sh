#!/bin/sh
# Builds "Cobbler.app" next to this script's parent folder. Requires Xcode command line tools.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../Cobbler.app"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cat > "$OUT/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Cobbler</string>
  <key>CFBundleDisplayName</key><string>Cobbler</string>
  <key>CFBundleIdentifier</key><string>local.cobbler</string>
  <key>CFBundleVersion</key><string>1.2</string>
  <key>CFBundleShortVersionString</key><string>1.2</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleExecutable</key><string>Cobbler</string>
  <key>CFBundleIconFile</key><string>Cobbler</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
# App icon: rendered from make-icon.swift (vector, every size), cached next to the source
if [ ! -f "$HERE/Cobbler.icns" ] || [ "$HERE/make-icon.swift" -nt "$HERE/Cobbler.icns" ]; then
  swift "$HERE/make-icon.swift" "$HERE/Cobbler.iconset"
  iconutil -c icns "$HERE/Cobbler.iconset" -o "$HERE/Cobbler.icns"
  rm -rf "$HERE/Cobbler.iconset"
fi
cp "$HERE/Cobbler.icns" "$OUT/Contents/Resources/Cobbler.icns"
# Universal binary: Apple silicon + Intel
TMP="$(mktemp -d)"
swiftc -O -swift-version 5 -target arm64-apple-macosx13.0  -framework AppKit -framework ScreenCaptureKit "$HERE/main.swift" -o "$TMP/arm64"
swiftc -O -swift-version 5 -target x86_64-apple-macosx13.0 -framework AppKit -framework ScreenCaptureKit "$HERE/main.swift" -o "$TMP/x86_64"
lipo -create "$TMP/arm64" "$TMP/x86_64" -output "$OUT/Contents/MacOS/Cobbler"
rm -rf "$TMP"
xattr -cr "$OUT" 2>/dev/null || true
# Sign with the local self-signed identity when it exists (stable identity, so macOS keeps the Screen Recording
# permission across rebuilds); otherwise ad-hoc. Release builds are signed by release.sh with a Developer ID instead.
SIGN_ID="${COBBLER_SIGN_ID:-Cobbler Local Signing}"
if security find-identity -v -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
  codesign --force --sign "$SIGN_ID" "$OUT" >/dev/null 2>&1 && echo "Signed with: $SIGN_ID" || codesign --force --sign - "$OUT" >/dev/null 2>&1 || true
else
  codesign --force --sign - "$OUT" >/dev/null 2>&1 || true
fi
echo "Built: $OUT"
