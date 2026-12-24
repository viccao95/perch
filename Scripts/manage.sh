#!/bin/bash
set -euo pipefail
umask 077
fail() { echo "$*" >&2; exit 1; }
mode=$1; shift
app="$HOME/Applications/Perch.app"
launch=yes
confirm=no
while (( $# )); do
  case "$1" in
    --app) app=${2:?Specify an absolute path ending in /Perch.app}; shift ;;
    --no-launch) [[ "$mode" == install ]] || fail "Unexpected option"; launch=no ;;
    --yes) [[ "$mode" == uninstall ]] || fail "Unexpected option"; confirm=yes ;;
    --help) echo "bash install.sh [--app /path/to/Perch.app] [--no-launch]"
            echo "bash uninstall.sh [--app /path/to/Perch.app] [--yes]"; exit ;;
    *) fail "Unknown option: $1" ;;
  esac
  shift
done
[[ "$app" == /*/Perch.app && ! -L "$app" ]] || fail "Expected an absolute, non-symlink Perch.app path"
if [[ -e "$app" ]]; then
  identifier=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist" 2>/dev/null || true)
  [[ "$identifier" == app.perch.desktop ]] || fail "Target is not Perch. No files changed."
elif [[ "$mode" == uninstall ]]; then
  echo "No Perch at $app"; exit 0
fi
pin="$HOME/Library/Application Support/Perch/signing-id"
[[ ! -L "$pin" ]] || fail "Refusing symbolic link at signing-id"
if [[ -e "$app" && ! -f "$pin" ]]; then
  fail "Missing signing-id for existing Perch. Restore its original pin or move the old app aside."
fi
[[ $(uname -m) == arm64 && $(sw_vers -productVersion | cut -d. -f1) -ge 14 ]] || fail "Requires Apple Silicon and macOS 14 or later."
source Scripts/toolchain.sh
perch_select_tools || fail "No compatible SwiftUI toolchain. Install or update Xcode Command Line Tools and verify your Xcode setup."
if [[ ! -f "$pin" ]]; then
  [[ -z "${PERCH_SIGNING_ID:-}" ]] || fail "Pin your existing PERCH_SIGNING_ID in $pin before installing."
  /bin/bash Scripts/init-signing.sh "${PERCH_SIGNING_KEYCHAIN:-}"
fi
identity=$(cat "$pin")
[[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] || fail "Invalid signing-id. Restore the original fingerprint."
verify() {
  codesign --verify --strict --deep -R="identifier \"app.perch.desktop\" and certificate leaf = H\"$identity\"" "$1" ||
    fail "Signature mismatch. Existing installation preserved."
}
stamp=absent
if [[ -e "$app" ]]; then
  stamp=$(stat -f '%d:%i' "$app")
  verify "$app"
fi
if [[ "$mode" == uninstall ]]; then
  echo "Move $app to Trash? Preferences and signing identity will stay."
  echo "Remove any hook that references this app separately before uninstalling."
  if [[ "$confirm" != yes ]]; then
    read -r -p "Move to Trash [y/N]? " choice || choice=no
    [[ "$choice" == y || "$choice" == Y ]] || fail "Cancelled."
  fi
fi
parent=$(dirname "$app")
mkdir -p "$parent"
parent=$(cd "$parent" && pwd -P)
app="$parent/Perch.app"
temp=$(mktemp -d "${TMPDIR:-/tmp}/perch-install.XXXXXXXX")
trap 'rm -rf "$temp"' EXIT
swiftc -module-cache-path "${TMPDIR:-/tmp}/perch-swift" Sources/Updates.swift Scripts/Manage.swift -o "$temp/manage"
if [[ "$mode" == uninstall ]]; then
  "$temp/manage" uninstall "$app" "$stamp" "$identity"
  exit
fi
stage=$(mktemp -d "$parent/.Perch-backup-XXXXXXXX")
candidate="$stage/Previous.app"
echo "Building Perch for $app"
if ! APP_DEST="$candidate" /bin/bash build.sh; then
  rm -rf "$stage"; fail "Build failed. Existing installation preserved."
fi
verify "$candidate"
if [[ "$stamp" != absent ]]; then
  verify "$app"
  requirement() { codesign -dr - "$1" 2>&1 | grep '^designated =>'; }
  old=$(requirement "$app")
  new=$(requirement "$candidate")
  [[ "$old" == "$new" ]] || fail "Designated requirement changed. Refusing upgrade."
fi
"$temp/manage" install "$app" "$stamp" "$identity" "$candidate" "$launch"
