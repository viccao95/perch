#!/bin/bash
# Pin a local signing identity by certificate fingerprint, never by display name.
set -euo pipefail
app="${1:?Expected the path to a built Perch.app}"
pin="$HOME/Library/Application Support/Perch/signing-id"
identity="${PERCH_SIGNING_ID:-}"
if [[ -e "$pin" ]]; then
  pinned=$(cat "$pin")
  if [[ -z "$pinned" || ( -n "$identity" && "$identity" != "$pinned" ) ]]; then
    echo "Perch signing identity differs from the local pin. Stopping." >&2
    exit 1
  fi
  identity="$pinned"
fi
if [[ -z "$identity" ]]; then
  echo "No local identity configured. Ad hoc builds can lose Accessibility access on update." >&2
  /usr/bin/codesign --force --sign - "$app"
else
  [[ "$identity" =~ ^[[:xdigit:]]{40}$ ]] || { echo "Invalid Perch signing fingerprint" >&2; exit 1; }
  set -- --force --sign "$identity" --timestamp=none
  if [[ -n "${PERCH_SIGNING_KEYCHAIN:-}" ]]; then set -- "$@" --keychain "$PERCH_SIGNING_KEYCHAIN"; fi
  /usr/bin/codesign "$@" "$app"
  /usr/bin/codesign --verify --strict -R="identifier \"app.perch.desktop\" and certificate leaf = H\"$identity\"" "$app"
  dr=$(/usr/bin/codesign -dr - "$app" 2>&1)
  if [[ "$dr" == *"designated => cdhash"* ]]; then
    echo "Unstable designated requirement. Refusing this build." >&2
    exit 1
  fi
fi
/usr/bin/codesign --verify --strict --deep "$app"
