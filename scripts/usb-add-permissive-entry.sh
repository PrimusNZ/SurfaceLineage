#!/usr/bin/env bash
# Add a "SurfaceLineage (SELinux permissive)" boot entry to the approved stick and make it the
# default, without rebuilding: copies the Intel entry's bootconfig with androidboot.selinux=permissive
# added, as a new file. Existing entries and files are left as they are; only loader/loader.conf is
# rewritten. Undo: scripts/usb-set-entry.sh intel (the extra entry can stay).
# Usage: scripts/usb-add-permissive-entry.sh
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

"$MT/mcopy" -i "$ESP" ::/surfacelineage/bootconfig-intel.img "$W/intel.img"
# params = text before the NUL padding/trailer; drop any existing selinux setting
mapfile -t params < <(python3 -I -c '
import sys; d=open(sys.argv[1],"rb").read()
d=d[:d.rfind(b"#BOOTCONFIG\n")-8].rstrip(b"\0").decode()
print("\n".join(l for l in d.splitlines() if l and not l.startswith("androidboot.selinux=")))' "$W/intel.img")
python3 -I "$REPO_ROOT/scripts/mkbootconfig.py" "$W/permissive.img" "${params[@]}" androidboot.selinux=permissive

# entry = the Intel entry (whatever its boot-counter name) with the bootconfig swapped, no counter
INTEL="$("$MT/mdir" -b -i "$ESP" ::/loader/entries/ | grep -E '/surfacelineage(\+[0-9-]+)?\.conf$' | head -1)"
[ -n "$INTEL" ] || die "Intel entry not found on the stick"
"$MT/mcopy" -i "$ESP" "$INTEL" "$W/intel.conf"
sed -e 's|^title .*|title   SurfaceLineage (SELinux permissive)|' -e 's|^sort-key .*|sort-key 15|' \
    -e 's|bootconfig-intel.img|bootconfig-intel-permissive.img|' "$W/intel.conf" > "$W/permissive.conf"

"$MT/mcopy" -o -i "$ESP" "$W/permissive.img" ::/surfacelineage/bootconfig-intel-permissive.img
"$MT/mcopy" -o -i "$ESP" "$W/permissive.conf" ::/loader/entries/surfacelineage-permissive.conf
printf 'default surfacelineage-permissive.conf\ntimeout 5\nconsole-mode keep\n' > "$W/loader.conf"
"$MT/mcopy" -o -i "$ESP" "$W/loader.conf" ::/loader/loader.conf; sync
echo "added and selected:"; "$MT/mtype" -i "$ESP" ::/loader/entries/surfacelineage-permissive.conf | sed 's/^/  /'
strings "$W/permissive.img" | sed 's/^/  /'
