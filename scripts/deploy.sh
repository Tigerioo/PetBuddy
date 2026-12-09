#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT_DIR/PetBuddy"
DST_DIR="/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
DST="$DST_DIR/PetBuddy"

if [ ! -d "$DST_DIR" ]; then
  echo "ERROR: WoW Forever AddOns directory not found: $DST_DIR" >&2
  exit 1
fi

if [ -L "$DST" ]; then
  echo "Updating existing symlink: $DST -> $SRC"
  rm "$DST"
elif [ -e "$DST" ]; then
  echo "ERROR: $DST already exists and is not a symlink. Please remove or back it up first." >&2
  exit 1
fi

ln -s "$SRC" "$DST"
echo "Symlinked successfully:"
ls -la "$DST"
