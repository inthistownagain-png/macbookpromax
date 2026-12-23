#!/bin/bash
# Optional, run once. Creates a self-signed certificate in your login keychain so macOS sees each
# rebuild as the same app and keeps its permissions. It is only good for your own Mac.
# Undo: delete "FaceLatch Local Signing" in Keychain Access.
set -euo pipefail
name="FaceLatch Local Signing"
if security find-certificate -c "$name" >/dev/null 2>&1; then echo "Already there."; exit 0; fi

dir=$(mktemp -d); trap 'rm -rf "$dir"' EXIT
chmod 700 "$dir"
cat > "$dir/config" <<EOF
[req]
distinguished_name = name
x509_extensions = usage
prompt = no
[name]
CN = $name
[usage]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
EOF
pass=$(/usr/bin/openssl rand -hex 16)
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$dir/config" \
  -keyout "$dir/key" -out "$dir/cert" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$dir/key" -in "$dir/cert" -name "$name" -out "$dir/p12" -passout "pass:$pass"
# Only Apple's codesign tool may use the key without asking.
security import "$dir/p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$pass" -T /usr/bin/codesign
echo "Done. If codesign asks for access to the key, choose Always Allow."
