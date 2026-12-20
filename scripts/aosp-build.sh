#!/usr/bin/env bash
# Build SurfaceDroid in the AOSP tree.
# Usage: scripts/aosp-build.sh [product] [variant] [-- extra m arguments]
#   default: surfacedroid_sp3 userdebug, release config cp4a (aosp_current on android17-qpr2-release)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AOSP="${AOSP_DIR:-$REPO_ROOT/../aosp}"
PRODUCT="${1:-surfacedroid_sp3}"
VARIANT="${2:-userdebug}"
RELEASE="${AOSP_RELEASE:-cp4a}"
shift $(( $# > 2 ? 2 : $# )); [ "${1:-}" = "--" ] && shift
[ -e "$AOSP/vendor/surfacedroid/kernel/kernel" ] || { echo "kernel not staged: run scripts/aosp-stage-kernel.sh"; exit 1; }
[ -e "$AOSP/vendor/surfacedroid/mesa/Android.bp" ] || { echo "Mesa not staged: run scripts/mesa-build.sh"; exit 1; }
"$REPO_ROOT/scripts/aosp-sync-device.sh" "$AOSP"
"$REPO_ROOT/scripts/aosp-apply-patches.sh" "$AOSP"
cd "$AOSP"
set +u
source build/envsetup.sh >/dev/null
lunch "$PRODUCT-$RELEASE-$VARIANT"
set -u
start=$(date +%s)
m "$@"
echo "build finished in $(( ($(date +%s) - start) / 60 )) min: $AOSP/out/target/product/$(get_build_var TARGET_DEVICE)"
