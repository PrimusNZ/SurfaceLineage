#!/usr/bin/env bash
# Make a compressed copy of a SurfaceLineage disk image for sharing/downloading (balenaEtcher and
# Rufus write .img.xz directly; for dd: `xz -dc img.xz | dd of=...`), plus its sha256.
# Usage: scripts/image-compress.sh [image] [output.img.xz]
#   default: ../out/android/surfacelineage.img, compressed next to the image
# For a download next to the updates, for example ../out/ota/usb/surfacelineage-24.0-<build>.img.xz.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-$REPO_ROOT/../out/android/surfacelineage.img}"
XZ="${2:-$IMG.xz}"
[ -f "$IMG" ] || { echo "image $IMG not found"; exit 1; }
[[ "$XZ" == *.img.xz ]] || { echo "the output's name must end in .img.xz"; exit 1; }
mkdir -p "$(dirname "$XZ")"
xz -T0 -6 -c "$IMG" > "$XZ.tmp"
xz -t "$XZ.tmp"
chmod 644 "$XZ.tmp"; mv "$XZ.tmp" "$XZ"
(cd "$(dirname "$XZ")" && sha256sum "$(basename "$XZ")" > "$(basename "$XZ").sha256" && chmod 644 "$(basename "$XZ").sha256")
ls -la "$XZ"; cat "$XZ.sha256"
