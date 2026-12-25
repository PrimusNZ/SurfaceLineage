#!/usr/bin/env bash
# Assemble a bootable SurfaceLineage disk image (raw GPT) from a LineageOS build:
#   1 EFI      FAT32: rEFInd, kernel, initramfs (vendor + generic ramdisk), bootconfig per entry
#   2 misc     boot control / bootloader messages
#   3 metadata ext4 (metadata encryption, Virtual A/B state)
#   4 super    dynamic partitions (system, system_ext, product, vendor, vendor_dlkm, system_dlkm; single slot)
#   5 userdata formatted by Android on first boot
# rEFInd boot menu (touch: tap an entry; each has its own icon; first entry after 5 s if untouched):
#   SurfaceLineage                  Intel graphics (Mesa)
#   SurfaceLineage (safe graphics)  SwiftShader, serial console on ttyS0 (VMs, unsupported GPUs)
#   SurfaceLineage (debug)          Intel graphics, verbose kernel log
# Every entry saves boot logs to /metadata/bootlog (userdebug).
# SELinux permissive until hardware bring-up is done (policy kept); single slot, no A/B.
# Usage: scripts/lineage-image.sh [out-image] [userdata-GiB]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${LINEAGE_DIR:-$TOP/lineage}"
P="${PRODUCT_OUT:-$TREE/out/target/product/surface}"
HOSTBIN="$TREE/out/host/linux-x86/bin"
IMG="${1:-$TOP/out/android/surfacelineage.img}"
USERDATA_GB="${2:-4}"
WORK="${WORK_DIR:-$TOP/work/lineage-image}"
# rEFInd from Debian's archive (apt-get download verifies it against the signed repository);
# version and package checksum pinned here.
REFIND_DEB_VERSION=0.14.2-2.1
REFIND_DEB_SHA256=c0362e67b8926d1bcb515cda8bff8aebdc4376bf008fba9c7a440a184840a8b6
REFIND_DIR="$TOP/work/refind"
REFIND="$REFIND_DIR/x/usr/share/refind/refind"
if [ ! -f "$REFIND/refind_x64.efi" ]; then
  mkdir -p "$REFIND_DIR"
  (cd "$REFIND_DIR" && apt-get download "refind=$REFIND_DEB_VERSION")
  echo "$REFIND_DEB_SHA256  $REFIND_DIR/refind_${REFIND_DEB_VERSION}_amd64.deb" | sha256sum -c --status \
    || { echo "rEFInd package checksum mismatch"; exit 1; }
  dpkg-deb -x "$REFIND_DIR/refind_${REFIND_DEB_VERSION}_amd64.deb" "$REFIND_DIR/x"
fi
MT="$TOP/work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
for f in kernel vendor_ramdisk.img ramdisk.img super.img; do [ -e "$P/$f" ] || { echo "missing $P/$f (build first)"; exit 1; }; done
[ -x "$MT/mcopy" ] || { echo "mtools not found: run scripts/kernel-test-usb.sh once"; exit 1; }

ESP_MB=512; MISC_MB=4; META_MB=64
SUPER_BYTES=$(sed -n 's/^BOARD_SUPER_PARTITION_SIZE := //p' "$REPO_ROOT/device/microsoft/surface-common/BoardConfigCommon.mk")
SUPER_MB=$((SUPER_BYTES / 1048576)); DATA_MB=$((USERDATA_GB * 1024))
TOTAL_MB=$((1 + ESP_MB + MISC_MB + META_MB + SUPER_MB + DATA_MB + 1))
ESP_UUID="$(python3 -c 'import uuid; print(uuid.uuid4())')"
KREL="$(cat "$TREE/vendor/surfacelineage/kernel/kernel_release")"
# snd_hda_intel.position_fix=1: the Surface's Intel HDA controller misreports its DMA position
# ("IRQ timing workaround is activated"); recording stalled and playing and recording at the same
# time silenced the speaker. Read the position from the LPIB register instead. (libmodprobe passes
# module options from the kernel command line to the module when ueventd or the loader loads it.)
CMDLINE="firmware_class.path=/vendor/firmware log_buf_len=1M snd_hda_intel.position_fix=1"
# DEVELOPMENT DEFAULTS - KernelSU grants root to the shell (adb) user without asking. Set
# SURFACELINEAGE_DEV_DEFAULTS=false (and the same in surface_common.mk) before a release.
if [ "${SURFACELINEAGE_DEV_DEFAULTS:-true}" = true ]; then
  CMDLINE="$CMDLINE kernelsu.allow_shell=1"
fi

rm -rf "$WORK"; mkdir -p "$WORK" "$(dirname "$IMG")"

# Android bootconfig appended to the initrd (scripts/mkbootconfig.py)
BOOTCONFIG_COMMON=(androidboot.hardware=surface androidboot.selinux=permissive
  "androidboot.boot_part_uuid=$ESP_UUID" androidboot.force_normal_boot=1
  androidboot.verifiedbootstate=orange androidboot.veritymode=enforcing androidboot.serialno=SURFACELINEAGE
  # Running from the stick: user data in RAM (fstab.surface_live); the installer drops this line
  androidboot.fstab_suffix=surface_live)
# Boot logs saved to the stick (development only)
[ "${SURFACELINEAGE_DEV_DEFAULTS:-true}" = true ] && BOOTCONFIG_COMMON+=(androidboot.surfacelineage.bootlog=1)
bootconfig() { # <out> <gpu> [extra params...]
  local out="$1" gpu="$2"; shift 2
  local extra=(); [ "$gpu" = swiftshader ] && extra+=(androidboot.console=ttyS0)
  python3 -I "$REPO_ROOT/scripts/mkbootconfig.py" "$out" "${BOOTCONFIG_COMMON[@]}" \
    "androidboot.hardware.gpu=$gpu" "${extra[@]}" "$@"
}
bootconfig "$WORK/bootconfig-intel.img" intel
bootconfig "$WORK/bootconfig-safe.img" swiftshader
bootconfig "$WORK/bootconfig-debug.img" intel

# ESP
E="$WORK/esp.img"
mkfs.fat -F 32 -n SLBOOT -C "$E" $((ESP_MB * 1024)) >/dev/null
"$MT/mmd" -i "$E" ::/EFI ::/EFI/BOOT ::/surfacelineage
"$MT/mcopy" -i "$E" "$REFIND/refind_x64.efi" ::/EFI/BOOT/BOOTX64.EFI
"$MT/mcopy" -s -i "$E" "$REFIND/icons" ::/EFI/BOOT/
"$MT/mcopy" -i "$E" "$REPO_ROOT"/boot/refind-icons/*.png ::/EFI/BOOT/icons/
"$MT/mcopy" -i "$E" "$REPO_ROOT"/boot/refind-background.png ::/EFI/BOOT/background.png
"$MT/mcopy" -i "$E" "$P/kernel" ::/surfacelineage/kernel
# One initramfs: the vendor ramdisk (first stage, fstab, SATA modules) followed by the generic ramdisk,
# as one cpio in a single legacy-LZ4 stream. Two separately compressed ramdisks loaded back to back
# can fail to decode in the kernel ("rootfs image is not initramfs (Decoding failed)").
"$HOSTBIN/lz4" -dc "$P/vendor_ramdisk.img" > "$WORK/vendor_ramdisk.cpio"
"$HOSTBIN/lz4" -dc "$P/ramdisk.img" > "$WORK/ramdisk.cpio"
cat "$WORK/vendor_ramdisk.cpio" "$WORK/ramdisk.cpio" | "$HOSTBIN/lz4" -l -12 --favor-decSpeed -c > "$WORK/initramfs.img"
"$MT/mcopy" -i "$E" "$WORK/initramfs.img" ::/surfacelineage/initramfs.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-intel.img" ::/surfacelineage/bootconfig-intel.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-safe.img" ::/surfacelineage/bootconfig-safe.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-debug.img" ::/surfacelineage/bootconfig-debug.img
# rEFInd menu. Each entry passes both initrds in its options, the combined initramfs first and the
# entry's bootconfig last (the kernel's EFI stub loads every initrd= in order, and Android finds the
# bootconfig at the very end). Don't add an "initrd" line as well: rEFInd then loads that file in a
# way the kernel ignores, and the kernel panics with no initramfs.
# Touch mode: tap an entry. rEFInd shows no entry names in touch mode, so each entry has its own
# icon (boot/refind-icons). Background: boot/refind-background.png (made for this project),
# scaled to fill the screen; the keyboard hints are hidden. No showtools line: this rEFInd adds
# it to its built-in tools instead of replacing them, which shows every tool twice.
# default_selection 1 always picks the first entry.
cat > "$WORK/refind.conf" <<EOF
timeout 5
enable_touch
hideui badges,hints
banner background.png
banner_scale fillscreen
use_nvram false
scanfor manual
default_selection 1

menuentry "SurfaceLineage" {
    icon /EFI/BOOT/icons/os_surfacelineage.png
    loader /surfacelineage/kernel
    options "initrd=\\surfacelineage\\initramfs.img initrd=\\surfacelineage\\bootconfig-intel.img $CMDLINE"
}

menuentry "SurfaceLineage (safe graphics)" {
    icon /EFI/BOOT/icons/os_surfacelineage_safe.png
    loader /surfacelineage/kernel
    options "initrd=\\surfacelineage\\initramfs.img initrd=\\surfacelineage\\bootconfig-safe.img $CMDLINE 8250.nr_uarts=4 console=ttyS0,115200 earlycon"
}

menuentry "SurfaceLineage (debug)" {
    icon /EFI/BOOT/icons/os_surfacelineage_debug.png
    loader /surfacelineage/kernel
    options "initrd=\\surfacelineage\\initramfs.img initrd=\\surfacelineage\\bootconfig-debug.img $CMDLINE loglevel=7 ignore_loglevel"
}
EOF
"$MT/mcopy" -i "$E" "$WORK/refind.conf" ::/EFI/BOOT/refind.conf

# metadata (ext4) and super (unsparsed)
"$HOSTBIN/mke2fs" -q -t ext4 -b 4096 -L metadata "$WORK/metadata.img" "${META_MB}M"
"$HOSTBIN/simg2img" "$P/super.img" "$WORK/super.raw"

# GPT
rm -f "$IMG"; truncate -s "${TOTAL_MB}M" "$IMG"
LINUX=0FC63DAF-8483-4772-8E79-3D69D8477DE4
s=1
sfdisk -q "$IMG" <<EOF
label: gpt
start=${s}MiB,                              size=${ESP_MB}MiB,   type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, uuid=$ESP_UUID, name="EFI"
start=$((s + ESP_MB))MiB,                   size=${MISC_MB}MiB,  type=$LINUX, name="misc"
start=$((s + ESP_MB + MISC_MB))MiB,         size=${META_MB}MiB,  type=$LINUX, name="metadata"
start=$((s + ESP_MB + MISC_MB + META_MB))MiB, size=${SUPER_MB}MiB, type=$LINUX, name="super"
start=$((s + ESP_MB + MISC_MB + META_MB + SUPER_MB))MiB, size=${DATA_MB}MiB, type=$LINUX, name="userdata"
EOF
dd if="$E" of="$IMG" bs=1M seek=$s conv=notrunc status=none
dd if="$WORK/metadata.img" of="$IMG" bs=1M seek=$((s + ESP_MB + MISC_MB)) conv=notrunc status=none
dd if="$WORK/super.raw" of="$IMG" bs=1M seek=$((s + ESP_MB + MISC_MB + META_MB)) conv=notrunc,sparse status=none
rm -rf "$WORK"
echo "image: $IMG ($((TOTAL_MB / 1024)) GiB, ESP PARTUUID $ESP_UUID)"
