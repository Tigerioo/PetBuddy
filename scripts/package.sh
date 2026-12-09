#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ADDON_DIR="$ROOT_DIR/PetBuddy"
TOC_FILE="$ADDON_DIR/PetBuddy.toc"

if [ ! -f "$TOC_FILE" ]; then
  echo "ERROR: Missing $TOC_FILE" >&2
  exit 1
fi

VERSION="$(awk -F': ' '/^## Version:/{gsub(/\r/,"",$2); print $2; exit}' "$TOC_FILE")"
VERSION="${VERSION:-0.1.0}"
OUT_DIR="$ROOT_DIR/dist"
OUT_ZIP="$OUT_DIR/PetBuddy-v${VERSION}.zip"

mkdir -p "$OUT_DIR"
rm -f "$OUT_ZIP"

(
  cd "$ROOT_DIR"
  zip -r "$OUT_ZIP" PetBuddy \
    -x "*.DS_Store" "*/.DS_Store" "*.bak" "*.swp" "*~"
)

echo "Built release package: $OUT_ZIP"
unzip -l "$OUT_ZIP"
