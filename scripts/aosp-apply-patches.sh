#!/usr/bin/env bash
# Apply SurfaceDroid's AOSP patches: aosp/patches/<project path>/*.patch is applied to
# <aosp>/<project path> with git apply. Idempotent: patches already applied are skipped.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AOSP="${1:-${AOSP_DIR:-$REPO_ROOT/../aosp}}"
cd "$REPO_ROOT/aosp/patches"
find . -name '*.patch' | sort | while read -r p; do
  proj="$(dirname "${p#./}")"
  dir="$AOSP/$proj"
  [ -d "$dir" ] || { echo "missing AOSP project $proj"; exit 1; }
  if git -C "$dir" apply --check -R "$REPO_ROOT/aosp/patches/$p" 2>/dev/null; then
    echo "already applied: $p"
  else
    git -C "$dir" apply "$REPO_ROOT/aosp/patches/$p"
    echo "applied: $p"
  fi
done
