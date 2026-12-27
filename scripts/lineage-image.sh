#!/usr/bin/env bash
# Assemble a bootable SurfaceLineage disk image (raw GPT) from a LineageOS build:
#   1 EFI      FAT32: systemd-boot, its entries, and the boot files of system copy a
#              (surfacelineage/a: kernel, initramfs, bootconfig per entry; see scripts/lineage-bootfs.sh)
#   2 misc     which system copy to start (boot control service)
#   3 metadata ext4 (metadata encryption)
#   4 super    dynamic partitions (system, system_ext, product, vendor, vendor_dlkm, system_dlkm),
#              with room for two copies, _a and _b; the image fills only _a
#   5 userdata formatted by Android on first boot
# The installer adds bootfs_a and bootfs_b on an internal drive, where updates put new boot files.
# systemd-boot starts the default entry straight away, without a menu. Entries (loader/entries):
#   surfacelineage-a.conf        default: Intel graphics (Mesa)
#   surfacelineage-a-safe.conf   SwiftShader, serial console on ttyS0 (VMs, unsupported GPUs)
#   surfacelineage-a-debug.conf  Intel graphics, verbose kernel log
# scripts/usb-set-entry.sh changes the default on a stick.
# Every entry saves boot logs to the stick's metadata partition (userdebug).
# SELinux is enforcing in the default entry (SURFACELINEAGE_SELINUX=permissive changes that) and
# permissive in the others.
# The stick holds one copy of the system and no user data (that's in RAM), so its super partition ends
# where the system does. The installer makes the full one, with room for two copies, and userdata.
# Usage: scripts/lineage-image.sh [out-image]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${LINEAGE_DIR:-$TOP/lineage}"
P="${PRODUCT_OUT:-$TREE/out/target/product/surface}"
HOSTBIN="$TREE/out/host/linux-x86/bin"
IMG="${1:-$REPO_ROOT/out/android/surfacelineage.img}"
WORK="${WORK_DIR:-$TOP/work/lineage-image}"
MT="$TOP/work/test-usb/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
for f in kernel vendor_ramdisk.img ramdisk.img super.img; do [ -e "$P/$f" ] || { echo "missing $P/$f (build first)"; exit 1; }; done
[ -x "$MT/mcopy" ] || { echo "mtools not found: run scripts/kernel-test-usb.sh once"; exit 1; }
# systemd-boot from Debian's systemd-boot-efi package, downloaded by kernel-test-usb.sh
SDBOOT="$(find "$TOP/work/test-usb/sysroot" -name systemd-bootx64.efi | head -1)"
[ -n "$SDBOOT" ] || { echo "systemd-boot not found: run scripts/kernel-test-usb.sh once"; exit 1; }

ESP_MB=512; MISC_MB=4; META_MB=64
SUPER_BYTES=$(sed -n 's/^BOARD_SUPER_PARTITION_SIZE := //p' "$REPO_ROOT/device/microsoft/surface-common/BoardConfigCommon.mk")
grep -qx "SUPER_MB=$((SUPER_BYTES / 1048576)) .*" "$REPO_ROOT/device/microsoft/surface-common/installer/installer.sh" \
  || { echo "SUPER_MB in installer.sh doesn't match BOARD_SUPER_PARTITION_SIZE"; exit 1; }
ESP_UUID="$(python3 -c 'import uuid; print(uuid.uuid4())')"

rm -rf "$WORK"; mkdir -p "$WORK" "$(dirname "$IMG")"

"$REPO_ROOT/scripts/lineage-bootfs.sh" "$WORK/bootfs.img"
mkdir "$WORK/a"; "$MT/mcopy" -i "$WORK/bootfs.img" "::/*" "$WORK/a/"

# On the kernel command line: what depends on this disk (IDs, copy, running from the stick) and
# options the kernel reads very early. The rest is in the bootconfigs (scripts/lineage-bootfs.sh), so
# updates can change it. installer.sh sets the new disk's ID and drops fstab_suffix (user data in RAM,
# fstab.surface_live); the boot control service writes the entries for copy b.
ARGS="androidboot.slot_suffix=_a androidboot.boot_part_uuid=$ESP_UUID androidboot.fstab_suffix=surface_live log_buf_len=1M"
entry() { # <file> <title> <bootconfig> [extra options]
  # The bootconfig is the last initrd: Android finds it at the very end
  cat > "$WORK/$1.conf" <<EOF
title   $2
linux   /surfacelineage/a/kernel
initrd  /surfacelineage/a/initramfs.img
initrd  /surfacelineage/a/bootconfig-$3.img
options $ARGS${4:+ $4}
EOF
}
entry surfacelineage-a "SurfaceLineage" intel
entry surfacelineage-a-safe "SurfaceLineage (safe graphics)" safe "8250.nr_uarts=4 console=ttyS0,115200 earlycon"
entry surfacelineage-a-debug "SurfaceLineage (debug)" debug "loglevel=7 ignore_loglevel"
# No menu, not even with a key held: Volume Down is held to start from the stick
cat > "$WORK/loader.conf" <<EOF
default surfacelineage-a.conf
timeout menu-disabled
console-mode keep
editor no
auto-entries no
auto-firmware no
EOF

# ESP
E="$WORK/esp.img"
mkfs.fat -F 32 -n SLBOOT -C "$E" $((ESP_MB * 1024)) >/dev/null
"$MT/mmd" -i "$E" ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries ::/surfacelineage
"$MT/mcopy" -i "$E" "$SDBOOT" ::/EFI/BOOT/BOOTX64.EFI
"$MT/mcopy" -s -i "$E" "$WORK/a" ::/surfacelineage/
"$MT/mcopy" -i "$E" "$WORK/loader.conf" ::/loader/
"$MT/mcopy" -i "$E" "$WORK"/surfacelineage-a*.conf ::/loader/entries/

# metadata (ext4) and super (unsparsed)
"$HOSTBIN/mke2fs" -q -t ext4 -b 4096 -L metadata "$WORK/metadata.img" "${META_MB}M"
"$HOSTBIN/simg2img" "$P/super.img" "$WORK/super.raw"
# Cut super after the last block that belongs to a partition. Its own partition table (at the start)
# still gives the full size, which Android only looks at when it changes the table.
SUPER_MB="$(python3 -I "$REPO_ROOT/scripts/super-used.py" "$WORK/super.raw")"
truncate -s "${SUPER_MB}M" "$WORK/super.raw"
TOTAL_MB=$((1 + ESP_MB + MISC_MB + META_MB + SUPER_MB + 1))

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
EOF
dd if="$E" of="$IMG" bs=1M seek=$s conv=notrunc status=none
dd if="$WORK/metadata.img" of="$IMG" bs=1M seek=$((s + ESP_MB + MISC_MB)) conv=notrunc status=none
dd if="$WORK/super.raw" of="$IMG" bs=1M seek=$((s + ESP_MB + MISC_MB + META_MB)) conv=notrunc,sparse status=none
rm -rf "$WORK"
echo "image: $IMG ($TOTAL_MB MiB, system $SUPER_MB MiB, ESP PARTUUID $ESP_UUID)"
