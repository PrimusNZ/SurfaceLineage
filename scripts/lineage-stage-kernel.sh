#!/usr/bin/env bash
# Stage the SurfaceLineage kernel dist and firmware into the LineageOS tree, and copy the device tree in.
#   <tree>/vendor/surfacelineage/kernel/{kernel,kernel_release,system_dlkm/*.ko,vendor_dlkm/*.ko,firmware/}
#   <tree>/device/microsoft (copy of <repo>/device/microsoft, scripts/lineage-sync-device.sh)
# Usage: scripts/lineage-stage-kernel.sh [dist-dir] [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
DIST="${1:-$(ls -d "$REPO_ROOT"/out/kernel-* | sort | tail -1)}"
TREE="${2:-${LINEAGE_DIR:-$TOP/lineage}}"
K="$TREE/vendor/surfacelineage/kernel"
# Skylake display power-saving (DMC) firmware, from the linux-firmware release pinned here. The file
# name is the one i915 asks for (drivers/gpu/drm/i915/display/intel_dmc.c).
LINUX_FIRMWARE_TAG=20261124
SKL_DMC=i915/skl_dmc_ver1_27.bin
SKL_DMC_SHA256=d3b6dc1a39bb2aeb37a1179f2b4e8145c24986da78c533571a5712dc91ec3f61
# Intel IPU3 image processor (cameras of the Surface Pro 4 and similar), from the same release. The driver
# (ipu3-imgu) looks for it under this name first.
IPU3_FW=intel/ipu/irci_irci_ecr-master_20161208_0213_20170112_1500.bin
IPU3_FW_SHA256=f538714042e694b0e13eedea6a84bfe9b2c94416c0031f6a1a3e8a7cedb29b7c
FW_CACHE="$TOP/work/firmware"
fetch_fw() { # <path in linux-firmware> <sha256>
  if ! echo "$2  $FW_CACHE/$1" | sha256sum -c --status 2>/dev/null; then
    mkdir -p "$(dirname "$FW_CACHE/$1")"
    curl -fsSL --retry 5 --retry-delay 10 -o "$FW_CACHE/$1" \
      "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/$LINUX_FIRMWARE_TAG/$1"
    echo "$2  $FW_CACHE/$1" | sha256sum -c --status || { echo "$1 checksum mismatch"; exit 1; }
  fi
}
fetch_fw "$SKL_DMC" "$SKL_DMC_SHA256"
fetch_fw "$IPU3_FW" "$IPU3_FW_SHA256"
KREL="$(sed -n 's/^kernel_release=//p' "$DIST/gki-info.txt")"

rm -rf "$K"; mkdir -p "$K/system_dlkm" "$K/vendor_dlkm" "$K/firmware/mrvl" "$K/firmware/i915" "$K/firmware/intel/ipu"
cp "$DIST/bzImage" "$K/kernel"
echo "$KREL" > "$K/kernel_release"
# GKI modules: signed by the same build as the kernel (MODULE_SIG_PROTECT)
# -m: the archive stores 1970 mtimes; without fresh ones the build keeps the previous kernel's
# (differently signed) GKI modules in system_dlkm.img
tar xzmf "$DIST/system_dlkm_staging_archive.tar.gz" -C "$K/system_dlkm" --strip-components=4 --wildcards './flatten/lib/modules/*.ko'
# Vendor modules
while read -r ko; do cp "$DIST/$ko" "$K/vendor_dlkm/"; done < "$DIST/vendor_modules.load"
# Firmware: Marvell 88W8897 from Debian's firmware-libertas (downloaded by kernel-test-usb.sh) and
# the upstream-signed wireless regulatory database
FW_SYSROOT="$TOP/work/test-usb/sysroot"
for d in "$FW_SYSROOT/lib/firmware" "$FW_SYSROOT/usr/lib/firmware"; do
  cp -nL "$d"/mrvl/pcie8897_uapsta.bin "$K/firmware/mrvl/" 2>/dev/null || true
done
for d in /lib/firmware /usr/lib/firmware; do
  [ -e "$d/regulatory.db-upstream" ] && { cp -L "$d/regulatory.db-upstream" "$K/firmware/regulatory.db"; cp -L "$d/regulatory.db.p7s-upstream" "$K/firmware/regulatory.db.p7s"; break; }
done
cp "$FW_CACHE/$SKL_DMC" "$K/firmware/i915/"
cp "$FW_CACHE/$IPU3_FW" "$K/firmware/intel/ipu/"
[ -s "$K/firmware/mrvl/pcie8897_uapsta.bin" ] || { echo "missing mrvl/pcie8897_uapsta.bin (run scripts/kernel-test-usb.sh once to download it)"; exit 1; }
[ -s "$K/firmware/regulatory.db" ] || { echo "missing regulatory.db"; exit 1; }
cat > "$K/Android.bp" <<'BP'
// Staged by scripts/lineage-stage-kernel.sh
soong_namespace {}
BP
# AOSP's product discovery does not follow symlinked directories: keep a real copy in the tree
"$REPO_ROOT/scripts/lineage-sync-device.sh" "$TREE"
echo "staged $KREL: $(ls "$K/system_dlkm" | wc -l) GKI modules, $(ls "$K/vendor_dlkm" | wc -l) vendor modules"
