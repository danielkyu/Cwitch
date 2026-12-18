#!/usr/bin/env bash
#
# Builds a universal Cwitch.app, signs it with a Developer ID certificate,
# has Apple notarize it, and packages it in a signed, notarized DMG.
#
# Usage: scripts/release.sh <version>      e.g. scripts/release.sh 1.2.0
#
# Output (in build/release/):
#   Cwitch-<version>.dmg          the disk image to publish
#   Cwitch-<version>.dmg.sha256   its checksum
#
# Environment:
#   BUILD_NUMBER          CFBundleVersion (default: 1). CI passes the run number.
#   SIGNING_IDENTITY      codesign identity (default: "Developer ID Application",
#                         which matches the only such certificate in the keychain).
#   Notarization credentials, one of:
#     NOTARY_KEYCHAIN_PROFILE                       a profile saved with
#                                                   `xcrun notarytool store-credentials`
#     NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#                                                   an App Store Connect API key (.p8)
#   SKIP_NOTARIZE=1       sign but don't notarize (for a quick local test only;
#                         the result is blocked by Gatekeeper on other Macs).

set -euo pipefail

VERSION=${1:-}
if [[ ! $VERSION =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?(-[0-9A-Za-z.]+)?$ ]]; then
    echo "usage: $0 <version>   (e.g. 1.2.0 or 1.2.0-beta.1)" >&2
    exit 64
fi
BUILD_NUMBER=${BUILD_NUMBER:-1}
IDENTITY=${SIGNING_IDENTITY:-Developer ID Application}

ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT="$ROOT/build/release"
APP="$OUT/Cwitch.app"
DMG="$OUT/Cwitch-$VERSION.dmg"

step() { printf '\n==> %s\n' "$*"; }

notary_args=()
if [[ ${SKIP_NOTARIZE:-} != 1 ]]; then
    if [[ -n ${NOTARY_KEYCHAIN_PROFILE:-} ]]; then
        notary_args=(--keychain-profile "$NOTARY_KEYCHAIN_PROFILE")
    elif [[ -n ${NOTARY_KEY_PATH:-} && -n ${NOTARY_KEY_ID:-} && -n ${NOTARY_ISSUER_ID:-} ]]; then
        notary_args=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
    else
        echo "error: set NOTARY_KEYCHAIN_PROFILE, or NOTARY_KEY_PATH + NOTARY_KEY_ID + NOTARY_ISSUER_ID" >&2
        echo "       (or SKIP_NOTARIZE=1 for a local test build)" >&2
        exit 64
    fi
fi

# Signs code with the hardened runtime and a secure timestamp, both required
# for notarization.
sign() {
    codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
}

# Submits a file to Apple's notary service and waits for the result. Prints
# Apple's log and fails if it wasn't accepted.
notarize() {
    local file=$1 result status id
    result="$OUT/notary-$(basename "$file").json"
    xcrun notarytool submit "$file" "${notary_args[@]}" \
        --wait --timeout 30m --output-format json > "$result" || true
    status=$(plutil -extract status raw -o - "$result" 2>/dev/null || echo unknown)
    echo "Notarization of $(basename "$file"): $status"
    if [[ $status != Accepted ]]; then
        cat "$result" >&2
        if id=$(plutil -extract id raw -o - "$result" 2>/dev/null); then
            xcrun notarytool log "$id" "${notary_args[@]}" >&2 || true
        fi
        exit 1
    fi
}

step "Building Cwitch $VERSION ($BUILD_NUMBER), universal"
rm -rf "$OUT"
mkdir -p "$OUT"
# Signing is done below rather than by Xcode, so the build needs no team or
# provisioning settings.
xcodebuild \
    -project "$ROOT/Cwitch.xcodeproj" \
    -scheme Cwitch \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$OUT/DerivedData" \
    -onlyUsePackageVersionsFromResolvedFile \
    ARCHS="arm64 x86_64" \
    ONLY_ACTIVE_ARCH=NO \
    MARKETING_VERSION="$VERSION" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
    CODE_SIGNING_ALLOWED=NO \
    clean build
ditto "$OUT/DerivedData/Build/Products/Release/Cwitch.app" "$APP"

step "Signing with \"$IDENTITY\""
# Nested code first, then the app itself.
sign "$APP/Contents/Helpers/cwitch"
if [[ -d $APP/Contents/Frameworks ]]; then
    find "$APP/Contents/Frameworks" -mindepth 1 -maxdepth 1 -print0 |
        while IFS= read -r -d '' item; do sign "$item"; done
fi
sign "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
lipo -archs "$APP/Contents/MacOS/Cwitch"
lipo -archs "$APP/Contents/Helpers/cwitch"

if [[ ${SKIP_NOTARIZE:-} != 1 ]]; then
    step "Notarizing the app"
    ditto -c -k --keepParent "$APP" "$OUT/Cwitch.zip"
    notarize "$OUT/Cwitch.zip"
    # Staple the ticket to the app so it opens without a network check once
    # it's copied out of the DMG.
    xcrun stapler staple "$APP"
    rm "$OUT/Cwitch.zip"
fi

step "Creating $(basename "$DMG")"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
ditto "$APP" "$STAGE/Cwitch.app"
ln -s /Applications "$STAGE/Applications"
# hdiutil occasionally fails with "Resource busy" on CI machines; retry.
for attempt in 1 2 3 4 5; do
    if hdiutil create -volname Cwitch -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"; then
        break
    fi
    [[ $attempt == 5 ]] && exit 1
    echo "hdiutil failed, retrying in 5s…"
    sleep 5
done
codesign --force --timestamp --sign "$IDENTITY" "$DMG"

if [[ ${SKIP_NOTARIZE:-} != 1 ]]; then
    step "Notarizing the DMG"
    notarize "$DMG"
    xcrun stapler staple "$DMG"

    step "Checking Gatekeeper accepts it"
    spctl --assess --type execute --verbose=2 "$APP"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
step "Done: $DMG"
cat "$DMG.sha256"
