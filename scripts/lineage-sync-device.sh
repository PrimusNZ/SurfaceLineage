#!/usr/bin/env bash
# Copy the SurfaceLineage device tree from the repo into the LineageOS tree (<tree>/device/microsoft).
# The repo is the source of truth: edit there, then run this (scripts/lineage-build.sh does it).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
[ -L "$TREE/device/microsoft" ] && rm "$TREE/device/microsoft"
mkdir -p "$TREE/device/microsoft"
cp -a --remove-destination "$REPO_ROOT/device/microsoft/." "$TREE/device/microsoft/"
# drop files that were removed from the repo
(cd "$TREE/device/microsoft" && find . \( -type f -o -type l \) | while read -r f; do [ -e "$REPO_ROOT/device/microsoft/$f" ] || [ -L "$REPO_ROOT/device/microsoft/$f" ] || rm -f "$f"; done)
