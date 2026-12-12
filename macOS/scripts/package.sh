#!/bin/bash
# Build and verify a drag-to-Applications disk image without installing the app.
set -euo pipefail

version=${1:-}
if [[ ! "$version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ || $# -gt 2 ]]; then
    echo "Usage: $0 MAJOR.MINOR.PATCH [output-directory]" >&2
    exit 2
fi

root="$(cd "$(dirname "$0")/../.." && pwd)"
output=${2:-"$root/artifacts/release"}
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
work="$(mktemp -d)"
image="$work/PhDProjectManager-$version-macOS-universal.dmg"
volume="$work/volume"
app="$volume/PhDProjectManager.app"
mount="$work/mounted"
mounted=false
keychain="$work/signing.keychain-db"

cleanup() {
    if [[ -f "$keychain" ]]; then
        security delete-keychain "$keychain" || true
    fi
    if $mounted; then
        hdiutil detach "$mount" -quiet || return 1
    fi
    rm -rf "$work"
}
trap cleanup EXIT

# A partial signing configuration must never produce an ad-hoc release.
signed=false
if [[ -n "${MACOS_CERTIFICATE_BASE64:-}${MACOS_CERTIFICATE_PASSWORD:-}${APPLE_API_KEY_BASE64:-}${APPLE_API_KEY_ID:-}${APPLE_API_ISSUER_ID:-}" ]]; then
    : "${MACOS_CERTIFICATE_BASE64:?Missing Developer ID Application certificate}"
    : "${MACOS_CERTIFICATE_PASSWORD:?Missing certificate password}"
    : "${APPLE_API_KEY_BASE64:?Missing App Store Connect private key}"
    : "${APPLE_API_KEY_ID:?Missing App Store Connect key ID}"
    : "${APPLE_API_ISSUER_ID:?Missing App Store Connect issuer ID}"
    # Keep credentials out of the environment inherited by build tools.
    export -n MACOS_CERTIFICATE_BASE64 MACOS_CERTIFICATE_PASSWORD APPLE_API_KEY_BASE64 APPLE_API_KEY_ID APPLE_API_ISSUER_ID
    signed=true
fi

xcodebuild -quiet -project "$root/macOS/PhDProjectManager.xcodeproj" \
    -scheme PhDProjectManager -configuration Release -destination 'generic/platform=macOS' \
    -derivedDataPath "$work/build" ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' \
    MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$version" build

mkdir -p "$volume" "$output"
ditto "$work/build/Build/Products/Release/PhDProjectManager.app" "$app"
ln -s /Applications "$volume/Applications"

if $signed; then
    keychain_password="$(openssl rand -hex 32)"
    security create-keychain -p "$keychain_password" "$keychain"
    security unlock-keychain -p "$keychain_password" "$keychain"
    printf '%s' "$MACOS_CERTIFICATE_BASE64" | base64 -D > "$work/developer.p12"
    security import "$work/developer.p12" -k "$keychain" -P "$MACOS_CERTIFICATE_PASSWORD" -T /usr/bin/codesign
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
    identity="$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application:/{print $2}')"
    if [[ ! "$identity" =~ ^[[:xdigit:]]{40}$ ]]; then
        echo "Expected exactly one valid Developer ID Application identity." >&2
        exit 1
    fi
    codesign --keychain "$keychain" --force --options runtime --timestamp --sign "$identity" "$app"
else
    echo "Building an ad-hoc signed app without Apple notarization."
fi

hdiutil create -quiet -srcfolder "$volume" -volname "PhD Project Manager" -fs HFS+ -format UDZO "$image"
if $signed; then
    codesign --keychain "$keychain" --timestamp --sign "$identity" "$image"
    printf '%s' "$APPLE_API_KEY_BASE64" | base64 -D > "$work/notary.p8"
    xcrun notarytool submit "$image" --key "$work/notary.p8" --key-id "$APPLE_API_KEY_ID" \
        --issuer "$APPLE_API_ISSUER_ID" --wait --timeout 30m --output-format plist > "$work/result.plist"
    status="$(plutil -extract status raw "$work/result.plist")"
    if [[ "$status" != Accepted ]]; then
        echo "Apple notarization returned $status for submission $(plutil -extract id raw "$work/result.plist")." >&2
        exit 1
    fi
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
fi

# Verify the installation a user gets by copying from the mounted image.
hdiutil verify -quiet "$image"
hdiutil attach -quiet -readonly -nobrowse -mountpoint "$mount" "$image"
mounted=true
[[ "$(readlink "$mount/Applications")" == /Applications ]]
copy="$work/installed/PhDProjectManager.app"
ditto "$mount/PhDProjectManager.app" "$copy"
hdiutil detach -quiet "$mount"
mounted=false
codesign --verify --strict --deep --all-architectures "$copy"
for architecture in arm64 x86_64; do
    lipo "$copy/Contents/MacOS/PhDProjectManager" -verify_arch "$architecture"
done
[[ "$(plutil -extract CFBundleShortVersionString raw "$copy/Contents/Info.plist")" == "$version" ]]
[[ "$(plutil -extract CFBundleIdentifier raw "$copy/Contents/Info.plist")" == com.qichen.PhDProjectManager ]]
for language in en zh-Hans; do
    plutil -lint "$copy/Contents/Resources/$language.lproj/Localizable.strings"
done

mv "$image" "$output/"
echo "Verified $output/$(basename "$image")"
