#!/bin/bash
# Builds and signs dist/tackroom.
# Usage: scripts/build.sh "Developer ID Application: Name (TEAMID)"
# With no argument it uses the first Developer ID or Apple Development identity in the keychain.
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${1:-}"
if [ -z "$identity" ]; then
    identities=$(security find-identity -v -p codesigning)
    for kind in "Developer ID Application" "Apple Development"; do
        identity=$(sed -n "s/.*\"\($kind: .*\)\"/\1/p" <<<"$identities" | head -n 1)
        [ -n "$identity" ] && break
    done
fi
[ -n "$identity" ] || { echo "No signing identity found in the keychain." >&2; exit 1; }

# The certificate's OU is the Team ID. The name in parentheses isn't, for Apple Development.
team=$(security find-certificate -c "$identity" -p | openssl x509 -noout -subject -nameopt multiline |
    sed -n 's/^ *organizationalUnitName *= *//p' | head -n 1)
[ -n "$team" ] || { echo "Couldn't read the Team ID from \"$identity\"." >&2; exit 1; }

swift build -c release --product tackroom
mkdir -p dist
cp "$(swift build -c release --show-bin-path)/tackroom" dist/tackroom

entitlements=$(mktemp)
trap 'rm -f "$entitlements"' EXIT
{
    echo '<?xml version="1.0" encoding="UTF-8"?>'
    echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
    echo '<plist version="1.0"><dict><key>com.apple.security.application-groups</key><array>'
    dist/tackroom groups | sed "s|.*|<string>$team.&</string>|"
    echo '</array></dict></plist>'
} > "$entitlements"
plutil -lint -s "$entitlements"

codesign --force --options runtime --timestamp --entitlements "$entitlements" --sign "$identity" dist/tackroom
codesign --verify --strict dist/tackroom
echo "Signed dist/tackroom for team $team."
