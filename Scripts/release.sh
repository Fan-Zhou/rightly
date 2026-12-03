#!/bin/bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: Scripts/release.sh [--development | --dry-run] [--help]

Build a Universal Rightly release.
  (default)      Developer ID signed, Apple notarized DMG + signed Sparkle appcast.xml.
  --development  Apple Development signed DMG (unnotarized) + signed Sparkle appcast.xml
                 for GitHub Releases with working in-app Sparkle updates.
  --dry-run      Unsigned, non-distributable DMG without signing credentials or appcast.
See docs/sparkle-updates.md for release inputs and output paths.
EOF
}

mode=production
case "${1:-}" in
    --help|-h) usage; exit 0 ;;
    --dry-run) mode=dry-run ;;
    --development) mode=development ;;
    '') ;;
    *) usage >&2; exit 2 ;;
esac
if (( $# > 1 )); then usage >&2; exit 2; fi

fail() { printf 'Release error: %s\n' "$*" >&2; exit 1; }

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
plist() { /usr/bin/plutil -extract "$1" raw -o - "$2"; }

configure_sparkle_key_args() {
    sparkle_key_args=()
    if [[ -n ${SPARKLE_ED_KEY_FILE:-} ]]; then
        [[ -z ${SPARKLE_KEYCHAIN_ACCOUNT:-} ]] || fail 'Choose one Sparkle key source.'
        [[ -f $SPARKLE_ED_KEY_FILE ]] || fail 'Sparkle private key file not found.'
        sparkle_key_args=(--ed-key-file "$SPARKLE_ED_KEY_FILE")
    elif [[ -n ${SPARKLE_KEYCHAIN_ACCOUNT:-} ]]; then
        sparkle_key_args=(--account "$SPARKLE_KEYCHAIN_ACCOUNT")
    fi
}

if [[ $mode == dry-run ]]; then
    RIGHTLY_HOST_BUNDLE_ID=${RIGHTLY_HOST_BUNDLE_ID:-com.example.rightly}
    RIGHTLY_APP_GROUP_ID=${RIGHTLY_APP_GROUP_ID:-group.example.rightly}
elif [[ $mode == development ]]; then
    RIGHTLY_HOST_BUNDLE_ID=${RIGHTLY_HOST_BUNDLE_ID:-com.example.rightly}
    RIGHTLY_APP_GROUP_ID=${RIGHTLY_APP_GROUP_ID:-group.example.rightly}
    GITHUB_RELEASE_REPO=${GITHUB_RELEASE_REPO:-Fan-Zhou/rightly}
    [[ $GITHUB_RELEASE_REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ ]] || fail 'Expected owner/repo for GITHUB_RELEASE_REPO.'
    if [[ -z ${APPLE_DEVELOPMENT_IDENTITY:-} ]]; then
        dev_identities=()
        while IFS= read -r identity; do
            [[ -n $identity ]] && dev_identities+=("$identity")
        done < <(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p')
        if (( ${#dev_identities[@]} == 1 )); then
            APPLE_DEVELOPMENT_IDENTITY="${dev_identities[0]}"
        elif (( ${#dev_identities[@]} == 0 )); then
            fail 'No Apple Development signing identity found. Install one or set APPLE_DEVELOPMENT_IDENTITY.'
        else
            fail 'Multiple Apple Development signing identities found. Set APPLE_DEVELOPMENT_IDENTITY explicitly.'
        fi
    fi
    [[ $APPLE_DEVELOPMENT_IDENTITY == 'Apple Development: '* ]] || fail 'Use the full Apple Development identity name.'
    configure_sparkle_key_args
else
    : "${RIGHTLY_HOST_BUNDLE_ID:?Set the Host App bundle ID}"
    : "${RIGHTLY_APP_GROUP_ID:?Set the App Group ID}"
    : "${MARKETING_VERSION:?Set the release version}"
    : "${CURRENT_PROJECT_VERSION:?Set the release build number}"
    : "${DEVELOPER_ID_APPLICATION:?Set the Developer ID Application identity}"
    : "${HOST_PROFILE:?Set the Host App Developer ID provisioning profile path}"
    : "${FINDER_PROFILE:?Set the Finder Extension Developer ID provisioning profile path}"
    : "${HELPER_PROFILE:?Set the Action Helper Developer ID provisioning profile path}"
    : "${NOTARY_KEYCHAIN_PROFILE:?Set the notarytool keychain profile name}"
    : "${GITHUB_RELEASE_REPO:?Set the GitHub release repository as owner/repo}"
    : "${RIGHTLY_SPARKLE_PUBLIC_ED_KEY:?Set the Sparkle public EdDSA key}"

    [[ $RIGHTLY_HOST_BUNDLE_ID != com.example.rightly && $RIGHTLY_APP_GROUP_ID != group.example.rightly ]] \
        || fail 'Set the registered bundle ID and App Group ID in place of the development defaults.'
    [[ $GITHUB_RELEASE_REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ ]] || fail 'Expected owner/repo for GITHUB_RELEASE_REPO.'
    [[ $DEVELOPER_ID_APPLICATION == 'Developer ID Application: '* ]] || fail 'Use the full Developer ID Application identity name.'
    for profile in "$HOST_PROFILE" "$FINDER_PROFILE" "$HELPER_PROFILE"; do
        [[ -f $profile ]] || fail "Provisioning profile not found: $profile"
    done
    configure_sparkle_key_args
fi

[[ $RIGHTLY_HOST_BUNDLE_ID =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || fail 'Invalid Host App bundle ID.'
[[ $RIGHTLY_APP_GROUP_ID =~ ^group\.[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*$ ]] || fail 'Invalid App Group ID.'
if [[ -n ${MARKETING_VERSION:-} ]]; then
    [[ $MARKETING_VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail 'Expected a major.minor.patch release version.'
fi
if [[ -n ${CURRENT_PROJECT_VERSION:-} ]]; then
    [[ $CURRENT_PROJECT_VERSION =~ ^[1-9][0-9]*$ ]] || fail 'Expected a positive integer build number.'
fi

build_dir="$root/.build/release"
mkdir -p "$build_dir"
work=$(mktemp -d "$build_dir/work.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
archive="$work/Rightly.xcarchive"
derived_data="$build_dir/DerivedData"
release_args=("RIGHTLY_HOST_BUNDLE_ID=$RIGHTLY_HOST_BUNDLE_ID" "RIGHTLY_APP_GROUP_ID=$RIGHTLY_APP_GROUP_ID")
if [[ -n ${MARKETING_VERSION:-} ]]; then release_args+=("MARKETING_VERSION=$MARKETING_VERSION"); fi
if [[ -n ${CURRENT_PROJECT_VERSION:-} ]]; then release_args+=("CURRENT_PROJECT_VERSION=$CURRENT_PROJECT_VERSION"); fi
if [[ $mode != dry-run ]]; then
    release_url="https://github.com/$GITHUB_RELEASE_REPO"
    release_args+=("RIGHTLY_SPARKLE_FEED_URL=$release_url/releases/latest/download/appcast.xml")
    if [[ -n ${RIGHTLY_SPARKLE_PUBLIC_ED_KEY:-} ]]; then
        release_args+=("RIGHTLY_SPARKLE_PUBLIC_ED_KEY=$RIGHTLY_SPARKLE_PUBLIC_ED_KEY")
    fi
fi

xcodegen generate
xcodebuild -project Rightly.xcodeproj -scheme Rightly -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$derived_data" -archivePath "$archive" \
    'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO "${release_args[@]}" archive -quiet

app="$archive/Products/Applications/Rightly.app"
finder="$app/Contents/PlugIns/RightlyFinderExtension.appex"
helper="$app/Contents/Library/LoginItems/RightlyActionHelper.app"
framework="$app/Contents/Frameworks/Sparkle.framework"
sparkle="$framework/Versions/Current"
sparkle_code=("$sparkle/Autoupdate" "$sparkle/Updater.app"
              "$sparkle/XPCServices/Downloader.xpc" "$sparkle/XPCServices/Installer.xpc" "$framework")

verify_universal() {
    local slices
    slices=" $(lipo -archs "$1") "
    [[ $slices == *' arm64 '* && $slices == *' x86_64 '* ]] || fail "Missing Universal slices: $1"
}

verify_universal_bundle() {
    local bundle=$1 identifier=$2 info="$1/Contents/Info.plist"
    [[ $(plist CFBundleIdentifier "$info") == "$identifier" ]] || fail "Unexpected bundle ID: $bundle"
    [[ $(plist RightlyAppGroupID "$info") == "$RIGHTLY_APP_GROUP_ID" ]] || fail "Unexpected App Group: $bundle"
    verify_universal "$bundle/Contents/MacOS/$(plist CFBundleExecutable "$info")"
}

verify_universal_bundle "$app" "$RIGHTLY_HOST_BUNDLE_ID"
verify_universal_bundle "$finder" "$RIGHTLY_HOST_BUNDLE_ID.finder-extension"
verify_universal_bundle "$helper" "$RIGHTLY_HOST_BUNDLE_ID.action-helper"
verify_universal "$sparkle/Sparkle"
verify_universal "$sparkle/Autoupdate"
for bundle in "${sparkle_code[@]:1:3}"; do
    executable=$(plist CFBundleExecutable "$bundle/Contents/Info.plist")
    verify_universal "$bundle/Contents/MacOS/$executable"
done
launch_agent="$app/Contents/Library/LaunchAgents/$RIGHTLY_HOST_BUNDLE_ID.action-helper.plist"
[[ $(plist Label "$launch_agent") == "$RIGHTLY_HOST_BUNDLE_ID.action-helper" \
   && $(/usr/bin/plutil -extract AssociatedBundleIdentifiers raw -expect array -o - "$launch_agent") == 1 \
   && $(plist AssociatedBundleIdentifiers.0 "$launch_agent") == "$RIGHTLY_HOST_BUNDLE_ID" \
   && "$app/$(plist BundleProgram "$launch_agent")" == "$helper/Contents/MacOS/RightlyActionHelper" ]] \
    || fail 'The LaunchAgent does not refer to the archived Host App and Action Helper.'

sign_code() {
    codesign --sign "$DEVELOPER_ID_APPLICATION" --force --timestamp --options runtime "$@"
}

sign_target() {
    local bundle=$1 target=$2 profile=$3 identifier entitlements details
    identifier=$(plist CFBundleIdentifier "$bundle/Contents/Info.plist")
    entitlements="$work/$target.entitlements"
    security cms -D -i "$profile" -o "$work/$target.profile.plist"
    # Use the target's checked-in entitlements and the identifiers granted by its profile.
    python3 - "$work/$target.profile.plist" "$target/$target.entitlements" "$entitlements" \
        "$identifier" "$RIGHTLY_APP_GROUP_ID" <<'PY'
import datetime
import plistlib
import sys

profile_path, source_path, output_path, bundle_id, group = sys.argv[1:]
with open(profile_path, 'rb') as stream:
    profile = plistlib.load(stream)
with open(source_path, 'rb') as stream:
    entitlements = plistlib.load(stream)
granted = profile['Entitlements']
app_id = granted.get('com.apple.application-identifier', '')
team = granted.get('com.apple.developer.team-identifier')
if not profile.get('ProvisionsAllDevices') or granted.get('get-task-allow'):
    sys.exit(f'{bundle_id}: expected a Developer ID distribution profile')
if profile['ExpirationDate'].replace(tzinfo=datetime.timezone.utc) <= datetime.datetime.now(datetime.timezone.utc):
    sys.exit(f'{bundle_id}: provisioning profile has expired')
if not any(app_id == f'{prefix}.{bundle_id}' for prefix in profile['ApplicationIdentifierPrefix']):
    sys.exit(f'{bundle_id}: provisioning profile belongs to another target')
if not team or team not in profile['TeamIdentifier'] or group not in granted.get('com.apple.security.application-groups', []):
    sys.exit(f'{bundle_id}: provisioning profile does not grant App Group {group} to its team')
entitlements['com.apple.application-identifier'] = app_id
entitlements['com.apple.developer.team-identifier'] = team
entitlements['com.apple.security.application-groups'] = [group]
with open(output_path, 'wb') as stream:
    plistlib.dump(entitlements, stream)
PY
    cp "$profile" "$bundle/Contents/embedded.provisionprofile"
    sign_code --entitlements "$entitlements" "$bundle"
    details=$(codesign -dv --verbose=4 "$bundle" 2>&1)
    [[ $details == *'Authority=Developer ID Application: '* && $details == *'(runtime)'* ]] \
        || fail "Expected Hardened Runtime and Developer ID Application: $target"
    codesign -d --extract-certificates="$work/$target.cert" "$bundle"
    codesign -d --entitlements - --xml "$bundle" > "$work/$target.signed.plist"
    python3 - "$entitlements" "$work/$target.signed.plist" "$work/$target.profile.plist" "$work/$target.cert0" <<'PY'
import plistlib
import sys
from pathlib import Path

expected, signed, profile, leaf = map(Path, sys.argv[1:])
if plistlib.loads(expected.read_bytes()) != plistlib.loads(signed.read_bytes()):
    sys.exit(f'{expected.stem}: signed entitlements differ from the target entitlements')
if leaf.read_bytes() not in plistlib.loads(profile.read_bytes())['DeveloperCertificates']:
    sys.exit(f'{expected.stem}: signing certificate is absent from the provisioning profile')
PY
}

sign_dev_target() {
    local bundle=$1 target=$2 entitlements
    entitlements="$work/$target.entitlements"
    python3 - "$target/$target.entitlements" "$entitlements" "$RIGHTLY_APP_GROUP_ID" <<'PY'
import plistlib
import sys

source_path, output_path, group = sys.argv[1:]
with open(source_path, 'rb') as stream:
    entitlements = plistlib.load(stream)
entitlements['com.apple.security.application-groups'] = [group]
with open(output_path, 'wb') as stream:
    plistlib.dump(entitlements, stream)
PY
    codesign --sign "$APPLE_DEVELOPMENT_IDENTITY" --force --entitlements "$entitlements" "$bundle"
}

if [[ $mode == production ]]; then
    # Xcode's unsigned archive embeds everything first. Sign inside out, with no deep re-signing.
    for code in "${sparkle_code[@]}"; do sign_code --preserve-metadata=identifier,entitlements "$code"; done
    sign_target "$finder" RightlyFinderExtension "$FINDER_PROFILE"
    sign_target "$helper" RightlyActionHelper "$HELPER_PROFILE"
    sign_target "$app" Rightly "$HOST_PROFILE"
    codesign --verify --deep --strict --verbose=2 "$app"
elif [[ $mode == development ]]; then
    for code in "${sparkle_code[@]}"; do
        codesign --sign "$APPLE_DEVELOPMENT_IDENTITY" --force --preserve-metadata=identifier,entitlements "$code"
    done
    sign_dev_target "$finder" RightlyFinderExtension
    sign_dev_target "$helper" RightlyActionHelper
    sign_dev_target "$app" Rightly
    codesign --verify --deep --strict --verbose=2 "$app"
fi

version=$(plist CFBundleShortVersionString "$app/Contents/Info.plist")
mkdir "$work/staging" "$work/output"
ditto "$app" "$work/staging/Rightly.app"
ln -s /Applications "$work/staging/Applications"
case "$mode" in
    dry-run) dmg_name="Rightly-$version-unsigned.dmg" ;;
    development) dmg_name="Rightly-$version-development.dmg" ;;
    production) dmg_name="Rightly-$version.dmg" ;;
esac
dmg="$work/output/$dmg_name"
hdiutil create -quiet -fs HFS+ -volname Rightly -format UDBZ -srcfolder "$work/staging" "$dmg"

check_dmg_size() {
    local size
    size=$(stat -f %z "$dmg")
    printf '%s is %s bytes (limit 10,000,000 bytes).\n' "$dmg_name" "$size"
    (( size <= 10000000 )) || fail 'DMG exceeds 10 MB.'
}

check_dmg_size
if [[ $mode == production ]]; then
    codesign --sign "$DEVELOPER_ID_APPLICATION" --timestamp "$dmg"
    xcrun notarytool submit "$dmg" --wait --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" \
        --output-format json | tee "$work/notary-result.json"
    [[ $(plist status "$work/notary-result.json") == Accepted ]] \
        || fail 'Notarization was not accepted. Use the submission ID above to retrieve the notarytool log.'
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    codesign --verify --strict --verbose=2 "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
    check_dmg_size
elif [[ $mode == development ]]; then
    codesign --sign "$APPLE_DEVELOPMENT_IDENTITY" --force "$dmg"
    codesign --verify --strict --verbose=2 "$dmg"
    check_dmg_size
fi

if [[ $mode != dry-run ]]; then
    download_prefix="$release_url/releases/download/v$version/"
    tools="$derived_data/SourcePackages/artifacts/sparkle/Sparkle/bin"
    feed="$work/output/appcast.xml"
    generate_keys="$tools/generate_keys"
    generate_appcast="$tools/generate_appcast"
    sign_update="$tools/sign_update"
    embedded_pub_key=$(plist SUPublicEDKey "$app/Contents/Info.plist")
    [[ -n $embedded_pub_key ]] || fail 'SUPublicEDKey is missing from Rightly.app Info.plist.'
    if [[ -z ${SPARKLE_ED_KEY_FILE:-} ]]; then
        keychain_pub_key=$("$generate_keys" ${sparkle_key_args[@]+"${sparkle_key_args[@]}"} -p)
        [[ $embedded_pub_key == "$keychain_pub_key" ]] \
            || fail "SUPublicEDKey in Info.plist ($embedded_pub_key) does not match Keychain Sparkle public key ($keychain_pub_key)."
    fi
    # Bash 3.2 treats an empty array as unset under nounset.
    "$generate_appcast" ${sparkle_key_args[@]+"${sparkle_key_args[@]}"} \
        --maximum-deltas 0 --download-url-prefix "$download_prefix" "$work/output"
    signature=$(python3 - "$feed" "$download_prefix$dmg_name" "$(stat -f %z "$dmg")" <<'PY'
import sys
import xml.etree.ElementTree as ET

feed, url, size = sys.argv[1:]
enclosure = ET.parse(feed).find('./channel/item/enclosure')
signature = None if enclosure is None else enclosure.get('{http://www.andymatuschak.org/xml-namespaces/sparkle}edSignature')
if not signature or enclosure.get('url') != url or enclosure.get('length') != size:
    sys.exit('Expected a Sparkle signature, URL and byte length for the final DMG. Check that the signing key matches SUPublicEDKey.')
print(signature)
PY
    )
    "$sign_update" ${sparkle_key_args[@]+"${sparkle_key_args[@]}"} --verify "$dmg" "$signature"
    "$sign_update" ${sparkle_key_args[@]+"${sparkle_key_args[@]}"} --verify "$feed"
    shasum -a 256 "$dmg" | awk '{print $1}' > "$work/output/$dmg_name.sha256"
fi

# Expose a release directory only after every required check succeeds.
output="$build_dir/release-${work##*.}"
mv "$work/output" "$output"
printf 'Release artifacts: %s\n' "$output"
if [[ $mode == development ]]; then
    printf 'Publish %s, %s, and appcast.xml to a non-prerelease (Latest) GitHub Release tagged v%s.\n' \
        "$dmg_name" "$dmg_name.sha256" "$version"
fi
