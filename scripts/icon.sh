#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

folder="$(mktemp -d)"
trap 'rm -rf "$folder"' EXIT
swift build --product WorkApp
"$(swift build --show-bin-path)/WorkApp" --icon "$folder/AppIcon.iconset"
iconutil --convert icns --output Resources/AppIcon.icns "$folder/AppIcon.iconset"
echo Resources/AppIcon.icns
