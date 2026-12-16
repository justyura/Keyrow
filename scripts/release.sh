#!/bin/bash
# Build, sign with Developer ID, notarize and publish Keyrow.dmg as a GitHub release.
#   scripts/release.sh 0.5.0
# Needs, once per Mac:
#   - a "Developer ID Application" certificate in the login keychain (Xcode → Settings → Accounts →
#     Manage Certificates → + → Developer ID Application)
#   - notarization credentials saved as a keychain profile:
#       xcrun notarytool store-credentials keyrow-notary --apple-id <Apple ID> --team-id <team ID>
#     (NOTARY_PROFILE overrides the profile name)
# NOTARIZE=0 skips notarization: the dmg is still Developer ID signed, but Gatekeeper makes people
# confirm the first launch under System Settings → Privacy & Security → Open Anyway.
set -euo pipefail

VERSION="${1:-}"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || { echo "usage: scripts/release.sh x.y.z"; exit 1; }
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-keyrow-notary}"
NOTARIZE="${NOTARIZE:-1}"
IDENTITY="Developer ID Application"
BUILD=build
APP="$BUILD/Build/Products/Release/Keyrow.app"
OUT="$BUILD/release"
DMG="$OUT/Keyrow.dmg"

say() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31mrelease:\033[0m %s\n' "$*" >&2; exit 1; }

# Submit a file for notarization and wait for Apple's verdict. Waiting can take hours on a new
# team, so a dropped connection retries the wait instead of abandoning the submission.
notarize() {
  local res id status tries=0
  res="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" 2>&1)" || { echo "$res"; die "upload of $1 failed"; }
  id="$(sed -n 's/^ *id: //p' <<<"$res" | head -1)"
  [ -n "$id" ] || { echo "$res"; die "no submission id for $1"; }
  echo "submission $id"
  while :; do
    status="$(xcrun notarytool info "$id" --keychain-profile "$PROFILE" 2>&1 | sed -n 's/^ *status: //p')" || true
    if [ "$status" = "In Progress" ]; then
      xcrun notarytool wait "$id" --keychain-profile "$PROFILE" >/dev/null 2>&1 || sleep 60
    elif [ -n "$status" ]; then
      break
    else
      tries=$((tries + 1)); [ "$tries" -lt 20 ] || die "lost touch with the notary service for submission $id"
      sleep 60
    fi
  done
  [ "$status" = Accepted ] || { xcrun notarytool log "$id" --keychain-profile "$PROFILE" || true; die "notarization $status"; }
}

[ -z "$(git status --porcelain)" ] || { git status --short; die "commit or stash your changes first, so the tagged source matches the build"; }
[[ "$(security find-identity -v -p codesigning)" == *"\"$IDENTITY"* ]] || die "no \"$IDENTITY\" certificate in the keychain"
[ "$NOTARIZE" = 0 ] || xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 || die "no notarytool keychain profile \"$PROFILE\""

# Release notes: this version's section of CHANGELOG.md ("## x.y.z" up to the next "## ").
NOTES="$(awk -v v="## $VERSION" '$0 == v {on=1; next} on && /^## / {exit} on' CHANGELOG.md | sed '/./,$!d')"
[ -n "$NOTES" ] || die "add a \"## $VERSION\" section to CHANGELOG.md (rename \"## Unreleased\") and commit it"

# The team ID in the certificate's name, e.g. "Developer ID Application: Name (ABCDE12345)".
TEAM_ID="$(security find-identity -v -p codesigning | sed -n "s/.*\"$IDENTITY: .*(\([A-Z0-9]*\))\".*/\1/p" | head -1)"
[ -n "$TEAM_ID" ] || die "could not read the team ID of the \"$IDENTITY\" certificate"

say "Building $VERSION"
make --no-print-directory build VERSION="$VERSION" TEAM= \
  SIGN_FLAGS="DEVELOPMENT_TEAM=$TEAM_ID CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='$IDENTITY' CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO OTHER_CODE_SIGN_FLAGS=--timestamp"
[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")" = "$VERSION" ] \
  || die "$APP is not stamped $VERSION"
codesign --verify --strict --deep "$APP"
# Captured first: with pipefail, grep -q closing the pipe early would fail codesign.
sig="$(codesign -d --verbose=2 "$APP" 2>&1)"
[[ "$sig" == *"(runtime)"* ]] || die "hardened runtime is off"
# Notarization rejects the debugging entitlement Xcode injects by default.
ents="$(codesign -d --entitlements - "$APP" 2>&1)"
[[ "$ents" != *get-task-allow* ]] || die "the app still has the get-task-allow entitlement"

rm -rf "$OUT"; mkdir -p "$OUT"

# Notarize the app itself first and staple its ticket, so it opens without a network check even
# after it is copied out of the dmg.
if [ "$NOTARIZE" != 0 ]; then
  say "Notarizing the app"
  ditto -c -k --keepParent "$APP" "$OUT/Keyrow-app.zip"
  notarize "$OUT/Keyrow-app.zip"
  xcrun stapler staple "$APP"
  rm "$OUT/Keyrow-app.zip"
fi

say "Packaging Keyrow.dmg"
stage="$OUT/dmg"
mkdir -p "$stage"
cp -R "$APP" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname Keyrow -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$stage"
codesign --sign "$IDENTITY" --timestamp "$DMG"

if [ "$NOTARIZE" != 0 ]; then
  say "Notarizing the dmg"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
  INSTALL="Download Keyrow.dmg, open it and drag Keyrow into Applications."
else
  INSTALL="Download Keyrow.dmg, open it and drag Keyrow into Applications. This build is not notarized
yet: if macOS says it cannot verify Keyrow, open System Settings → Privacy & Security and click
Open Anyway."
fi

say "Publishing v$VERSION"
# gh refuses a tag that exists only locally, and only a pushed tag moves the release's source on a re-release.
git tag -f "v$VERSION"
git push -f origin "refs/tags/v$VERSION"
if gh release view "v$VERSION" >/dev/null 2>&1; then
  gh release upload "v$VERSION" "$DMG" --clobber
else
  gh release create "v$VERSION" "$DMG" --verify-tag --title "Keyrow $VERSION" --notes "$NOTES

$INSTALL"
fi
say "Released v$VERSION"
