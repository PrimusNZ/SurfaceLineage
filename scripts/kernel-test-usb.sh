#!/usr/bin/env bash
# Stage 2 kernel test: build a raw GPT USB image that boots the SurfaceLineage kernel on a
# Surface (UEFI, Secure Boot off) into a busybox initramfs. The image loads every vendor
# module, exercises the hardware, writes a report to the stick, then powers off.
#
# The test only mounts the stick's own partition (label SDTEST). It never touches internal disks.
#
# Usage: scripts/kernel-test-usb.sh [dist-dir]   (default: newest ../out/kernel-*)
# Output: ../out/test-usb/surfacelineage-kernel-test.img
#
# Host tools: apt-get (downloads only, nothing is installed), dpkg-deb, python3, readelf,
# cpio, zstd, depmod, sfdisk, mkfs.fat.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DIST="${1:-$(ls -d "$REPO_ROOT"/../out/kernel-* | sort | tail -1)}"
DIST="$(cd "$DIST" && pwd)"
OUTDIR="${TEST_USB_OUT:-$REPO_ROOT/../out/test-usb}"
WORK="${WORK_DIR:-$REPO_ROOT/../work/test-usb}"
IMG="$OUTDIR/surfacelineage-kernel-test.img"
IMG_MB=1024
KREL="$(sed -n 's/^kernel_release=//p' "$DIST/gki-info.txt")"
[ -n "$KREL" ] || { echo "no kernel_release in $DIST/gki-info.txt"; exit 1; }

# shellcheck source=scripts/lib-test-rootfs.sh
source "$REPO_ROOT/scripts/lib-test-rootfs.sh"

PKGS=(iw wpasupplicant evtest alsa-utils rfkill bluez usbutils pciutils libdrm-tests dmidecode
      iproute2 wireless-regdb firmware-libertas systemd-boot-efi mtools pci.ids usb.ids)
# Binaries copied into the initramfs (with their shared libraries)
BINS=(iw wpa_supplicant wpa_cli evtest aplay speaker-test amixer rfkill btmgmt lsusb lspci
      modetest dmidecode ip)

rm -rf "$WORK/root" "$WORK/esp.img"
mkdir -p "$WORK/debs" "$WORK/sysroot" "$OUTDIR"

echo "== downloading packages (not installed on the host)"
fetch_busybox_static "$WORK/debs"
deps="$(apt-cache depends --recurse --no-recommends --no-suggests --no-conflicts --no-breaks \
        --no-replaces --no-enhances --no-pre-depends "${PKGS[@]}" 2>/dev/null \
        | grep -E '^[a-z0-9]' | grep -v -E '^(debconf|perl|dpkg|init-system-helpers|systemd|libsystemd-shared|udev)$' | sort -u)"
(cd "$WORK/debs" && for p in $deps; do ls "${p}"_*.deb >/dev/null 2>&1 || apt-get download "$p" >/dev/null 2>&1 || echo "  skip $p"; done)
for d in "$WORK"/debs/*.deb; do dpkg-deb -x "$d" "$WORK/sysroot"; done

echo "== initramfs root"
ROOT="$WORK/root"
make_busybox_root "$ROOT" "$WORK/debs"
install_modules "$DIST" "$ROOT" "$KREL"

# Binaries + shared libraries resolved from the extracted sysroot
python3 -I - "$WORK/sysroot" "$ROOT" "${BINS[@]}" <<'PY'
import os, shutil, subprocess, sys
sysroot, root, bins = sys.argv[1], sys.argv[2], sys.argv[3:]
libdirs = ["lib/x86_64-linux-gnu", "usr/lib/x86_64-linux-gnu", "lib64", "lib", "usr/lib"]
# Packages that could not be downloaded (e.g. libc6, zlib) fall back to the host (same Debian release)
roots = [sysroot, "/"]
def find_bin(name):
    for d in ("usr/sbin", "usr/bin", "sbin", "bin"):
        p = os.path.join(sysroot, d, name)
        if os.path.isfile(p) or os.path.islink(p):
            return os.path.join(d, name)
    sys.exit(f"binary {name} not found in sysroot")
def needed(path):
    out = subprocess.run(["readelf", "-d", path], capture_output=True, text=True).stdout
    return [l.split("[")[1].split("]")[0] for l in out.splitlines() if "(NEEDED)" in l]
def interp(path):
    out = subprocess.run(["readelf", "-l", path], capture_output=True, text=True).stdout
    for l in out.splitlines():
        if "Requesting program interpreter" in l:
            return l.split(":", 1)[1].strip(" ]")
def locate(rel):
    for r in roots:
        if os.path.exists(os.path.join(r, rel)):
            return os.path.join(r, rel)
def copy(rel):
    src, dst = locate(rel), os.path.join(root, rel)
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    real = os.path.realpath(src)
    if not os.path.exists(dst):
        shutil.copy2(real, dst)
seen = set()
todo = [find_bin(b) for b in bins]
for b in list(todo):
    copy(b)
while todo:
    rel = todo.pop()
    path = os.path.realpath(locate(rel))
    ip = interp(path)
    if ip and ip.lstrip("/") not in seen:
        seen.add(ip.lstrip("/")); copy(ip.lstrip("/"))
    for lib in needed(path):
        if lib in seen:
            continue
        seen.add(lib)
        for d in libdirs:
            if locate(os.path.join(d, lib)):
                copy(os.path.join(d, lib)); todo.append(os.path.join(d, lib)); break
        else:
            sys.exit(f"library {lib} (for {rel}) not found in sysroot")
print(f"  {len(bins)} binaries, {len(seen)} libraries")
PY
# /lib64/ld-linux-x86-64.so.2 must exist at its absolute path
if [ ! -e "$ROOT/lib64/ld-linux-x86-64.so.2" ]; then
  mkdir -p "$ROOT/lib64"
  cp -L /lib64/ld-linux-x86-64.so.2 "$ROOT/lib64/"
fi
# Make the busybox applets lose to the real tools where both exist
for b in "${BINS[@]}"; do
  for d in usr/sbin usr/bin sbin; do [ -e "$ROOT/$d/$b" ] && rm -f "$ROOT/bin/$b"; done
done
# Data files: ALSA config, PCI/USB id databases
mkdir -p "$ROOT/usr/share"
cp -a "$WORK/sysroot/usr/share/alsa" "$ROOT/usr/share/"
for f in usr/share/misc/pci.ids usr/share/misc/usb.ids usr/share/hwdata/pci.ids usr/share/hwdata/usb.ids; do
  [ -e "$WORK/sysroot/$f" ] && { mkdir -p "$ROOT/$(dirname "$f")"; cp -L "$WORK/sysroot/$f" "$ROOT/$f"; }
done
# Firmware: Marvell 88W8897 (Wi-Fi + Bluetooth) and the wireless regulatory database
mkdir -p "$ROOT/lib/firmware/mrvl"
for fwdir in "$WORK/sysroot/lib/firmware" "$WORK/sysroot/usr/lib/firmware" /lib/firmware /usr/lib/firmware; do
  cp -nL "$fwdir"/mrvl/*8897* "$ROOT/lib/firmware/mrvl/" 2>/dev/null || true
  # Debian's default regulatory.db is signed with Debian's key; the kernel trusts the upstream one
  [ -e "$fwdir/regulatory.db-upstream" ] && [ ! -e "$ROOT/lib/firmware/regulatory.db" ] && {
    cp -L "$fwdir/regulatory.db-upstream" "$ROOT/lib/firmware/regulatory.db"
    cp -L "$fwdir/regulatory.db.p7s-upstream" "$ROOT/lib/firmware/regulatory.db.p7s"
  }
done
ls "$ROOT"/lib/firmware/mrvl/pcie8897_uapsta.bin >/dev/null || { echo "missing mrvl/pcie8897_uapsta.bin"; exit 1; }
ls "$ROOT"/lib/firmware/regulatory.db >/dev/null || { echo "missing regulatory.db"; exit 1; }
mkdir -p "$ROOT/etc"
echo "root:x:0:0:root:/root:/bin/sh" > "$ROOT/etc/passwd"
echo "root:x:0:" > "$ROOT/etc/group"

install -m755 "$REPO_ROOT/scripts/test-usb-init.sh" "$ROOT/init"
(cd "$ROOT" && find . -print0 | cpio --null -o -H newc --quiet) | zstd -q -19 -T0 > "$WORK/initramfs.img"
echo "  initramfs $(du -h "$WORK/initramfs.img" | cut -f1)"

echo "== EFI system partition"
SDBOOT="$(find "$WORK/sysroot" -name systemd-bootx64.efi | head -1)"
MT="$WORK/sysroot/usr/bin"
export MTOOLS_SKIP_CHECK=1
ESP_MB=$((IMG_MB - 2))
mkfs.fat -F 32 -n SDTEST -C "$WORK/esp.img" $((ESP_MB * 1024)) >/dev/null
E="$WORK/esp.img"
"$MT/mmd" -i "$E" ::/EFI ::/EFI/BOOT ::/EFI/systemd ::/loader ::/loader/entries ::/surfacelineage ::/reports
"$MT/mcopy" -i "$E" "$SDBOOT" ::/EFI/BOOT/BOOTX64.EFI
"$MT/mcopy" -i "$E" "$SDBOOT" ::/EFI/systemd/systemd-bootx64.efi
"$MT/mcopy" -i "$E" "$DIST/bzImage" ::/surfacelineage/bzImage
"$MT/mcopy" -i "$E" "$WORK/initramfs.img" ::/surfacelineage/initramfs.img
printf 'default surfacelineage-test.conf\ntimeout 3\nconsole-mode keep\n' > "$WORK/loader.conf"
cat > "$WORK/entry.conf" <<EOF
title   SurfaceLineage kernel test ($KREL)
linux   /surfacelineage/bzImage
initrd  /surfacelineage/initramfs.img
options 8250.nr_uarts=4 console=ttyS0,115200 loglevel=4 rdinit=/init
EOF
cat > "$WORK/README.txt" <<EOF
SurfaceLineage kernel test stick
Kernel: $KREL

Boot the Surface from this stick (Secure Boot off; hold Volume Down while pressing Power).
The test runs by itself, takes about 3 minutes, and powers the tablet off when done.
When a colour test pattern appears, touch and drag on the screen with your finger(s) (and the pen if you have one)
for about 20 seconds; you will also hear a short test tone.

Reports are written to reports/<n>/ on this stick. It never writes to the internal SSD.
EOF
"$MT/mcopy" -i "$E" "$WORK/loader.conf" ::/loader/loader.conf
"$MT/mcopy" -i "$E" "$WORK/entry.conf" ::/loader/entries/surfacelineage-test.conf
"$MT/mcopy" -i "$E" "$WORK/README.txt" ::/README.txt

echo "== GPT image"
rm -f "$IMG"
truncate -s "${IMG_MB}M" "$IMG"
printf 'label: gpt\nstart=2048, size=%d, type=C12A7328-F81F-11D2-BA4B-00A0C93EC93B, name="SDTEST"\n' $((ESP_MB * 2048)) \
  | sfdisk -q "$IMG"
dd if="$E" of="$IMG" bs=1M seek=1 conv=notrunc status=none
rm -f "$E"
sha256sum "$IMG" | sed 's|  .*/|  |' > "$IMG.sha256"
echo "image: $IMG ($(du -h --apparent-size "$IMG" | cut -f1))"
