#!/bin/bash
# An explicit keychain is used for isolated testing.
set -euo pipefail
umask 077
pin="$HOME/Library/Application Support/Perch/signing-id"
[[ ! -e "$pin" && ! -L "$pin" ]] || { echo "Existing signing-id preserved." >&2; exit 1; }
keychain=${1:-"$HOME/Library/Keychains/login.keychain-db"}
echo "Create a local Perch code-signing identity in $keychain?"
echo "Only install trusted sources. Updates signed by this key may retain Accessibility access."
read -r -p "Create identity [y/N]? " choice || choice=no
[[ "$choice" == y || "$choice" == Y ]] || { echo "Cancelled." >&2; exit 1; }
[[ -f "$keychain" ]] || { echo "Keychain not found." >&2; exit 1; }
mkdir -p "$(dirname "$pin")"
dir=$(mktemp -d "${TMPDIR:-/tmp}/perch-key.XXXXXXXX")
trap 'rm -rf "$dir"' EXIT
cd "$dir"
cat >extensions <<'EOF'
[req]
distinguished_name = dn
x509_extensions = signing
[dn]
[signing]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
/usr/bin/openssl req -x509 -newkey rsa:2048 -sha256 -days 3650 -nodes -config extensions \
  -subj "/CN=Perch Local $(uuidgen)" -out cert.pem -keyout identity.pem
cat cert.pem >> identity.pem
fingerprint=$(/usr/bin/openssl x509 -in cert.pem -noout -sha1 -fingerprint | cut -d= -f2 | tr -d :)
[[ "$fingerprint" =~ ^[[:xdigit:]]{40}$ ]]
/usr/bin/security import identity.pem -k "$keychain" -f pemseq -x -T /usr/bin/codesign
(set -C; printf '%s\n' "$fingerprint" > "$pin")
