#!/bin/bash

# VCDR Mobile Release Build Script
# Archives the app with its keyboard and widgets under one version and build number,
# then exports an App Store Connect build. With --upload, the export sends it to
# App Store Connect, where it appears in TestFlight after processing.

set -euo pipefail

VERSION=""
UPLOAD=0
USAGE="Usage: $0 --version <x.y.z> [--upload]"

while [ $# -gt 0 ]; do
    case "$1" in
        --upload) UPLOAD=1 ;;
        --version) VERSION="${2:-}"; shift ;;
        *) echo "Unknown option: $1"; echo "$USAGE"; exit 1 ;;
    esac
    shift
done
[ -n "$VERSION" ] || { echo "❌ --version is required."; echo "$USAGE"; exit 1; }

# App Store Connect refuses a build whose extensions carry another version or build
# number than the app. A setting given on the command line applies to every target
# of the archive, so the keyboard and the widgets always match. The build number is
# the commit count, as for the Mac app, so it grows with every release.
if [ -n "$(git status --porcelain)" ]; then
    echo "❌ The working tree has changes. Commit them first: a build number names one commit."
    exit 1
fi
BUILD_NUMBER=$(git rev-list --count HEAD)

BUILD_DIR="$(mktemp -d)"
trap 'rm -rf "$BUILD_DIR"' EXIT
ARCHIVE="$BUILD_DIR/VCDR.xcarchive"
EXPORT_DIR="${EXPORT_DIR:-$HOME/Desktop/vcdr-ios-$VERSION-$BUILD_NUMBER}"
OPTIONS="$BUILD_DIR/ExportOptions.plist"
cp vcdr-ios/ExportOptions.plist "$OPTIONS"
if [ "$UPLOAD" = 1 ]; then
    /usr/libexec/PlistBuddy -c 'Set :destination upload' "$OPTIONS"
fi

echo "🔨 Archiving VCDR Mobile $VERSION ($BUILD_NUMBER)..."
xcodebuild -project vcdr-ios/vcdr-ios.xcodeproj -scheme vcdr-ios -configuration Release \
    -destination 'generic/platform=iOS' \
    MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    -archivePath "$ARCHIVE" archive

echo ""
echo "✍️  Exporting for App Store Connect..."
# -allowProvisioningUpdates lets automatic signing fetch the App Store profiles of the
# app, the keyboard and the widgets from the developer portal.
xcodebuild -exportArchive -archivePath "$ARCHIVE" \
    -exportOptionsPlist "$OPTIONS" \
    -exportPath "$EXPORT_DIR" \
    -allowProvisioningUpdates

echo ""
if [ "$UPLOAD" = 1 ]; then
    echo "✅ Uploaded VCDR Mobile $VERSION ($BUILD_NUMBER) to App Store Connect."
else
    echo "✅ Exported VCDR Mobile $VERSION ($BUILD_NUMBER) to $EXPORT_DIR"
    echo "   Upload it with --upload, or with the Transporter app."
fi
