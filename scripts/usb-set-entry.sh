#!/usr/bin/env bash
# Choose which boot entry the approved stick starts, by editing only the default in
# loader/loader.conf (systemd-boot shows no menu on the tablet).
# permissive is the normal entry with SELinux permissive.
# Usage: scripts/usb-set-entry.sh <intel|safe|debug|permissive>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
case "${1:-}" in
  intel) E=surfacelineage-a.conf ;;
  safe|debug|permissive) E=surfacelineage-a-$1.conf ;;
  *) echo "usage: $0 <intel|safe|debug|permissive>"; exit 1 ;;
esac
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
"$MT/mcopy" -o -i "$ESP" ::/loader/loader.conf "$TMP" || die "no systemd-boot settings on the stick"
"$MT/mdir" -b -i "$ESP" "::/loader/entries/$E" >/dev/null 2>&1 || die "$E is not on the stick"
sed -i "s/^default .*/default $E/" "$TMP"
"$MT/mcopy" -o -i "$ESP" "$TMP" ::/loader/loader.conf; sync
echo "default boot entry on the stick is now: $1 ($E)"
