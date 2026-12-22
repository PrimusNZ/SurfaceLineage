#!/usr/bin/env bash
# Make a compressed copy of a SurfaceLineage disk image for sharing/downloading (balenaEtcher,
# Rufus and `xz -dc img.xz | dd` all write .img.xz directly), plus its sha256.
# Usage: scripts/image-compress.sh [image]   (default ../out/android/surfacelineage-sp3.img)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-$REPO_ROOT/../out/android/surfacelineage-sp3.img}"
[ -f "$IMG" ] || { echo "image $IMG not found"; exit 1; }
xz -T0 -6 -k -f -c "$IMG" > "$IMG.xz.tmp" && mv "$IMG.xz.tmp" "$IMG.xz"
(cd "$(dirname "$IMG")" && sha256sum "$(basename "$IMG").xz" > "$(basename "$IMG").xz.sha256")
ls -la "$IMG.xz"; cat "$IMG.xz.sha256"
