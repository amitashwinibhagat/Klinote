#!/usr/bin/env bash
# Sign, notarize and staple an unsigned Klinote.app built by the build-app
# workflow, producing the same artifact scripts/release.sh does.
#
# For a release Mac without full Xcode: GitHub builds (it has Xcode), this Mac
# signs (it has the DataDab Developer ID and the notary credentials). Nothing
# secret goes to CI.
#
#   gh workflow run build-app.yml && gh run watch <id>
#   gh run download <id> -n Klinote-unsigned -D /tmp/kl-ci
#   NOTARY_PROFILE=klinote scripts/sign-ci-build.sh /tmp/kl-ci/Klinote-unsigned.zip
#
# The signature mirrors the shipped v0.1.7: scribe-llm with hardened runtime and
# a timestamp and no entitlements; the app with the same plus
# apps/Klinote/Klinote.entitlements. Every step is verified; the script stops at
# the first thing that is not true rather than printing success.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
input="${1:?usage: sign-ci-build.sh <Klinote-unsigned.zip>}"
entitlements="$root/apps/Klinote/Klinote.entitlements"
expected_team="${RELEASE_TEAM_ID:-THC77ZVYVB}"
version="$(sed -n 's/.*MARKETING_VERSION: *"\(.*\)"/\1/p' "$root/apps/Klinote/project.yml" | head -1)"

identity="$(security find-identity -v -p codesigning \
  | sed -n 's/.*"\(Developer ID Application: [^"]*\)"/\1/p' \
  | grep "($expected_team)" | head -1)"
[ -n "$identity" ] || { echo "::error::no Developer ID Application certificate for team $expected_team"; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
# ditto, not unzip: unzip turns metadata entries into stray ._ files that
# break the seal.
ditto -x -k "$input" "$work"
app="$work/Klinote.app"
helper="$app/Contents/MacOS/scribe-llm"
[ -x "$app/Contents/MacOS/Klinote" ] && [ -x "$helper" ] || { echo "::error::not a Klinote.app with its helper: $input"; exit 1; }

built="$(defaults read "$app/Contents/Info.plist" CFBundleShortVersionString)"
[ "$built" = "$version" ] || { echo "::error::the build is $built but project.yml says $version"; exit 1; }
echo "signing Klinote $built as $identity"

# Inside out: the helper first, then the bundle seals around it.
codesign --force --options runtime --timestamp --sign "$identity" "$helper"
codesign --force --options runtime --timestamp --entitlements "$entitlements" --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"

for binary in "$app/Contents/MacOS/Klinote" "$helper"; do
  info="$(codesign -dv --verbose=4 "$binary" 2>&1)"
  grep -q "Authority=Developer ID Application" <<<"$info" || { echo "::error::$binary: not Developer ID"; exit 1; }
  grep -q "^Timestamp=" <<<"$info" || { echo "::error::$binary: no secure timestamp"; exit 1; }
  grep -qE "flags=0x[0-9a-f]+\(runtime\)" <<<"$info" || { echo "::error::$binary: no hardened runtime"; exit 1; }
done
if codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q get-task-allow; then
  echo "::error::get-task-allow is in the release entitlements"; exit 1
fi

mkdir -p "$root/dist"
zip="$root/dist/Klinote-$built.zip"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

if [ -z "${NOTARY_PROFILE:-}" ]; then
  echo "signed but NOT notarized: $zip (set NOTARY_PROFILE to notarize)"
  exit 0
fi
xcrun notarytool submit "$zip" --keychain-profile "$NOTARY_PROFILE" --wait | tee "$work/notary.log"
grep -q "status: Accepted" "$work/notary.log" || { echo "::error::notarization was not accepted"; exit 1; }
xcrun stapler staple "$app"
xcrun stapler validate "$app"
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"

# Judge the artifact a user downloads, not the folder it came from.
check="$(mktemp -d)"
ditto -x -k "$zip" "$check"
xattr -w com.apple.quarantine "0083;$(printf %x "$(date +%s)");Safari;" "$check/Klinote.app"
codesign --verify --deep --strict "$check/Klinote.app"
spctl -a -vvv --type execute "$check/Klinote.app"
rm -rf "$check"
echo "notarized, stapled and accepted by Gatekeeper: $zip"
