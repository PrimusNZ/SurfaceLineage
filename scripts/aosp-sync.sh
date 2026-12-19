#!/usr/bin/env bash
# Sync AOSP (android-latest-release = Android 17 QPR2) for SurfaceDroid.
# Usage: scripts/aosp-sync.sh [aosp-dir]   (default: ../aosp next to the repo)
# Shallow (--depth=1), current revisions only; re-running updates the tree.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AOSP="${1:-${AOSP_DIR:-$REPO_ROOT/../aosp}}"
BRANCH="${AOSP_BRANCH:-android-latest-release}"
JOBS="${SYNC_JOBS:-8}"
export PATH="$HOME/bin:$PATH"
mkdir -p "$AOSP"
cd "$AOSP"
[ -d .repo ] || repo init -u https://android.googlesource.com/platform/manifest -b "$BRANCH" --depth=1 --no-clone-bundle
start=$(date +%s)
repo sync -c --no-tags --optimized-fetch --force-sync -j"$JOBS" --fail-fast
echo "synced in $(( ($(date +%s) - start) / 60 )) min; size $(du -sh . | cut -f1)"
