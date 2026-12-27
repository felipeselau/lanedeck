#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source_folder="${1:?Give the folder with the pictures of the Captures workflow.}"
fresh="$(mktemp -d)"
trap 'rm -rf "$fresh"' EXIT
cp "$source_folder"/*.png "$fresh"/
python3 scripts/blank.py "$fresh"
chmod 755 "$fresh"
mkdir -p captures
rm -rf captures/screens
mv "$fresh" captures/screens
python3 scripts/manifest.py "$source_folder/source.json"
echo "$(find captures/screens -type f | wc -l | tr -d ' ') captures"
