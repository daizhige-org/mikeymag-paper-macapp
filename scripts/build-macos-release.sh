#!/bin/bash
# Build Paper.app for Apple silicon and package it as a DMG.
#
# Environment (all optional; without them the result is ad-hoc signed):
#   OUTPUT_DIR            where results go (default: Dist/)
#   EXPECTED_VERSION      fail unless it equals MARKETING_VERSION
#   MACOS_SIGN_IDENTITY   Developer ID Application identity (name or SHA-1)
#   APPLE_KEY_ID, APPLE_ISSUER_ID, APPLE_API_KEY_FILE
#                         App Store Connect API key; set all three to notarize
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf 'error: %s\n' "$*" >&2; exit 1; }

output=${OUTPUT_DIR:-Dist}
identity=${MACOS_SIGN_IDENTITY:-}
project=Paper.xcodeproj

version=$(sed -n 's/.*MARKETING_VERSION = \(.*\);/\1/p' "$project/project.pbxproj" | sort -u)
[[ $version =~ ^[0-9]+(\.[0-9]+)+$ ]] || fail "no single MARKETING_VERSION in $project: $version"
if [[ -n ${EXPECTED_VERSION:-} && $EXPECTED_VERSION != "$version" ]]; then
    fail "release version $EXPECTED_VERSION does not match MARKETING_VERSION $version"
fi

notarize=0
if [[ -n ${APPLE_KEY_ID:-}${APPLE_ISSUER_ID:-}${APPLE_API_KEY_FILE:-} ]]; then
    [[ -n ${APPLE_KEY_ID:-} && -n ${APPLE_ISSUER_ID:-} && -f ${APPLE_API_KEY_FILE:-} ]] \
        || fail 'notarization needs APPLE_KEY_ID, APPLE_ISSUER_ID and an existing APPLE_API_KEY_FILE'
    [[ -n $identity ]] || fail 'notarization needs MACOS_SIGN_IDENTITY'
    notarize=1
fi

mkdir -p "$output"
work=$(mktemp -d "${TMPDIR:-/tmp}/paper-release.XXXXXXXX")
trap '/bin/rm -rf -- "$work"' EXIT

# Sign manually so that no Xcode account or provisioning profile is needed.
# Base entitlements are off because they add get-task-allow, which Apple's
# notary service rejects.
settings=(
    ARCHS=arm64
    ONLY_ACTIVE_ARCH=NO
    CODE_SIGN_STYLE=Manual
    DEVELOPMENT_TEAM=
    CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO
    "CODE_SIGN_IDENTITY=${identity:--}"
)
[[ -z $identity ]] || settings+=(OTHER_CODE_SIGN_FLAGS=--timestamp)

printf '==> Building Paper %s (arm64)\n' "$version"
xcodebuild -quiet -project "$project" -scheme Paper -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$work/DerivedData" \
    "${settings[@]}" build
app="$work/DerivedData/Build/Products/Release/Paper.app"

printf '==> Checking the app\n'
codesign --verify --deep --strict --verbose=2 "$app"
[[ $(lipo -archs "$app/Contents/MacOS/Paper") = arm64 ]] || fail 'unexpected architectures'
entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - -)
[[ $entitlements == *com.apple.security.app-sandbox* ]] || fail 'sandbox entitlement is missing'
[[ $entitlements != *get-task-allow* ]] || fail 'get-task-allow must not ship'

# notarize FILE_TO_SUBMIT FILE_TO_STAPLE
notarize() {
    local result id status
    result=$(xcrun notarytool submit "$1" --key "$APPLE_API_KEY_FILE" --key-id "$APPLE_KEY_ID" \
        --issuer "$APPLE_ISSUER_ID" --wait --output-format json) || fail "notarytool failed: $result"
    id=$(plutil -extract id raw -o - - <<<"$result")
    status=$(plutil -extract status raw -o - - <<<"$result")
    printf 'Notarization %s: %s\n' "$id" "$status"
    if [[ $status != Accepted ]]; then
        xcrun notarytool log "$id" --key "$APPLE_API_KEY_FILE" --key-id "$APPLE_KEY_ID" \
            --issuer "$APPLE_ISSUER_ID" >&2 || true
        fail 'notarization was not accepted'
    fi
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
}

if (( notarize )); then
    printf '==> Notarizing the app\n'
    ditto -c -k --keepParent "$app" "$work/Paper.zip"
    notarize "$work/Paper.zip" "$app"
    spctl --assess --type execute --verbose=2 "$app"
fi

printf '==> Creating the DMG\n'
mkdir "$work/dmg"
ditto "$app" "$work/dmg/Paper.app"
ln -s /Applications "$work/dmg/Applications"
dmg="$output/Paper-$version-arm64.dmg"
hdiutil create -quiet -volname Paper -srcfolder "$work/dmg" -ov -format UDZO "$dmg"
[[ -z $identity ]] || codesign --force --timestamp --sign "$identity" "$dmg"
if (( notarize )); then
    printf '==> Notarizing the DMG\n'
    notarize "$dmg" "$dmg"
fi
(cd "$output" && shasum -a 256 "$(basename "$dmg")" | tee "$(basename "$dmg").sha256")
printf 'DMG: %s\n' "$dmg"
