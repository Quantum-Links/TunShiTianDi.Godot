#!/usr/bin/env bash
# Export an unsigned iOS device IPA.
#
# Requires macOS, Xcode, Godot 4.8 and the Godot 4.8 iOS export template.
# The resulting IPA is unsigned: it can be re-signed for a device, but it
# cannot be installed as-is or uploaded to the App Store.
#
# Usage: tools/export_ios_unsigned.sh [output.ipa]
# Env:   GODOT=/path/to/Godot  (default: godot on PATH, then /Applications/Godot.app)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

GODOT="${GODOT:-}"
if [[ -z "$GODOT" ]]; then
	if command -v godot >/dev/null 2>&1; then
		GODOT="$(command -v godot)"
	elif [[ -x "/Applications/Godot.app/Contents/MacOS/Godot" ]]; then
		GODOT="/Applications/Godot.app/Contents/MacOS/Godot"
	else
		echo "Godot 4.8 not found. Install it or set GODOT=/path/to/Godot." >&2
		exit 1
	fi
fi

if ! command -v xcodebuild >/dev/null 2>&1; then
	echo "xcodebuild not found. Install Xcode and select it with xcode-select." >&2
	exit 1
fi

VERSION="$(sed -n 's/^config\/version="\(.*\)"$/\1/p' project.godot | head -n 1)"
VERSION="${VERSION:-1.0.0}"
OUTPUT="${1:-$ROOT/build/ios/TunShiTianDi-$VERSION-unsigned.ipa}"

# This script owns build/ios. A previous signed/unsigned export can leave
# files that make Godot refuse to overwrite its generated Xcode project.
rm -rf "$ROOT/build/ios"
mkdir -p "$ROOT/build/ios"

echo "==> Importing project resources"
"$GODOT" --headless --path "$ROOT" --import

echo "==> Exporting iOS Xcode project"
"$GODOT" --headless --path "$ROOT" --export-release "iOS" build/ios/TunShiTianDi.ipa

PROJECT="$ROOT/build/ios/TunShiTianDi.xcodeproj"
SCHEME="TunShiTianDi"
DERIVED="$ROOT/build/ios/DerivedData"

echo "==> Building unsigned arm64 app"
xcodebuild \
	-project "$PROJECT" \
	-scheme "$SCHEME" \
	-configuration Release \
	-sdk iphoneos \
	-destination "generic/platform=iOS" \
	-derivedDataPath "$DERIVED" \
	CODE_SIGNING_ALLOWED=NO \
	CODE_SIGNING_REQUIRED=NO \
	CODE_SIGN_IDENTITY="" \
	DEVELOPMENT_TEAM="" \
	build

APP="$DERIVED/Build/Products/Release-iphoneos/$SCHEME.app"
if [[ ! -d "$APP" ]]; then
	echo "Build finished without producing $APP" >&2
	exit 1
fi

echo "==> Packaging IPA"
STAGE="$ROOT/build/ios/ipa"
rm -rf "$STAGE"
mkdir -p "$STAGE/Payload"
cp -R "$APP" "$STAGE/Payload/"
mkdir -p "$(dirname "$OUTPUT")"
rm -f "$OUTPUT"
(cd "$STAGE" && zip -qry "$OUTPUT" Payload)
(
	cd "$(dirname "$OUTPUT")"
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$(basename "$OUTPUT")"
	else
		shasum -a 256 "$(basename "$OUTPUT")"
	fi
) > "$OUTPUT.sha256"

echo "Unsigned IPA: $OUTPUT"
echo "SHA-256: $(cut -d' ' -f1 "$OUTPUT.sha256")"
