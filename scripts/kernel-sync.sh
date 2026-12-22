#!/usr/bin/env bash
# Sync the AOSP android17-6.18 kernel tree and check out the pinned common commit.
# Usage: scripts/kernel-sync.sh [kernel-src-dir]   (default: ../kernel-src next to the repo)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${1:-${KERNEL_SRC:-$REPO_ROOT/../kernel-src}}"
# shellcheck disable=SC1091
source <(grep -E '^[a-z_]+=' "$REPO_ROOT/kernel/manifest.txt")
export PATH="$HOME/bin:$PATH"
command -v repo >/dev/null || { echo "repo not found (install to ~/bin)"; exit 1; }

mkdir -p "$KSRC"
cd "$KSRC"
if [ ! -d .repo ]; then
  repo init -u "$manifest_url" -b "$manifest_branch" --depth=1 --no-clone-bundle
fi
# Keep our local work in common/ intact: only sync if common is not on our branch yet.
if [ -d common/.git ] || [ -f common/.git ]; then
  cur="$(git -C common rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
else
  cur=""
fi
if [ "$cur" != "surfacelineage-6.18" ]; then
  repo sync -c -j"$(nproc)" --no-tags --optimized-fetch
fi

cd common
if ! git cat-file -e "${common_commit}^{commit}" 2>/dev/null; then
  remote="$(git remote | head -1)"
  git fetch --depth=1 "$remote" "$common_commit"
fi
if [ "$cur" = "surfacelineage-6.18" ]; then
  base="$(git merge-base HEAD "$common_commit" 2>/dev/null || true)"
  [ "$base" = "$common_commit" ] || { echo "common is on surfacelineage-6.18 but not based on $common_commit"; exit 1; }
  echo "common already on surfacelineage-6.18 (based on pinned commit)"
else
  git checkout -q --detach "$common_commit"
  echo "common at $(git log -1 --oneline)"
fi
