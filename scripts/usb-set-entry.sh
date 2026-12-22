#!/usr/bin/env bash
# Choose which systemd-boot entry the Surface boots by default, by editing only loader/loader.conf on
# the approved stick's EFI partition (no keyboard needed on the tablet).
# Usage: scripts/usb-set-entry.sh <intel|safe|debug>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
case "${1:-}" in
  intel) ENTRY='surfacelineage*' ;;   # the Intel entry carries a boot counter (surfacelineage+N.conf)
  safe)  ENTRY=surfacelineage-safe.conf ;;
  debug) ENTRY=surfacelineage-debug.conf ;;
  *) echo "usage: $0 <intel|safe|debug>"; exit 1 ;;
esac
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
[ "$ENTRY" = 'surfacelineage*' ] || "$MT/mdir" -i "$ESP" ::/loader/entries/ | grep -q -i "${ENTRY%.conf}" || die "entry $ENTRY not on the stick"
TMP="$(mktemp)"; printf 'default %s\ntimeout 5\nconsole-mode keep\n' "$ENTRY" > "$TMP"
"$MT/mcopy" -o -i "$ESP" "$TMP" ::/loader/loader.conf; rm -f "$TMP"; sync
echo "default boot entry on the stick is now: $ENTRY"
"$MT/mtype" -i "$ESP" ::/loader/loader.conf | sed 's/^/  /'
