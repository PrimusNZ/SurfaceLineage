#!/usr/bin/env bash
# Assemble a bootable SurfaceDroid disk image (raw GPT) from an AOSP build:
#   1 EFI      FAT32: systemd-boot, kernel, vendor ramdisk + generic ramdisk, bootconfig per entry
#   2 misc     boot control / bootloader messages
#   3 metadata ext4 (metadata encryption, Virtual A/B state)
#   4 super    dynamic partitions (system, system_ext, product, vendor, vendor_dlkm, system_dlkm; single slot)
#   5 userdata formatted by Android on first boot
# systemd-boot entries:
#   SurfaceDroid                  Intel graphics (Mesa)
#   SurfaceDroid (safe graphics)  SwiftShader, serial console on ttyS0 (VMs, unsupported GPUs)
#   SurfaceDroid (debug)          Intel graphics, verbose kernel log
# Every entry saves boot logs to /metadata/bootlog (userdebug). The Intel entry falls back to safe
# graphics after 3 boots that never complete (systemd-boot boot counting).
# SELinux is permissive on every entry; single slot, no A/B.
# Usage: scripts/aosp-image.sh [out-image] [userdata-GiB]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
AOSP="${AOSP_DIR:-$TOP/aosp}"
P="${PRODUCT_OUT:-$AOSP/out/target/product/sp3}"
HOSTBIN="$AOSP/out/host/linux-x86/bin"
IMG="${1:-$TOP/out/android/surfacedroid-sp3.img}"
USERDATA_GB="${2:-4}"
WORK="${WORK_DIR:-$TOP/work/aosp-image}"
SDBOOT="$(find "$TOP/work/test-usb/sysroot" -name systemd-bootx64.efi | head -1)"
MT="$TOP/work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
for f in kernel vendor_ramdisk.img ramdisk.img super.img; do [ -e "$P/$f" ] || { echo "missing $P/$f (build first)"; exit 1; }; done
[ -n "$SDBOOT" ] && [ -x "$MT/mcopy" ] || { echo "systemd-boot/mtools not found: run scripts/kernel-test-usb.sh once"; exit 1; }

ESP_MB=512; MISC_MB=4; META_MB=64
SUPER_BYTES=$(sed -n 's/^BOARD_SUPER_PARTITION_SIZE := //p' "$REPO_ROOT/device/surfacedroid/common/BoardConfigCommon.mk")
SUPER_MB=$((SUPER_BYTES / 1048576)); DATA_MB=$((USERDATA_GB * 1024))
TOTAL_MB=$((1 + ESP_MB + MISC_MB + META_MB + SUPER_MB + DATA_MB + 1))
ESP_UUID="$(python3 -c 'import uuid; print(uuid.uuid4())')"
KREL="$(cat "$AOSP/vendor/surfacedroid/kernel/kernel_release")"
CMDLINE="firmware_class.path=/vendor/firmware log_buf_len=1M"

rm -rf "$WORK"; mkdir -p "$WORK" "$(dirname "$IMG")"

# Android bootconfig appended to the initrd (scripts/mkbootconfig.py)
BOOTCONFIG_COMMON=(androidboot.hardware=surfacedroid androidboot.selinux=permissive
  "androidboot.boot_part_uuid=$ESP_UUID" androidboot.force_normal_boot=1
  androidboot.verifiedbootstate=orange androidboot.veritymode=enforcing androidboot.serialno=SURFACEDROID
  androidboot.surfacedroid.bootlog=1)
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
mkfs.fat -F 32 -n SDBOOT -C "$E" $((ESP_MB * 1024)) >/dev/null
"$MT/mmd" -i "$E" ::/EFI ::/EFI/BOOT ::/EFI/systemd ::/loader ::/loader/entries ::/surfacedroid
"$MT/mcopy" -i "$E" "$SDBOOT" ::/EFI/BOOT/BOOTX64.EFI
"$MT/mcopy" -i "$E" "$SDBOOT" ::/EFI/systemd/systemd-bootx64.efi
"$MT/mcopy" -i "$E" "$P/kernel" ::/surfacedroid/kernel
"$MT/mcopy" -i "$E" "$P/vendor_ramdisk.img" ::/surfacedroid/vendor_ramdisk.img
"$MT/mcopy" -i "$E" "$P/ramdisk.img" ::/surfacedroid/ramdisk.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-intel.img" ::/surfacedroid/bootconfig-intel.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-safe.img" ::/surfacedroid/bootconfig-safe.img
"$MT/mcopy" -i "$E" "$WORK/bootconfig-debug.img" ::/surfacedroid/bootconfig-debug.img
# Entries sort by sort-key: Intel (10), safe graphics (20), debug (30). The Intel entry has a boot
# counter (+3): after 3 boots that never reach sys.boot_completed it is marked bad, sorts last, and
# "safe graphics" becomes the default without a keyboard. Android resets the counter after a
# completed boot (product/etc/surfacedroid/bootbless.sh).
printf 'default surfacedroid*\ntimeout 5\nconsole-mode keep\n' > "$WORK/loader.conf"
cat > "$WORK/surfacedroid.conf" <<EOF
title   SurfaceDroid
sort-key 10
version $KREL
linux   /surfacedroid/kernel
initrd  /surfacedroid/vendor_ramdisk.img
initrd  /surfacedroid/ramdisk.img
initrd  /surfacedroid/bootconfig-intel.img
options $CMDLINE
EOF
cat > "$WORK/surfacedroid-safe.conf" <<EOF
title   SurfaceDroid (safe graphics)
sort-key 20
version $KREL
linux   /surfacedroid/kernel
initrd  /surfacedroid/vendor_ramdisk.img
initrd  /surfacedroid/ramdisk.img
initrd  /surfacedroid/bootconfig-safe.img
options $CMDLINE 8250.nr_uarts=4 console=ttyS0,115200 earlycon
EOF
cat > "$WORK/surfacedroid-debug.conf" <<EOF
title   SurfaceDroid (debug: verbose kernel log)
sort-key 30
version $KREL
linux   /surfacedroid/kernel
initrd  /surfacedroid/vendor_ramdisk.img
initrd  /surfacedroid/ramdisk.img
initrd  /surfacedroid/bootconfig-debug.img
options $CMDLINE loglevel=7 ignore_loglevel
EOF
"$MT/mcopy" -i "$E" "$WORK/surfacedroid-debug.conf" ::/loader/entries/surfacedroid-debug.conf
"$MT/mcopy" -i "$E" "$WORK/loader.conf" ::/loader/loader.conf
"$MT/mcopy" -i "$E" "$WORK/surfacedroid.conf" "::/loader/entries/surfacedroid+3.conf"
"$MT/mcopy" -i "$E" "$WORK/surfacedroid-safe.conf" ::/loader/entries/surfacedroid-safe.conf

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
