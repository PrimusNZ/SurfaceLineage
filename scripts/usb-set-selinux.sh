#!/usr/bin/env bash
# Switch SELinux on the approved stick without rebuilding: rewrites androidboot.selinux in every
# boot entry's bootconfig (EFI:/surfacelineage/a/bootconfig-*.img). Nothing else changes.
# Usage: scripts/usb-set-selinux.sh <permissive|enforcing>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$REPO_ROOT/scripts/lib-target-usb.sh"
MODE="${1:-}"; case "$MODE" in permissive|enforcing) ;; *) echo "usage: $0 <permissive|enforcing>"; exit 1 ;; esac
check_target_usb
if lsblk -no MOUNTPOINTS "$DEV" | grep -q .; then die "$DEV has mounted partitions"; fi
ESP="$(target_part EFI)"
MT="$REPO_ROOT/../work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT
for f in $("$MT/mdir" -b -i "$ESP" ::/surfacelineage/a/ | grep -E '/bootconfig-[^/]*\.img$'); do
  "$MT/mcopy" -o -i "$ESP" "$f" "$W/in.img"
  mapfile -t params < <(python3 -I -c '
import sys; d=open(sys.argv[1],"rb").read()
d=d[:d.rfind(b"#BOOTCONFIG\n")-8].rstrip(b"\0").decode()
print("\n".join(l for l in d.splitlines() if l and not l.startswith("androidboot.selinux=")))' "$W/in.img")
  args=("${params[@]}"); [ "$MODE" = permissive ] && args+=(androidboot.selinux=permissive)
  python3 -I "$REPO_ROOT/scripts/mkbootconfig.py" "$W/out.img" "${args[@]}"
  "$MT/mcopy" -o -i "$ESP" "$W/out.img" "$f"
  echo "$f: selinux $MODE"
done
sync
