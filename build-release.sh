#!/bin/bash

# VCDR Release Build Script
# Archives, Developer ID-signs, notarizes and staples the app, then packages a DMG
# that launches on any Mac — not just the ones in a development provisioning profile.

set -euo pipefail

NOTARY_PROFILE="${NOTARY_PROFILE:-vcdr-notary}"
NOTARIZE=1
VERSION=""
USAGE="Usage: $0 --version <x.y.z> [--skip-notarization]"

while [ $# -gt 0 ]; do
    case "$1" in
        --skip-notarization) NOTARIZE=0 ;;
        --version) VERSION="${2:-}"; shift ;;
        *) echo "Unknown option: $1"; echo "$USAGE"; exit 1 ;;
    esac
    shift
done
[ -n "$VERSION" ] || { echo "❌ --version is required."; echo "$USAGE"; exit 1; }

# Sparkle offers an update only when CFBundleVersion grows, so the build number is
# the commit count: it grows with every commit on the release branch. A release must
# be exactly a commit, or two different builds could carry one number.
if [ "$NOTARIZE" = 1 ] && [ -n "$(git status --porcelain)" ]; then
    echo "❌ The working tree has changes. Commit them, or pass --skip-notarization for a local build."
    exit 1
fi
BUILD_NUMBER=$(git rev-list --count HEAD)
BUILD_DIR="$(mktemp -d)"
ARCHIVE="$BUILD_DIR/VCDR.xcarchive"
EXPORT_DIR="$BUILD_DIR/export"
APP="$EXPORT_DIR/VCDR.app"
VOLNAME="VCDR"
TEAM_ID=$(/usr/libexec/PlistBuddy -c 'Print :teamID' ExportOptions.plist)

# An unnotarized build gets a different file name so it cannot be mistaken for a
# release later: Gatekeeper on macOS 15 refuses it with "cannot be opened".
if [ "$NOTARIZE" = 1 ]; then
    DMG_OUTPUT="$HOME/Desktop/vcdr.dmg"
else
    DMG_OUTPUT="$HOME/Desktop/vcdr-unnotarized.dmg"
fi

# Missing credentials fail here in seconds instead of after a multi-minute archive.
if [ "$NOTARIZE" = 1 ] && ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" >/dev/null 2>&1; then
    echo "❌ No notary credentials stored under keychain profile '$NOTARY_PROFILE'."
    echo "   Store them once (prompts for an app-specific password from account.apple.com):"
    echo "     xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <apple-id> --team-id $TEAM_ID"
    echo "   Or pass --skip-notarization for a local-only build."
    exit 1
fi

trap 'rm -rf "$BUILD_DIR"' EXIT

# Archiving clears ONLY_ACTIVE_ARCH, so it would also build x86_64 — which FluidAudio
# does not compile for. The transcription path is ANE-optimized CoreML anyway, so an
# Intel slice would be dead weight even if it built.
echo "🔨 Archiving VCDR $VERSION ($BUILD_NUMBER, arm64)..."
xcodebuild -scheme vcdr-mac -configuration Release -destination 'platform=macOS' \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    -archivePath "$ARCHIVE" archive

echo ""
echo "✍️  Exporting with Developer ID signing..."
# -allowProvisioningUpdates authorizes xcodebuild to reach the developer portal and
# fetch the Developer ID profile. Without it, automatic signing fails from the CLI
# with "No profiles for ... were found" even when the certificate is installed.
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
    -exportOptionsPlist ExportOptions.plist \
    -exportPath "$EXPORT_DIR" \
    -allowProvisioningUpdates

# An Apple Development signature or a lingering get-task-allow means the export
# silently fell back to a development identity, which is exactly the failure this
# script exists to prevent. Refuse to package it.
echo ""
echo "🔍 Verifying signature..."
# Captured into variables rather than piped into grep -q: under `set -o pipefail`, the
# early exit of grep -q sends SIGPIPE to codesign and the pipeline reports failure even
# when the pattern matched.
SIG_INFO=$(codesign -dvvv "$APP" 2>&1)
ENTITLEMENTS=$(codesign --display --entitlements - --xml "$APP" 2>/dev/null)

if ! printf '%s' "$SIG_INFO" | grep -q "Authority=Developer ID Application"; then
    echo "❌ Not signed with a Developer ID Application certificate."
    printf '%s\n' "$SIG_INFO" | grep "Authority=" || true
    exit 1
fi
if printf '%s' "$ENTITLEMENTS" | grep -q "get-task-allow"; then
    echo "❌ Export still carries get-task-allow (debug entitlement)."
    exit 1
fi
codesign --verify --strict --deep "$APP"
echo "✅ Developer ID signature verified"

# Notarization needs every Mach-O file in the bundle signed with Developer ID, with the
# hardened runtime and a secure timestamp. A binary Xcode's export did not re-sign
# (the MediaRemote dylib sits in Resources, where Xcode does not treat it as code)
# would fail notarization with an error far from its cause, so name it here.
echo ""
echo "🔍 Verifying every binary in the bundle..."
UNSIGNED=0
while IFS= read -r -d '' FILE; do
    file -b "$FILE" | grep -q "Mach-O" || continue
    INFO=$(codesign -dvvv "$FILE" 2>&1 || true)
    if ! printf '%s' "$INFO" | grep -q "Authority=Developer ID Application" \
        || ! printf '%s' "$INFO" | grep -q "flags=.*runtime" \
        || ! printf '%s' "$INFO" | grep -q "^Timestamp="; then
        echo "❌ ${FILE#$EXPORT_DIR/}: not Developer ID with hardened runtime and a timestamp"
        UNSIGNED=1
    fi
done < <(find "$APP" -type f -print0)
[ "$UNSIGNED" = 0 ] || exit 1
echo "✅ Every binary is Developer ID signed"

# Notarize the app itself so the ticket travels with it once the user drags it out
# of the DMG. Stapling only the DMG would leave the installed copy needing an
# online Gatekeeper check on first launch.
if [ "$NOTARIZE" = 1 ]; then
    echo ""
    echo "📤 Notarizing app (this can take a few minutes)..."
    ditto -c -k --keepParent "$APP" "$BUILD_DIR/VCDR.zip"
    xcrun notarytool submit "$BUILD_DIR/VCDR.zip" \
        --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    # "Accepted" from notarytool is not enough: the assessment must read
    # "Notarized Developer ID", or the installed app will still be refused.
    APP_ASSESSMENT=$(spctl -a -t exec -vv "$APP" 2>&1)
    printf '%s\n' "$APP_ASSESSMENT"
    printf '%s' "$APP_ASSESSMENT" | grep -q "source=Notarized Developer ID" \
        || { echo "❌ App is not assessed as Notarized Developer ID."; exit 1; }
else
    echo ""
    echo "⏭️  Skipping notarization (--skip-notarization)"
fi

# A drag-installable DMG needs the app and an /Applications symlink sitting side by
# side, plus a window layout that Finder records into the image's .DS_Store. Finder can
# only write that to a mounted read/write image, so build UDRW and compress afterwards.
echo ""
echo "💾 Creating DMG installer..."
STAGING="$BUILD_DIR/dmg-staging"
RW_DMG="$BUILD_DIR/VCDR-rw.dmg"

mkdir -p "$STAGING/.background"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
cp dmg-assets/background.tiff "$STAGING/.background/background.tiff"

# The paired-resolution TIFF and the volume icon are committed under dmg-assets/ rather
# than generated here, so a release build needs nothing beyond Xcode.
cp dmg-assets/VolumeIcon.icns "$STAGING/.VolumeIcon.icns"

# A stale mount from an interrupted earlier run would make Finder lay out the wrong disk.
if [ -d "/Volumes/$VOLNAME" ]; then
    hdiutil detach "/Volumes/$VOLNAME" -force
fi

rm -f "$DMG_OUTPUT"
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGING" -ov \
    -format UDRW -fs HFS+ "$RW_DMG"

DEV=$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" \
    | grep '^/dev/' | head -1 | awk '{print $1}')
trap 'hdiutil detach "$DEV" -force >/dev/null 2>&1 || true; rm -rf "$BUILD_DIR"' EXIT

# Finder is the only thing that writes icon positions, so this drives it by Apple event.
# The terminal running this script needs Automation permission for Finder.
osascript <<APPLESCRIPT
tell application "Finder"
    tell disk "$VOLNAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 800, 520}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 128
        set text size of opts to 12
        set background picture of opts to file ".background:background.tiff"
        set position of item "VCDR.app" of container window to {150, 190}
        set position of item "Applications" of container window to {450, 190}
        close
        open
        update without registering applications
        delay 2
    end tell
end tell
APPLESCRIPT

SetFile -a C "/Volumes/$VOLNAME"

sync
hdiutil detach "$DEV"
trap 'rm -rf "$BUILD_DIR"' EXIT

hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_OUTPUT"

# Gatekeeper evaluates the disk image by its own signature before it looks at the
# notarization ticket; an unsigned DMG is reported as "no usable signature".
SIGNING_IDENTITY=$(printf '%s\n' "$SIG_INFO" | sed -n 's/^Authority=\(Developer ID Application:.*\)$/\1/p' | head -1)
codesign --sign "$SIGNING_IDENTITY" --timestamp "$DMG_OUTPUT"

if [ "$NOTARIZE" = 1 ]; then
    echo ""
    echo "📤 Notarizing DMG..."
    xcrun notarytool submit "$DMG_OUTPUT" \
        --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_OUTPUT"

    echo ""
    echo "🔍 Final Gatekeeper assessment..."
    DMG_ASSESSMENT=$(spctl -a -t open --context context:primary-signature -vv "$DMG_OUTPUT" 2>&1)
    printf '%s\n' "$DMG_ASSESSMENT"
    printf '%s' "$DMG_ASSESSMENT" | grep -q "source=Notarized Developer ID" \
        || { echo "❌ DMG is not assessed as Notarized Developer ID."; exit 1; }

    echo ""
    echo "✅ Release build complete and notarized!"
    echo "📍 DMG Location: $DMG_OUTPUT"
    echo ""
    echo "📝 This DMG installs on any Mac running macOS 15.0+ with no Gatekeeper bypass."
else
    echo ""
    echo "✅ Release build complete (NOT notarized)"
    echo "📍 DMG Location: $DMG_OUTPUT"
    echo ""
    echo "📝 Developer ID-signed, so it is no longer locked to provisioned devices —"
    echo "   but Gatekeeper will still refuse the first launch on another Mac."
    echo "   macOS 15 dropped the Control-click bypass, so the recipient must use"
    echo "   System Settings > Privacy & Security > \"Open Anyway\"."
fi
