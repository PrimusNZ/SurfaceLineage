#!/usr/bin/env bash
# Make the boot files of a system copy from a LineageOS build: a FAT32 image with the kernel, the
# initramfs and one Android bootconfig per boot entry. It is the bootfs partition of an over-the-air
# update; the boot control service copies the files from there to the EFI partition, where
# systemd-boot can load them. scripts/lineage-image.sh puts the same files on the stick's EFI
# partition. What differs between disks and copies is on the kernel command line in the boot entries.
# Usage: scripts/lineage-bootfs.sh <out-image>
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${LINEAGE_DIR:-$TOP/lineage}"
P="${PRODUCT_OUT:-$TREE/out/target/product/surface}"
LZ4="${LZ4:-$TREE/out/host/linux-x86/bin/lz4}"
MT="${MTOOLS_DIR:-$TOP/work/test-usb/sysroot/usr/bin}"
export MTOOLS_SKIP_CHECK=1
OUT="${1:?usage: $0 <out-image>}"
BOOTFS_MB=128   # also in installer.sh
for f in kernel vendor_ramdisk.img ramdisk.img; do [ -e "$P/$f" ] || { echo "missing $P/$f (build first)"; exit 1; }; done
[ -x "$MT/mcopy" ] || { echo "mtools not found: run scripts/kernel-test-usb.sh once"; exit 1; }
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

# One initramfs: the vendor ramdisk (first stage, fstab, SATA modules) followed by the generic ramdisk,
# as one cpio in a single legacy-LZ4 stream. Two separately compressed ramdisks loaded back to back
# can fail to decode in the kernel ("rootfs image is not initramfs (Decoding failed)").
"$LZ4" -dc "$P/vendor_ramdisk.img" > "$W/initramfs.cpio"
"$LZ4" -dc "$P/ramdisk.img" >> "$W/initramfs.cpio"
"$LZ4" -l -12 --favor-decSpeed -c < "$W/initramfs.cpio" > "$W/initramfs.img"

# Kernel options that belong to the build. "kernel." keys in the bootconfig are added to the kernel
# command line, so updates can change them. (Options the kernel reads very early, such as loglevel,
# don't work here: those are in the boot entries.)
# snd_hda_intel.position_fix=1: the Surface's Intel HDA controller misreports its DMA position
# ("IRQ timing workaround is activated"); recording stalled and playing and recording at the same
# time silenced the speaker. Read the position from the LPIB register instead. (libmodprobe passes
# module options from the kernel command line to the module when ueventd or the loader loads it.)
# serialno: shown only when the firmware has no serial number. init reads the real one from there
# (android/patches/system/core/0001).
COMMON=(androidboot.hardware=surface androidboot.force_normal_boot=1
  androidboot.verifiedbootstate=orange androidboot.veritymode=enforcing androidboot.serialno=Unavailable
  kernel.firmware_class.path=/vendor/firmware kernel.snd_hda_intel.position_fix=1)
# SELinux is enforcing unless SURFACELINEAGE_SELINUX=permissive is set. Android's init enforces the
# policy when the option isn't there. The safe graphics and debug entries always stay permissive, so
# there's a way to start if something is blocked.
SELINUX="${SURFACELINEAGE_SELINUX:-enforcing}"
case "$SELINUX" in
  permissive) NORMAL=(androidboot.selinux=permissive) ;;
  enforcing) NORMAL=() ;;
  *) echo "SURFACELINEAGE_SELINUX must be permissive or enforcing, not $SELINUX"; exit 1 ;;
esac
# DEVELOPMENT DEFAULTS: boot logs are saved (surface-bootlog.sh), and KernelSU grants root to the shell
# (adb) user without asking. Set SURFACELINEAGE_DEV_DEFAULTS=false (and the same in
# surface_common.mk) before a release.
[ "${SURFACELINEAGE_DEV_DEFAULTS:-true}" = true ] \
  && COMMON+=(androidboot.surfacelineage.bootlog=1 kernel.kernelsu.allow_shell=1)
bootconfig() { python3 -I "$REPO_ROOT/scripts/mkbootconfig.py" "$W/bootconfig-$1.img" "${COMMON[@]}" "${@:2}"; }
bootconfig intel androidboot.hardware.gpu=intel "${NORMAL[@]}"
bootconfig safe  androidboot.hardware.gpu=swiftshader androidboot.console=ttyS0 androidboot.selinux=permissive
bootconfig debug androidboot.hardware.gpu=intel androidboot.selinux=permissive

rm -f "$OUT"
mkfs.fat -F 32 -n SLSYSTEM -C "$OUT" $((BOOTFS_MB * 1024)) >/dev/null
"$MT/mcopy" -i "$OUT" "$P/kernel" "$W/initramfs.img" "$W"/bootconfig-*.img ::/
echo "bootfs: $OUT (SELinux $SELINUX, kernel $(stat -Lc %s "$P/kernel"), initramfs $(stat -c %s "$W/initramfs.img") bytes)"
