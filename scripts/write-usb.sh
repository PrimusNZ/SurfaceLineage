#!/usr/bin/env bash
# Write a SurfaceLineage image to the one approved USB stick (config/target-usb.conf), verify by
# read-back. Refuses unless the /dev/disk/by-id link exists and resolves to a removable USB
# disk with the configured serial and size that has nothing mounted. Never takes a /dev/sdX argument.
# Default: writes only the image's data (sparse; plus the first 16 MiB of each partition, so old
# filesystems are wiped) and verifies those ranges. --full writes and verifies every byte.
# Usage: scripts/write-usb.sh [--full] <image>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FULL=0; [ "${1:-}" = --full ] && { FULL=1; shift; }
IMG="${1:?usage: write-usb.sh [--full] <image>}"
# shellcheck source=config/target-usb.conf
source "$REPO_ROOT/config/target-usb.conf"
die() { echo "REFUSED: $*" >&2; exit 1; }

[ -f "$IMG" ] || die "image $IMG not found"
[ -L "$TARGET_BY_ID" ] || die "approved stick not present ($TARGET_BY_ID missing)"
DEV="$(readlink -f "$TARGET_BY_ID")"
NAME="$(basename "$DEV")"
[ -b "$DEV" ] && [ -e "/sys/block/$NAME" ] || die "$TARGET_BY_ID does not resolve to a whole disk ($DEV)"
[ "$(lsblk -dno TRAN "$DEV" | tr -d ' ')" = usb ] || die "$DEV is not a USB disk"
[ "$(cat "/sys/block/$NAME/removable")" = 1 ] || die "$DEV is not removable"
[ "$(udevadm info --query=property --name="$DEV" | sed -n 's/^ID_SERIAL_SHORT=//p')" = "$TARGET_SERIAL" ] || die "$DEV serial does not match"
[ "$(lsblk -bdno SIZE "$DEV" | tr -d ' ')" = "$TARGET_SIZE_BYTES" ] || die "$DEV size does not match"
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
IMG_BYTES="$(stat -c %s "$IMG")"
[ "$IMG_BYTES" -le "$TARGET_SIZE_BYTES" ] || die "image ($IMG_BYTES bytes) larger than the stick"

echo "writing $IMG ($((IMG_BYTES / 1048576)) MiB) to $TARGET_BY_ID ($DEV)"
# Write through the by-id path, never a bare /dev/sdX
if [ "$FULL" = 0 ]; then
  python3 -I "$REPO_ROOT/scripts/sparse-write.py" "$IMG" "$TARGET_BY_ID" || die "sparse write/verify failed"
else
  dd if="$IMG" of="$TARGET_BY_ID" bs=4M conv=fsync status=none
  sync
  echo 3 > /proc/sys/vm/drop_caches 2>/dev/null || true
  a="$(sha256sum < "$IMG" | cut -d' ' -f1)"
  b="$(head -c "$IMG_BYTES" "$TARGET_BY_ID" | sha256sum | cut -d' ' -f1)"
  echo "image sha256: $a"
  echo "stick sha256: $b"
  [ "$a" = "$b" ] || die "verification FAILED: stick contents differ from the image"
  echo "VERIFIED"
fi
partprobe "$DEV" 2>/dev/null || true
