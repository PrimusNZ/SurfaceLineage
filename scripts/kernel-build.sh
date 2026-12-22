#!/usr/bin/env bash
# Build the SurfaceLineage kernel with Kleaf and collect the dist output.
# Usage: scripts/kernel-build.sh [gki|surfacelineage|abi-update|all]   (default: all)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${KERNEL_SRC:-$REPO_ROOT/../kernel-src}"
OUT="${KERNEL_OUT:-$REPO_ROOT/../out/kernel-$(date +%Y%m%d)}"
what="${1:-all}"
cd "$KSRC"

build_gki() {
  tools/bazel run //common:kernel_x86_64_dist -- --destdir=out/gki
}
build_surfacelineage() {
  tools/bazel run //devices/surfacelineage:surfacelineage_x86_64_dist -- --destdir=out/surfacelineage
}
abi_update() {
  # Adds the symbols our vendor modules import to common/gki/x86_64/symbols/surfacelineage
  tools/bazel run //devices/surfacelineage:surfacelineage_x86_64_abi_update_symbol_list
}
collect() {
  mkdir -p "$OUT"
  cp -a out/surfacelineage/. "$OUT/"
  # Vendor .config and module lists
  local vcfg
  vcfg="$(ls -t out/bazel/output_user_root/*/execroot/_main/bazel-out/k8-fastbuild/bin/devices/surfacelineage/surfacelineage_x86_64_config/out_dir/.config 2>/dev/null | head -1 || true)"
  [ -n "$vcfg" ] && cp "$vcfg" "$OUT/surfacelineage_x86_64_dot_config"
  grep -o '"[^"]*\.ko"' devices/surfacelineage/BUILD.bazel | tr -d '"' > "$OUT/vendor_modules.list"
  sed 's|.*/||' "$OUT/vendor_modules.list" > "$OUT/vendor_modules.load"
  echo "dist copied to $OUT"
}

case "$what" in
  gki) build_gki ;;
  surfacelineage) build_surfacelineage ;;
  abi-update) abi_update ;;
  all) build_gki; build_surfacelineage; collect ;;
  *) echo "usage: $0 [gki|surfacelineage|abi-update|all]"; exit 1 ;;
esac
