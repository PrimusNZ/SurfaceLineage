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
[ -e "$TREE/vendor/surfacelineage/app-stores/Android.bp" ] || { echo "F-Droid and Aurora Store not staged: run scripts/app-stores-stage.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/iptsd/Android.bp" ] || { echo "iptsd not staged: run scripts/iptsd-stage.sh"; exit 1; }
[ -e "$TREE/vendor/surfacelineage/libcamera/src/meson.build" ] || { echo "libcamera not staged: run scripts/libcamera-stage.sh"; exit 1; }
# The Python tools that build libcamera (meson, ninja), installed by libcamera-stage.sh
LIBCAMERA_TOOLS="$REPO_ROOT/../work/libcamera/tools/bin"
[ -x "$LIBCAMERA_TOOLS/meson" ] || { echo "libcamera's build tools are missing: run scripts/libcamera-stage.sh"; exit 1; }
export PATH="$(cd "$LIBCAMERA_TOOLS" && pwd):$PATH"
[ -e "$TREE/vendor/surfacelineage/gboard/Android.bp" ] || echo "note: Gboard is not staged (scripts/gboard-stage.sh), so this build only has the standard keyboard"
# Your signing keys (scripts/make-keys.sh), at the place where LineageOS looks for private keys
KEYS="${KEYS_DIR:-$REPO_ROOT/keys}"
PRIVATE="vendor/lineage-priv/keys"
[ -e "$KEYS/releasekey.pk8" ] || { echo "no signing keys in $KEYS: make your own with scripts/make-keys.sh"; exit 1; }
# Android's test keys are public: anyone can sign apps and updates with them
public_key() { openssl x509 -in "$1" -noout -pubkey; }
for certificate in "$KEYS"/*.x509.pem; do
  for test_key in "$TREE"/build/make/target/product/security/*.x509.pem; do
    [ "$(public_key "$certificate")" != "$(public_key "$test_key")" ] \
      || { echo "$certificate is one of Android's public test keys: make your own with scripts/make-keys.sh"; exit 1; }
  done
done
# Files that haven't changed keep their dates, so the next build doesn't sign everything again
(umask 077; mkdir -p "$TREE/$PRIVATE"; cp -p "$KEYS"/*.pk8 "$KEYS"/*.x509.pem "$TREE/$PRIVATE/")
CERTIFICATE="$PRIVATE/releasekey"
LINE="PRODUCT_DEFAULT_DEV_CERTIFICATE := $CERTIFICATE"
[ "$(cat "$TREE/$PRIVATE/keys.mk" 2>/dev/null)" = "$LINE" ] || echo "$LINE" > "$TREE/$PRIVATE/keys.mk"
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
# number has changed. It's the build's date in this computer's time zone; updates are named after it.
export BUILD_DATETIME="${BUILD_DATETIME:-$(date +%s)}"
export BUILD_NUMBER="${BUILD_NUMBER:-$(date -d "@$BUILD_DATETIME" +%Y%m%d.%H%M%S)}"
start=$(date +%s)
[ $# -gt 0 ] || set -- droid target-files-package otatools
m "$@"
echo "build finished in $(( ($(date +%s) - start) / 60 )) min: $TREE/out/target/product/$(get_build_var TARGET_DEVICE)"
