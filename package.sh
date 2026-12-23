#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-local}
out=build
case "$mode" in
  local) ;;
  --public)
    id=${PERCH_DEVELOPER_ID:-}
    profile=${PERCH_NOTARY_PROFILE:-}
    [[ "$id" =~ ^[A-F0-9]{40}$ ]] || { echo 'Set PERCH_DEVELOPER_ID to a Developer ID Application fingerprint.' >&2; exit 1; }
    [[ -n "$profile" ]] || { echo 'Set PERCH_NOTARY_PROFILE to a notarytool keychain profile.' >&2; exit 1; }
    security find-identity -v -p codesigning | grep -F "$id \"Developer ID Application:" >/dev/null ||
      { echo "No matching Developer ID Application identity." >&2; exit 1; }
    xcrun notarytool history --keychain-profile "$profile" >/dev/null
    bash Tests/verify.sh --release
    out=build/distribution
    ;;
  *) echo 'Usage: ./package.sh [--public]' >&2; exit 2 ;;
esac
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json > "$work/result.json"
  [[ "$(plutil -extract status raw "$work/result.json")" == Accepted ]] ||
    { echo "Notarization rejected. Review notarytool history and log." >&2; exit 1; }
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}
mkdir -p "$out"
work=$(mktemp -d "$PWD/build-stage.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
stage="$work/image"
app="$stage/Perch.app"
APP_DEST="$app" ./build.sh "$mode"
codesign --verify --deep --strict "$app"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
if [[ "$mode" == --public ]]; then
  ditto -c -k --keepParent "$app" "$work/Perch.zip"
  notarize "$work/Perch.zip" "$app"
  spctl --assess --type execute "$app"
fi
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE.txt"
dmg="Perch-$version-arm64.dmg"
hdiutil create -volname Perch -srcfolder "$stage" -format UDZO "$work/$dmg"
if [[ "$mode" == --public ]]; then
  codesign --sign "$id" --timestamp "$work/$dmg"
  notarize "$work/$dmg" "$work/$dmg"
  codesign --verify --strict "$work/$dmg"
  spctl --assess --type open --context context:primary-signature "$work/$dmg"
fi
hdiutil verify "$work/$dmg"
(cd "$work" && shasum -a 256 "$dmg" > "$dmg.sha256")
mv "$work/$dmg" "$work/$dmg.sha256" "$out/"
(cd "$out" && shasum -a 256 -c "$dmg.sha256")
