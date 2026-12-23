#!/usr/bin/env bash
# Choose which boot menu entry the Surface boots by default, by editing only rEFInd's
# default_selection in EFI/BOOT/refind.conf on the approved stick (no keyboard needed on the tablet;
# the menu also works by touch).
# Usage: scripts/usb-set-entry.sh <intel|safe|debug>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
case "${1:-}" in
  intel) N=1 ;;
  safe)  N=2 ;;
  debug) N=3 ;;
  *) echo "usage: $0 <intel|safe|debug>"; exit 1 ;;
esac
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
"$MT/mcopy" -o -i "$ESP" ::/EFI/BOOT/refind.conf "$TMP" || die "no rEFInd config on the stick"
sed -i "s/^default_selection .*/default_selection $N/" "$TMP"
"$MT/mcopy" -o -i "$ESP" "$TMP" ::/EFI/BOOT/refind.conf; sync
echo "default boot entry on the stick is now: $1 (entry $N)"
grep -E '^default_selection|^menuentry' "$TMP" | sed 's/^/  /'
