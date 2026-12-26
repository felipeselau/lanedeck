#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="${APP_OUTPUT:-dist}"
app="$(scripts/bundle.sh | tail -1)"
name="$(basename "$app" .app)"
dmg="$output/$name.dmg"

staging="$(mktemp -d)"
trap 'rm -rf "$staging"' EXIT
cp -R "$app" "$staging/"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "$name" -srcfolder "$staging" -ov -format UDZO "$dmg"
hdiutil verify -quiet "$dmg"
(cd "$output" && shasum -a 256 "$(basename "$dmg")" > "$(basename "$dmg").sha256")
echo "$dmg"
