#!/usr/bin/env bash
# Make the boot files of a system copy from a LineageOS build, in a FAT32 image. It is the bootfs
# partition of an over-the-air update; the boot control service copies the files from there to the EFI
# partition, where systemd-boot can load them. scripts/lineage-image.sh puts them on the stick's EFI
# partition.
#   system.efi       the signed boot file: the kernel, the initramfs and the boot options as one program
#                    (a unified kernel image), so Secure Boot checks all of them
#   shimx64.efi, mmx64.efi, grubx64.efi, secureboot.cer
#                    the boot loader for Secure Boot: shim and its key manager, systemd-boot under the
#                    name shim looks for, and the certificate that a tablet has to accept
#   kernel, initramfs.img, bootconfig-*.img
#                    the same system as separate files. A tablet whose version doesn't know system.efi
#                    installs an update with these: the running version writes the boot entries.
# Files made here are signed with your key (scripts/make-secure-boot-key.sh).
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
KEYS="${KEYS_DIR:-$REPO_ROOT/keys}"
[ -e "$KEYS/secureboot.key" ] && [ -e "$KEYS/secureboot.crt" ] \
  || { echo "no Secure Boot key in $KEYS: make your own with scripts/make-secure-boot-key.sh"; exit 1; }
TOOLS="${SECURE_BOOT_TOOLS:-$TOP/work/secure-boot}"
SECURE_BOOT_TOOLS="$TOOLS" "$REPO_ROOT/scripts/secure-boot-tools.sh"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT

# One initramfs: the vendor ramdisk (first stage, fstab, SATA modules) followed by the generic ramdisk,
# as one cpio in a single legacy-LZ4 stream. Two separately compressed ramdisks loaded back to back
# can fail to decode in the kernel ("rootfs image is not initramfs (Decoding failed)").
"$LZ4" -dc "$P/vendor_ramdisk.img" > "$W/initramfs.cpio"
"$LZ4" -dc "$P/ramdisk.img" >> "$W/initramfs.cpio"
"$LZ4" -l -12 --favor-decSpeed -c < "$W/initramfs.cpio" > "$W/initramfs.img"

# Boot options that belong to the build. In the bootconfigs, "kernel." keys are added to the kernel
# command line, except options the kernel reads very early.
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
INTEL=(androidboot.hardware.gpu=intel)
SAFE=(androidboot.hardware.gpu=swiftshader androidboot.console=ttyS0 androidboot.selinux=permissive)
PERMISSIVE=(androidboot.selinux=permissive)

# The signed boot file. With Secure Boot on, only the boot options inside it count, so it has a profile
# for each way to start, and a boot entry chooses one by its number ("options @4"). What differs between
# disks can't be in there: init asks the boot loader which disk it started from
# (android/patches/system/core/0004). The numbers are also in lineage-image.sh, installer.sh and
# BootControl.cpp. Installed tablets use them for later updates: never change what a number means, only
# add new ones at the end.
ukify() { # <systemd stub> <option>...
  PYTHONPATH="$TOOLS/python" python3 -sB "$TOOLS/root/usr/bin/ukify" build --stub="$TOOLS/$1" "${@:2}" >"$W/ukify.log" 2>&1 \
    || { cat "$W/ukify.log"; echo "ukify failed"; exit 1; }
}
sign() { # <in> <out>
  "$TOOLS/root/usr/bin/sbsign" --key "$KEYS/secureboot.key" --cert "$KEYS/secureboot.crt" --output "$2" "$1" >"$W/sign.log" 2>&1 \
    && "$TOOLS/root/usr/bin/sbverify" --cert "$KEYS/secureboot.crt" "$2" >>"$W/sign.log" 2>&1 \
    || { cat "$W/sign.log"; echo "signing ${2##*/} failed"; exit 1; }
}
# systemd's stub adds small files of its own after the initramfs. The kernel only finds the end of a
# compressed initramfs with formats such as gzip, not with legacy LZ4.
gzip -6 -n < "$W/initramfs.cpio" > "$W/initramfs-uki.img"
N=0; FIRST=(); PROFILES=()
profile() { # <id> <boot options>...
  local id="$1"; shift
  local options="${COMMON[*]#kernel.} $* log_buf_len=1M"
  [ ${#options} -lt 1800 ] || { echo "the boot options of $id are too long for the kernel"; exit 1; }
  if [ $N = 0 ]; then
    FIRST=("--profile=ID=$id" "--cmdline=$options")
  else
    ukify addonx64.efi.stub "--profile=ID=$id" "--cmdline=$options" --output="$W/profile-$N.efi"
    PROFILES+=("--join-profile=$W/profile-$N.efi")
  fi
  N=$((N + 1))
}
SAFE_KERNEL=(8250.nr_uarts=4 console=ttyS0,115200 earlycon)
DEBUG_KERNEL=(loglevel=7 ignore_loglevel)
for slot in a b; do   # 0-2: system copy a, 3-5: copy b
  S=(androidboot.slot_suffix=_$slot)
  profile $slot       "${S[@]}" "${INTEL[@]}" "${NORMAL[@]}"
  profile $slot-safe  "${S[@]}" "${SAFE[@]}" "${SAFE_KERNEL[@]}"
  profile $slot-debug "${S[@]}" "${INTEL[@]}" "${PERMISSIVE[@]}" "${DEBUG_KERNEL[@]}"
done
# 6-9: running from the USB stick, with user data in RAM (fstab.surface_live)
S=(androidboot.slot_suffix=_a androidboot.fstab_suffix=surface_live)
profile live            "${S[@]}" "${INTEL[@]}" "${NORMAL[@]}"
profile live-safe       "${S[@]}" "${SAFE[@]}" "${SAFE_KERNEL[@]}"
profile live-debug      "${S[@]}" "${INTEL[@]}" "${PERMISSIVE[@]}" "${DEBUG_KERNEL[@]}"
profile live-permissive "${S[@]}" "${INTEL[@]}" "${PERMISSIVE[@]}"
printf 'ID=surfacelineage\nNAME=SurfaceLineage\nPRETTY_NAME=SurfaceLineage\n' > "$W/os-release"
ukify linuxx64.efi.stub --linux="$P/kernel" --initrd="$W/initramfs-uki.img" --os-release="@$W/os-release" \
  "${FIRST[@]}" "${PROFILES[@]}" --output="$W/system-unsigned.efi"
sign "$W/system-unsigned.efi" "$W/system.efi"
# A signature contains the time, and tablets replace their boot loader when the file differs. So sign
# systemd-boot once, and use that file until systemd-boot or the key changes.
BOOT="$TOOLS/signed-systemd-boot-$(cat "$TOOLS/systemd-bootx64.efi" "$KEYS/secureboot.crt" | sha256sum | cut -c1-16).efi"
if ! "$TOOLS/root/usr/bin/sbverify" --cert "$KEYS/secureboot.crt" "$BOOT" >/dev/null 2>&1; then
  sign "$TOOLS/systemd-bootx64.efi" "$W/grubx64.efi"
  cp "$W/grubx64.efi" "$BOOT.new"
  mv "$BOOT.new" "$BOOT"
fi
cp "$BOOT" "$W/grubx64.efi"
openssl x509 -in "$KEYS/secureboot.crt" -outform DER -out "$W/secureboot.cer"

# The same as separate files
bootconfig() { python3 -I "$REPO_ROOT/scripts/mkbootconfig.py" "$W/bootconfig-$1.img" "${COMMON[@]}" "${@:2}"; }
bootconfig intel "${INTEL[@]}" "${NORMAL[@]}"
bootconfig safe  "${SAFE[@]}"
bootconfig debug "${INTEL[@]}" "${PERMISSIVE[@]}"

rm -f "$OUT"
mkfs.fat -F 32 -n SLSYSTEM -C "$OUT" $((BOOTFS_MB * 1024)) >/dev/null
"$MT/mcopy" -i "$OUT" "$W/system.efi" "$TOOLS/shimx64.efi" "$TOOLS/mmx64.efi" "$W/grubx64.efi" "$W/secureboot.cer" \
  "$P/kernel" "$W/initramfs.img" "$W"/bootconfig-*.img ::/ \
  || { echo "the boot files don't fit in $BOOTFS_MB MB"; exit 1; }
echo "bootfs: $OUT (SELinux $SELINUX, system.efi $(stat -c %s "$W/system.efi"), kernel $(stat -Lc %s "$P/kernel"), initramfs $(stat -c %s "$W/initramfs.img") bytes)"
