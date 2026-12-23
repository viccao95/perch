#!/bin/bash
# Explicit macOS integration test. Creates a disposable keychain and trashes only a test app.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p build
work=$(mktemp -d "$PWD/build/install-test.XXXXXX")
swiftc Sources/Updates.swift Scripts/Manage.swift -o "$work/manage"
kc="$work/isolated.keychain-db"
password=$(openssl rand -hex 24)
security create-keychain -p "$password" "$kc"
trap 'security delete-keychain "$kc" && rm -rf "$work"' EXIT
security unlock-keychain -p "$password" "$kc"
export PERCH_SIGNING_KEYCHAIN="$kc"
unset PERCH_SIGNING_ID
export HOME="$work/test home"
mkdir -p "$HOME"
app="$HOME/Applications/Perch.app"
pin="$HOME/Library/Application Support/Perch/signing-id"
printf 'y\n' | bash install.sh --no-launch
test -x "$app/Contents/MacOS/Perch"
cp "$pin" "$work/original"
echo 'fresh install OK'
mv "$app" "$HOME/Applications/Saved.app"
ditto "$HOME/Applications/Saved.app" "$app"
if "$work/manage" uninstall "$app" "$(stat -f '%d:%i' "$HOME/Applications/Saved.app")" "$(cat "$pin")"; then exit 1;fi
test -d "$app"
codesign --force --sign - "$app"
if bash uninstall.sh --yes; then exit 1; fi
if bash install.sh --no-launch; then exit 1; fi
mv "$app" "$work/unsigned.app"
mv "$HOME/Applications/Saved.app" "$app"
echo 'replaced and mismatched app protected'
bash install.sh --no-launch
cmp "$pin" "$work/original"
test -d "$HOME"/Applications/.Perch-backup-*/Previous.app
echo 'repeat upgrade OK'
printf 'n\n' | bash uninstall.sh || test -d "$app"
test -d "$app"
bash uninstall.sh --yes
test ! -e "$app"
cmp "$pin" "$work/original"
echo 'uninstall OK'
