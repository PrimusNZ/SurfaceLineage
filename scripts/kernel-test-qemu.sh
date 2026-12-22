#!/usr/bin/env bash
# Stage 1 kernel test: boot the SurfaceLineage kernel in QEMU (q35, KVM, OVMF) with a busybox
# initramfs and load every vendor module against the real GKI.
#
# Missing-hardware errors (ENODEV and the like) are expected in a VM. Unknown symbols,
# symbol version mismatches and invalid module formats are real failures.
#
# Usage: scripts/kernel-test-qemu.sh [dist-dir]   (default: newest ../out/kernel-*)
# Output: <dist-dir>/qemu-test/{serial.log,initramfs.cpio.zst,result.txt}
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="${1:-$(ls -d "$REPO_ROOT"/../out/kernel-* | sort | tail -1)}"
DIST="$(cd "$DIST" && pwd)"
OUT="$DIST/qemu-test"
WORK="${WORK_DIR:-$REPO_ROOT/../work/qemu-test}"
KREL="$(sed -n 's/^kernel_release=//p' "$DIST/gki-info.txt")"
[ -n "$KREL" ] || { echo "no kernel_release in $DIST/gki-info.txt"; exit 1; }

# shellcheck source=scripts/lib-test-rootfs.sh
source "$REPO_ROOT/scripts/lib-test-rootfs.sh"

rm -rf "$WORK" "$OUT"
mkdir -p "$WORK" "$OUT"
ROOT="$WORK/root"
fetch_busybox_static "$WORK/debs"
make_busybox_root "$ROOT" "$WORK/debs"
install_modules "$DIST" "$ROOT" "$KREL"

cat > "$ROOT/init" <<'EOF'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sys /sys
/bin/setup-dev
# GKI: built-in cmdline has console=ttynull and no legacy UARTs by default
# (8250.nr_uarts=4 on the cmdline creates ttyS0); write to it directly
exec >/dev/ttyS0 2>&1
echo "=== SURFACELINEAGE QEMU TEST: $(uname -r) ==="
/bin/load-vendor-modules /dev/ttyS0
echo "=== SURFACELINEAGE QEMU TEST DONE ==="
poweroff -f
EOF
chmod +x "$ROOT/init"

(cd "$ROOT" && find . -print0 | cpio --null -o -H newc --quiet) | zstd -q -19 -T0 > "$OUT/initramfs.cpio.zst"

OVMF_CODE=/usr/share/OVMF/OVMF_CODE_4M.fd
OVMF_VARS_SRC=/usr/share/OVMF/OVMF_VARS_4M.fd
fw=()
if [ -f "$OVMF_CODE" ] && [ -f "$OVMF_VARS_SRC" ]; then
  cp "$OVMF_VARS_SRC" "$WORK/OVMF_VARS.fd"
  fw=(-drive "if=pflash,format=raw,unit=0,readonly=on,file=$OVMF_CODE"
      -drive "if=pflash,format=raw,unit=1,file=$WORK/OVMF_VARS.fd")
fi
accel=tcg; [ -w /dev/kvm ] && accel=kvm
timeout 600 qemu-system-x86_64 \
  -machine q35,accel=$accel -cpu max -smp 4 -m 4G "${fw[@]}" \
  -kernel "$DIST/bzImage" -initrd "$OUT/initramfs.cpio.zst" \
  -append "8250.nr_uarts=4 console=ttyS0,115200 earlyprintk=serial,ttyS0,115200 panic=-1 loglevel=4" \
  -audiodev none,id=snd0 -device intel-hda -device hda-duplex,audiodev=snd0 -device qemu-xhci -device usb-tablet \
  -nic user,model=e1000e \
  -display none -serial "file:$OUT/serial.log" -monitor none -no-reboot || true

grep -q '=== SURFACELINEAGE QEMU TEST DONE ===' "$OUT/serial.log" || { echo "FAIL: test did not complete (see $OUT/serial.log)"; exit 1; }
sed -n '/^RESULT /p; /^MODULE-FAIL /p; /^REAL-ERROR /p; /^SUMMARY /p' "$OUT/serial.log" | tr -d '\r' > "$OUT/result.txt"
cat "$OUT/result.txt"
grep -q '^SUMMARY real_errors=0 ' "$OUT/result.txt"
