#!/usr/bin/env bash
# Copy the SurfaceDroid device tree from the repo into the AOSP tree (<aosp>/device/surfacedroid).
# The repo is the source of truth: edit there, then run this (scripts/aosp-build.sh does it).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AOSP="${1:-${AOSP_DIR:-$REPO_ROOT/../aosp}}"
[ -L "$AOSP/device/surfacedroid" ] && rm "$AOSP/device/surfacedroid"
mkdir -p "$AOSP/device/surfacedroid"
cp -a --remove-destination "$REPO_ROOT/device/surfacedroid/." "$AOSP/device/surfacedroid/"
# drop files that were removed from the repo
(cd "$AOSP/device/surfacedroid" && find . -type f | while read -r f; do [ -e "$REPO_ROOT/device/surfacedroid/$f" ] || rm -f "$f"; done)
