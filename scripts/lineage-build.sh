#!/usr/bin/env bash
# Build SurfaceLineage in the LineageOS tree: the images for scripts/lineage-image.sh, and the target
# files and tools for scripts/lineage-ota.sh.
# Usage: scripts/lineage-build.sh [product] [variant] [-- extra m arguments]
#   default: lineage_surface userdebug, release config cp2a (LineageOS 24.0, vendor/lineage/vars/aosp_target_release)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${LINEAGE_DIR:-$REPO_ROOT/../lineage}"
PRODUCT="${1:-lineage_surface}"
VARIANT="${2:-userdebug}"
RELEASE="${LINEAGE_RELEASE:-cp2a}"
shift $(( $# > 2 ? 2 : $# )); [ "${1:-}" = "--" ] && shift
[ -e "$TREE/vendor/surfacelineage/kernel/kernel" ] || { echo "kernel not staged: run scripts/lineage-stage-kernel.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/mesa/Android.bp" ] || { echo "Mesa not staged: run scripts/mesa-build.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/kernelsu/KernelSU.apk" ] || { echo "KernelSU manager not staged: run scripts/kernelsu-stage.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/iptsd/Android.bp" ] || { echo "iptsd not staged: run scripts/iptsd-stage.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/libcamera/src/meson.build" ] || { echo "libcamera not staged: run scripts/libcamera-stage.sh"; exit 1; }
# The Python tools that build libcamera (meson, ninja), installed by libcamera-stage.sh
LIBCAMERA_TOOLS="$REPO_ROOT/../work/libcamera/tools/bin"
[ -x "$LIBCAMERA_TOOLS/meson" ] || { echo "libcamera's build tools are missing: run scripts/libcamera-stage.sh"; exit 1; }
export PATH="$(cd "$LIBCAMERA_TOOLS" && pwd):$PATH"
[ -e "$TREE/vendor/surfacelineage/gboard/Android.bp" ] || echo "note: Gboard is not staged (scripts/gboard-stage.sh), so this build only has the standard keyboard"
"$REPO_ROOT/scripts/lineage-sync-device.sh" "$TREE"
"$REPO_ROOT/scripts/lineage-apply-patches.sh" "$TREE"
cd "$TREE"
set +u
source build/envsetup.sh >/dev/null
lunch "$PRODUCT-$RELEASE-$VARIANT"
set -u
# A number for each build: after an update, Android only redoes its app and permission setup if the
# number has changed
export BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M%S)}"
start=$(date +%s)
[ $# -gt 0 ] || set -- droid target-files-package otatools
m "$@"
echo "build finished in $(( ($(date +%s) - start) / 60 )) min: $TREE/out/target/product/$(get_build_var TARGET_DEVICE)"
