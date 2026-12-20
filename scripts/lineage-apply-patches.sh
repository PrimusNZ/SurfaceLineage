#!/usr/bin/env bash
# Apply SurfaceLineage's source-tree patches: android/patches/<project path>/*.patch is applied to
# <tree>/<project path> with git apply. Idempotent: patches already applied are skipped.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
cd "$REPO_ROOT/android/patches"
find . -name '*.patch' | sort | while read -r p; do
  proj="$(dirname "${p#./}")"
  dir="$TREE/$proj"
  [ -d "$dir" ] || { echo "missing project $proj"; exit 1; }
  if git -C "$dir" apply --check -R "$REPO_ROOT/android/patches/$p" 2>/dev/null; then
    echo "already applied: $p"
  else
    git -C "$dir" apply "$REPO_ROOT/android/patches/$p"
    echo "applied: $p"
  fi
done
