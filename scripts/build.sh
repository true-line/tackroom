#!/bin/bash
# Builds and signs dist/tackroom and one launcher per harness in dist/launchers.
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

swift build -c release
bin=$(swift build -c release --show-bin-path)
rm -rf dist
mkdir -p dist/launchers
cp "$bin/tackroom" dist/tackroom

entitlements=$(mktemp)
trap 'rm -f "$entitlements"' EXIT

# Usage: sign <file> <identifier> <group suffix>...
sign() {
    local file=$1 identifier=$2
    shift 2
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        echo '<plist version="1.0"><dict><key>com.apple.security.application-groups</key><array>'
        printf "<string>$team.%s</string>\n" "$@"
        echo '</array></dict></plist>'
    } > "$entitlements"
    plutil -lint -s "$entitlements"
    codesign --force --options runtime --timestamp --identifier "$identifier" \
        --entitlements "$entitlements" --sign "$identity" "$file"
    codesign --verify --strict "$file"
}

# Read before signing: afterwards tackroom restarts itself on every run.
groups=$(dist/tackroom groups)
launchers=$(dist/tackroom launchers)

# shellcheck disable=SC2086
sign dist/tackroom ai.true-line.tackroom $groups
for id in $launchers; do
    cp "$bin/tackroom-launch" "dist/launchers/tackroom-$id"
    # One group each, so a harness can only reach its own container.
    sign "dist/launchers/tackroom-$id" "ai.true-line.tackroom.launcher.$id" "ai.true-line.tackroom.$id"
done
echo "Signed dist/tackroom and its launchers for team $team."
