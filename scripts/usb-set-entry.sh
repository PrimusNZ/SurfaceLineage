#!/usr/bin/env bash
# Choose what the Surface starts, by editing only the "default" line in systemd-boot's
# loader/loader.conf on the approved stick (there is no boot menu to choose from on the tablet).
# Usage: scripts/usb-set-entry.sh <intel|safe|debug>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
case "${1:-}" in
  intel) ENTRY=surfacelineage ;;
  safe)  ENTRY=surfacelineage-safe ;;
  debug) ENTRY=surfacelineage-debug ;;
  *) echo "usage: $0 <intel|safe|debug>"; exit 1 ;;
esac
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
TMP="$(mktemp)"; trap 'rm -f "$TMP"' EXIT
"$MT/mcopy" -o -i "$ESP" ::/loader/loader.conf "$TMP" || die "no systemd-boot settings on the stick"
"$MT/mdir" -b -i "$ESP" "::/loader/entries/$ENTRY.conf" >/dev/null 2>&1 || die "entry $ENTRY is not on the stick"
sed -i "s/^default .*/default $ENTRY.conf/" "$TMP"
"$MT/mcopy" -o -i "$ESP" "$TMP" ::/loader/loader.conf; sync
echo "the stick now starts: $1 ($ENTRY)"
sed 's/^/  /' "$TMP"
