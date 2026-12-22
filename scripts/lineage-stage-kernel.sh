#!/usr/bin/env bash
# Stage the SurfaceLineage kernel dist and firmware into the LineageOS tree, and copy the device tree in.
#   <tree>/vendor/surfacelineage/kernel/{kernel,kernel_release,system_dlkm/*.ko,vendor_dlkm/*.ko,firmware/}
#   <tree>/device/microsoft (copy of <repo>/device/microsoft, scripts/lineage-sync-device.sh)
# Usage: scripts/lineage-stage-kernel.sh [dist-dir] [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
DIST="${1:-$(ls -d "$TOP"/out/kernel-* | sort | tail -1)}"
TREE="${2:-${LINEAGE_DIR:-$TOP/lineage}}"
K="$TREE/vendor/surfacelineage/kernel"
KREL="$(sed -n 's/^kernel_release=//p' "$DIST/gki-info.txt")"

rm -rf "$K"; mkdir -p "$K/system_dlkm" "$K/vendor_dlkm" "$K/firmware/mrvl"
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
[ -s "$K/firmware/mrvl/pcie8897_uapsta.bin" ] || { echo "missing mrvl/pcie8897_uapsta.bin (run scripts/kernel-test-usb.sh once to download it)"; exit 1; }
[ -s "$K/firmware/regulatory.db" ] || { echo "missing regulatory.db"; exit 1; }
cat > "$K/Android.bp" <<'BP'
// Staged by scripts/lineage-stage-kernel.sh
soong_namespace {}
BP
# AOSP's product discovery does not follow symlinked directories: keep a real copy in the tree
"$REPO_ROOT/scripts/lineage-sync-device.sh" "$TREE"
echo "staged $KREL: $(ls "$K/system_dlkm" | wc -l) GKI modules, $(ls "$K/vendor_dlkm" | wc -l) vendor modules"
