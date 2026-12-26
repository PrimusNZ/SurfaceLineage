#!/usr/bin/env bash
# Copy SurfaceLineage's saved boot logs (/metadata/bootlog, plus logd's persisted logs if readable)
# from the approved USB stick, mounted read-only. Usage: scripts/usb-read-bootlog.sh [out-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
check_target_usb
# Default: the logs folder inside the web-served output folder, so they can be read in a browser
OUT="${1:-$REPO_ROOT/../out/logs/surface-android-$(date +%Y%m%d-%H%M)}"
META="$(target_part metadata)"
MNT="$(mktemp -d)"
mount -o ro,noload "$META" "$MNT"
trap 'umount "$MNT"; rmdir "$MNT"' EXIT
mkdir -p "$OUT"
echo "metadata partition contents:"; ls -la "$MNT" | sed 's/^/  /'
if [ -d "$MNT/bootlog" ]; then cp -a "$MNT/bootlog/." "$OUT/"; echo "copied bootlog to $OUT"; ls -la "$OUT" | sed 's/^/  /'
else echo "no /metadata/bootlog on the stick"; fi
# Readable by the web server (the copies keep the stick's owner-only permissions otherwise)
chmod -R o+rX "$OUT"
