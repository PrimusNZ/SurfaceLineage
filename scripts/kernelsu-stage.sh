#!/usr/bin/env bash
# Stage the official KernelSU manager APK (version pinned in kernel/manifest.txt, must match the
# kernel's KernelSU) into <tree>/vendor/surfacelineage/kernelsu. It is shipped unmodified in
# /product/etc/surfacelineage and installed as a normal app on first boot (surface-ksu-install):
# KernelSU only accepts a manager signed with the official key, and a system prebuilt would be
# realigned/stripped by the build.
# Usage: scripts/kernelsu-stage.sh [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$REPO_ROOT/../lineage}}"
# shellcheck disable=SC1091
source <(grep -E '^kernelsu_[a-z0-9_]+=' "$REPO_ROOT/kernel/manifest.txt")
D="$TREE/vendor/surfacelineage/kernelsu"
APK="KernelSU_${kernelsu_tag}_${kernelsu_version}-release.apk"
mkdir -p "$D"
if ! echo "$kernelsu_manager_sha256  $D/KernelSU.apk" | sha256sum -c --status 2>/dev/null; then
  curl -fsSL -o "$D/KernelSU.apk.tmp" "$kernelsu_url/releases/download/$kernelsu_tag/$APK"
  echo "$kernelsu_manager_sha256  $D/KernelSU.apk.tmp" | sha256sum -c --status || { echo "KernelSU APK checksum mismatch"; exit 1; }
  mv "$D/KernelSU.apk.tmp" "$D/KernelSU.apk"
fi
cat > "$D/Android.bp" <<'BP'
// Staged by SurfaceLineage scripts/kernelsu-stage.sh (official KernelSU manager, unmodified).
soong_namespace {}

prebuilt_etc {
    name: "surfacelineage_kernelsu_apk",
    product_specific: true,
    src: "KernelSU.apk",
    sub_dir: "surfacelineage",
    filename: "KernelSU.apk",
}
BP
echo "staged $APK into $D"
