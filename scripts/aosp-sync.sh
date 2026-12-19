#!/usr/bin/env bash
# Sync AOSP (android-latest-release = Android 17 QPR2) for SurfaceDroid.
# Usage: scripts/aosp-sync.sh [aosp-dir]   (default: ../aosp next to the repo)
# Shallow (--depth=1), current revisions only; re-running updates the tree.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AOSP="${1:-${AOSP_DIR:-$REPO_ROOT/../aosp}}"
BRANCH="${AOSP_BRANCH:-android-latest-release}"
JOBS="${SYNC_JOBS:-4}"
export PATH="$HOME/bin:$PATH"
mkdir -p "$AOSP"
cd "$AOSP"
[ -d .repo ] || repo init -u https://android.googlesource.com/platform/manifest -b "$BRANCH" --depth=1 --no-clone-bundle
# Host toolchains for arm64 build machines are never used on an x86_64 build host (several GB)
mkdir -p .repo/local_manifests
cat > .repo/local_manifests/surfacedroid.xml <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<manifest>
  <remove-project name="platform/prebuilts/clang/host/linux-arm64" />
  <remove-project name="platform/prebuilts/go/linux-arm64" />
  <remove-project name="platform/prebuilts/rust-toolchain/linux-arm64" />
</manifest>
XML
start=$(date +%s)
# googlesource.com rate-limits (HTTP 429 RESOURCE_EXHAUSTED): modest parallelism, retries, and
# repeat the sync until every project is fetched.
for attempt in 1 2 3 4 5 6; do
  if repo sync -c --no-tags --optimized-fetch --force-sync -j"$JOBS" --retry-fetches=5; then break; fi
  echo "sync attempt $attempt incomplete; retrying in $((attempt * 120)) s"
  sleep $((attempt * 120))
done
echo "synced in $(( ($(date +%s) - start) / 60 )) min; size $(du -sh . | cut -f1)"
