#!/usr/bin/env bash
# Sync LineageOS (lineage-24.0, Android 17) for SurfaceLineage.
# Usage: scripts/lineage-sync.sh [tree-dir]   (default: ../lineage next to the repo)
# Shallow (--depth=1) with Git LFS; retries and repeats on googlesource rate limits.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
BRANCH="${LINEAGE_BRANCH:-lineage-24.0}"
JOBS="${SYNC_JOBS:-4}"
export PATH="$HOME/bin:$PATH"
git lfs version >/dev/null 2>&1 || { echo "git-lfs is required (apt-get install git-lfs)"; exit 1; }
mkdir -p "$TREE"
cd "$TREE"
[ -d .repo ] || repo init -u https://github.com/LineageOS/android.git -b "$BRANCH" --git-lfs --depth=1 --no-clone-bundle
start=$(date +%s)
for attempt in 1 2 3 4 5 6; do
  if repo sync -c --no-tags --optimized-fetch --force-sync -j"$JOBS" --retry-fetches=5; then break; fi
  echo "sync attempt $attempt incomplete; retrying in $((attempt * 120)) s"
  sleep $((attempt * 120))
done
echo "synced in $(( ($(date +%s) - start) / 60 )) min"
