#!/usr/bin/env bash
# Boot a SurfaceLineage disk image in QEMU (q35, KVM, OVMF) from a SATA (AHCI) disk, with the
# "safe graphics" entry (serial console on ttyS0), and report how far Android gets.
# QEMU has no display device our GKI can drive, so this checks boot progress, not the UI.
# Usage: scripts/lineage-test-qemu.sh [image] [seconds before the guest diagnostics run]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
IMG="${1:-$REPO_ROOT/out/android/surfacelineage.img}"
SECS="${2:-300}"
OUT="${OUT_DIR:-$REPO_ROOT/out/android/qemu-test}"
MT="$TOP/work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
mkdir -p "$OUT"
TEST_IMG="$OUT/test.img"
cp --sparse=always "$IMG" "$TEST_IMG"
# Boot the safe-graphics entry, with user data on the disk instead of in RAM: add a partition for it
truncate -s +4G "$TEST_IMG"
sfdisk -q --relocate gpt-bak-std "$TEST_IMG"
echo 'type=0FC63DAF-8483-4772-8E79-3D69D8477DE4, name="userdata"' | sfdisk -q --append "$TEST_IMG"
# (profile 1 of the signed boot file: safe graphics, see scripts/lineage-bootfs.sh)
"$MT/mcopy" -o -i "$TEST_IMG@@1M" ::/loader/loader.conf "$OUT/"
sed -i 's/^default .*/default surfacelineage-a-safe.conf/' "$OUT/loader.conf"
printf 'title   SurfaceLineage (safe graphics)\nefi     /surfacelineage/a/system.efi\noptions @1\n' > "$OUT/surfacelineage-a-safe.conf"
# SELinux: permissive like the image's safe entry, so one run shows every denial without blocking
# boot (QEMU_SELINUX=enforcing to test the policy). Secure Boot is off here, so other boot options than
# the ones inside the boot file count.
if [ "${QEMU_SELINUX:-permissive}" != permissive ]; then
  "$MT/mcopy" -o -i "$TEST_IMG@@1M" ::/surfacelineage/a/system.efi "$OUT/system.efi"
  TOOLS="${SECURE_BOOT_TOOLS:-$TOP/work/secure-boot}"
  CMDLINE="$(PYTHONPATH="$TOOLS/python" python3 -sB -c '
import pefile, sys
lines = [s.get_data()[:s.Misc_VirtualSize].decode() for s in pefile.PE(sys.argv[1], fast_load=True).sections if s.Name.rstrip(b"\0") == b".cmdline"]
print(lines[1].strip("\0\n"))' "$OUT/system.efi")"
  rm -f "$OUT/system.efi"
  sed -i "s|^options .*|options @1 ${CMDLINE/androidboot.selinux=permissive/androidboot.selinux=$QEMU_SELINUX}|" "$OUT/surfacelineage-a-safe.conf"
fi
"$MT/mcopy" -o -i "$TEST_IMG@@1M" "$OUT/loader.conf" ::/loader/loader.conf
"$MT/mcopy" -o -i "$TEST_IMG@@1M" "$OUT/surfacelineage-a-safe.conf" ::/loader/entries/
cp /usr/share/OVMF/OVMF_VARS_4M.fd "$OUT/vars.fd"
rm -f "$OUT/serial.log" "$OUT/diag.txt" "$OUT/serial.sock"
# Serial on a unix socket: lineage-qemu-console.py logs it and, after the wait, runs diagnostics in
# the guest's userdebug console shell (diag.txt).
timeout "$((SECS + 120))" qemu-system-x86_64 -machine q35,accel=kvm -cpu host -smp 4 -m 4G \
  -drive if=pflash,format=raw,unit=0,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
  -drive if=pflash,format=raw,unit=1,file="$OUT/vars.fd" \
  -drive if=none,id=disk0,format=raw,file="$TEST_IMG" -device ide-hd,drive=disk0,bus=ide.0 \
  -audiodev none,id=snd0 -device intel-hda -device hda-duplex,audiodev=snd0 \
  -device qemu-xhci -device usb-kbd -device usb-tablet -nic user,model=e1000e \
  -display none -serial "unix:$OUT/serial.sock,server=on,wait=off" -monitor none -no-reboot &
QPID=$!
python3 -I "$REPO_ROOT/scripts/lineage-qemu-console.py" "$OUT/serial.sock" "$OUT/serial.log" "$SECS" "$OUT/diag.txt" || true
kill "$QPID" 2>/dev/null; wait "$QPID" 2>/dev/null || true
rm -f "$TEST_IMG"
S="$(tr -d '\r' < "$OUT/serial.log" | sed 's/\x1b\[[0-9;?=]*[a-zA-Z]//g')"
echo "== milestones"
for m in 'Run /init as init process' 'init: init first stage started' 'init: init second stage started' \
         'servicemanager' 'vold' 'surfaceflinger' 'zygote' 'system_server' 'boot_completed=1|sys.boot_completed.*1' ; do
  if echo "$S" | grep -q -i -E "$m"; then echo "  [x] $m"; else echo "  [ ] $m"; fi
done
echo "== errors"
echo "$S" | grep -E -i 'Kernel panic|panic|Failed to mount|first_stage_mount|fs_mgr.*(failed|error)|init: .*(failed|Unable)|Oops|BUG:' | head -25
echo "== tail"; echo "$S" | tail -15
echo "== guest diagnostics: $OUT/diag.txt"
