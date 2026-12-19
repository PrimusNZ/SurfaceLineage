#!/usr/bin/env bash
# Stage the SurfaceDroid kernel dist and firmware into the AOSP tree, and copy the device tree in.
#   <aosp>/vendor/surfacedroid/kernel/{kernel,kernel_release,system_dlkm/*.ko,vendor_dlkm/*.ko,firmware/}
#   <aosp>/device/surfacedroid (copy of <repo>/device/surfacedroid, scripts/aosp-sync-device.sh)
# Usage: scripts/aosp-stage-kernel.sh [dist-dir] [aosp-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
DIST="${1:-$(ls -d "$TOP"/out/kernel-* | sort | tail -1)}"
AOSP="${2:-${AOSP_DIR:-$TOP/aosp}}"
K="$AOSP/vendor/surfacedroid/kernel"
KREL="$(sed -n 's/^kernel_release=//p' "$DIST/gki-info.txt")"

rm -rf "$K"; mkdir -p "$K/system_dlkm" "$K/vendor_dlkm" "$K/firmware/mrvl"
cp "$DIST/bzImage" "$K/kernel"
echo "$KREL" > "$K/kernel_release"
# GKI modules: signed by the same build as the kernel (MODULE_SIG_PROTECT)
tar xzf "$DIST/system_dlkm_staging_archive.tar.gz" -C "$K/system_dlkm" --strip-components=4 --wildcards './flatten/lib/modules/*.ko'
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
[ -s "$K/firmware/mrvl/pcie8897_uapsta.bin" ] || { echo "missing mrvl/pcie8897_uapsta.bin (run scripts/kernel-test-usb.sh once to download it)"; exit 1; }
[ -s "$K/firmware/regulatory.db" ] || { echo "missing regulatory.db"; exit 1; }
cat > "$K/Android.bp" <<'BP'
// Staged by scripts/aosp-stage-kernel.sh
soong_namespace {}
BP
# AOSP's product discovery does not follow symlinked directories: keep a real copy in the tree
"$REPO_ROOT/scripts/aosp-sync-device.sh" "$AOSP"
echo "staged $KREL: $(ls "$K/system_dlkm" | wc -l) GKI modules, $(ls "$K/vendor_dlkm" | wc -l) vendor modules"
