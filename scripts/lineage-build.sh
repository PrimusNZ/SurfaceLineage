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
# Your signing keys (scripts/make-keys.sh), at the place where LineageOS looks for private keys
KEYS="${KEYS_DIR:-$REPO_ROOT/../keys}"
PRIVATE="vendor/lineage-priv/keys"
if [ -e "$KEYS/releasekey.pk8" ]; then
  # Files that haven't changed keep their dates, so the next build doesn't sign everything again
  (umask 077; mkdir -p "$TREE/$PRIVATE"; cp -p "$KEYS"/*.pk8 "$KEYS"/*.x509.pem "$TREE/$PRIVATE/")
  CERTIFICATE="$PRIVATE/releasekey"
  LINE="PRODUCT_DEFAULT_DEV_CERTIFICATE := $CERTIFICATE"
  [ "$(cat "$TREE/$PRIVATE/keys.mk" 2>/dev/null)" = "$LINE" ] || echo "$LINE" > "$TREE/$PRIVATE/keys.mk"
else
  echo "warning: no signing keys in $KEYS (scripts/make-keys.sh), so this build is signed with Android's public test keys"
  rm -rf "${TREE:?}/vendor/lineage-priv/keys"
  CERTIFICATE="build/make/target/product/security/testkey"
fi
"$REPO_ROOT/scripts/lineage-sync-device.sh" "$TREE"
"$REPO_ROOT/scripts/lineage-apply-patches.sh" "$TREE"
cd "$TREE"
set +u
source build/envsetup.sh >/dev/null
lunch "$PRODUCT-$RELEASE-$VARIANT"
set -u
[ "$(get_build_var DEFAULT_SYSTEM_DEV_CERTIFICATE)" = "$CERTIFICATE" ] \
  || { echo "the build doesn't use the key $CERTIFICATE"; exit 1; }
# A number for each build: after an update, Android only redoes its app and permission setup if the
# number has changed
export BUILD_NUMBER="${BUILD_NUMBER:-$(date -u +%Y%m%d.%H%M%S)}"
start=$(date +%s)
[ $# -gt 0 ] || set -- droid target-files-package otatools
m "$@"
echo "build finished in $(( ($(date +%s) - start) / 60 )) min: $TREE/out/target/product/$(get_build_var TARGET_DEVICE)"
