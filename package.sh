#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
stage=$(mktemp -d "$PWD/build-stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir -p build
APP_DEST="$stage/Perch.app" ./build.sh
codesign --verify --deep --strict "$stage/Perch.app"
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$stage/Perch.app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE.txt"
dmg="Perch-$version-arm64.dmg"
hdiutil create -ov -volname Perch -srcfolder "$stage" -format UDZO "build/$dmg"
cd build
hdiutil verify "$dmg"
shasum -a 256 "$dmg" > "$dmg.sha256"
