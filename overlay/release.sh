#!/bin/sh
# Release build of Cobbler for sharing: universal, Developer ID signed, notarized, stapled, zipped.
#
# One-time setup (needs a paid Apple Developer Program membership):
#   1. Xcode → Settings → Accounts → add your Apple ID → Manage Certificates → "+" → Developer ID Application.
#   2. Create an app-specific password at https://account.apple.com (Sign-In and Security → App-Specific Passwords).
#   3. Store it for notarytool (TEAM_ID is the 10-character Team ID shown in your developer account):
#        xcrun notarytool store-credentials cobbler-notary --apple-id YOUR_APPLE_ID --team-id TEAM_ID
#      (it prompts for the app-specific password; nothing is stored in this repo)
# Then run:  overlay/release.sh [version]
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$HERE/.."
APP="$ROOT/Cobbler.app"
VERSION="${1:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || echo 1.0)}"
PROFILE="${NOTARY_PROFILE:-cobbler-notary}"

IDENTITY="$(security find-identity -v -p codesigning | grep 'Developer ID Application' | head -1 | sed -E 's/.*"(.*)".*/\1/')"
if [ -z "$IDENTITY" ]; then
  echo "No 'Developer ID Application' certificate found in your keychain. See the setup notes at the top of this script." >&2
  exit 1
fi

"$HERE/build.sh"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"

echo "Signing with: $IDENTITY"
xattr -cr "$APP"
codesign --force --deep --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

DIST="$ROOT/dist"; mkdir -p "$DIST"
ZIP="$DIST/Cobbler-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"

echo "Submitting to Apple notary service (usually 1–5 minutes)…"
xcrun notarytool submit "$ZIP" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$APP"
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"      # re-zip with the ticket stapled
spctl --assess --type execute --verbose=2 "$APP" && echo "Gatekeeper: accepted"
echo "Ready to share: $ZIP"
