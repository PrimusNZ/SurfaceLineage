#!/usr/bin/env bash
# Build Mesa for SurfaceLineage (Android x86_64, NDK cross build in a Docker container) and stage it
# as Android prebuilts.
#   Haswell (Gen7.5): crocus (EGL/GLES) + hasvk (Vulkan).
#   Skylake (Gen9) and newer: iris (EGL/GLES) + anv (Vulkan).
#   Mesa picks the GLES driver from the GPU's PCI ID; dlkm_loader picks the Vulkan one at boot.
#   The Intel drivers precompile internal OpenCL C shaders, so a host mesa_clc/vtn_bindgen2 is built
#   first (stage 1, with LLVM 19, cached in ../work/mesa/clc).
#
# Usage: scripts/mesa-build.sh [tree-dir]
#   Builds into ../work/mesa, stages into <tree-dir>/vendor/surfacelineage/mesa (default ../lineage) if it exists.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$TOP/lineage}}"
WORK="${MESA_WORK:-$TOP/work/mesa}"
MESA_TAG="${MESA_TAG:-mesa-26.3.2}"
NDK="${NDK_DIR:-$TOP/kernel-src/prebuilts/ndk-r27}"
API=35
IMAGE=surfacelineage-mesa-build:3

stage() {
  D="$TREE/vendor/surfacelineage/mesa"
  rm -rf "$D"; mkdir -p "$D/lib64"
  # Mesa's bundled libdrm* stay out: AOSP's vendor libdrm provides them
  for f in "$WORK"/staging/vendor/lib64/*.so; do case "$(basename "$f")" in libdrm*) ;; *) cp -L "$f" "$D/lib64/";; esac; done
  cp -L "$WORK"/staging/vendor/lib64/egl/*.so "$D/lib64/" 2>/dev/null || true
  cp -L "$WORK"/staging/vendor/lib64/hw/*.so "$D/lib64/" 2>/dev/null || true
  cp "$REPO_ROOT/graphics/mesa/Android.bp.prebuilt" "$D/Android.bp"
  echo "$MESA_TAG" > "$D/VERSION"
  echo "== staged into $D"; ls "$D/lib64"
}
# MESA_STAGE_ONLY=1: only (re)stage an earlier build into the LineageOS tree
if [ "${MESA_STAGE_ONLY:-0}" = 1 ]; then stage; exit 0; fi

[ -x "$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/clang" ] || { echo "NDK not found at $NDK"; exit 1; }
mkdir -p "$WORK"
docker image inspect "$IMAGE" >/dev/null 2>&1 || docker build -q -t "$IMAGE" "$REPO_ROOT/graphics/mesa" >/dev/null

if [ ! -d "$WORK/src/.git" ]; then
  git clone -q --depth=1 -b "$MESA_TAG" https://gitlab.freedesktop.org/mesa/mesa.git "$WORK/src"
fi
[ "$(git -C "$WORK/src" describe --tags --exact-match 2>/dev/null)" = "$MESA_TAG" ] \
  || { echo "$WORK/src is not at $MESA_TAG; remove it to re-clone"; exit 1; }
for p in "$REPO_ROOT"/graphics/mesa/patches/*.patch; do
  [ -e "$p" ] || continue
  git -C "$WORK/src" apply --check -R "$p" 2>/dev/null || git -C "$WORK/src" apply "$p"
done
sed -e "s|@TC@|/ndk/toolchains/llvm/prebuilt/linux-x86_64|g" -e "s|@API@|$API|g" \
  "$REPO_ROOT/graphics/mesa/cross-android-x86_64.ini.in" > "$WORK/cross.ini"

rm -rf "$WORK/build" "$WORK/staging"
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp \
  -v "$NDK:/ndk:ro" -v "$WORK:/w" -w /w "$IMAGE" bash -euc "
  # Stage 1: host mesa_clc + vtn_bindgen2 (cached in /w/clc)
  if [ ! -x clc/inst/bin/mesa_clc ]; then
    rm -rf clc
    meson setup clc/build src --prefix=/w/clc/inst --libdir=lib --buildtype=release \
      -Dplatforms= -Dgallium-drivers= -Dvulkan-drivers= -Dmesa-clc=enabled -Dinstall-mesa-clc=true \
      -Dllvm=enabled -Dshared-llvm=enabled -Dglx=disabled -Degl=disabled -Dgbm=disabled \
      -Dgles1=disabled -Dgles2=disabled -Dopengl=false -Dxmlconfig=disabled -Dvalgrind=disabled \
      -Dlibunwind=disabled -Dlmsensors=disabled -Dzstd=disabled -Dbuild-tests=false -Dtools= \
      > clc-setup.log 2>&1 || { tail -40 clc-setup.log; exit 1; }
    ninja -C clc/build > clc-build.log 2>&1 || { grep -m20 -B2 -A10 -E 'error|FAILED' clc-build.log; exit 1; }
    meson install -C clc/build --no-rebuild > clc-install.log 2>&1
  fi
  export PATH=/w/clc/inst/bin:\$PATH
  # Stage 2: Android cross build
  meson setup build src --cross-file cross.ini -Dmesa-clc=system \
    --buildtype=release -Db_ndebug=true --prefix=/vendor --libdir=lib64 --datadir=etc \
    -Dplatforms=android -Dplatform-sdk-version=$API -Dandroid-stub=true -Dandroid-libbacktrace=disabled \
    -Dgallium-drivers=crocus,iris -Dvulkan-drivers=intel_hasvk,intel \
    -Dllvm=disabled \
    -Degl=enabled -Dgles1=enabled -Dgles2=enabled -Degl-lib-suffix=_mesa -Dgles-lib-suffix=_mesa \
    -Dgbm=disabled -Dglx=disabled -Dopengl=true -Dgallium-va=disabled -Dvideo-codecs= \
    -Dallow-fallback-for=libdrm -Dxmlconfig=disabled -Dexpat=disabled -Dzstd=disabled \
    -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dbuild-tests=false -Dtools= \
    > build-setup.log 2>&1 || { tail -40 build-setup.log; exit 1; }
  ninja -C build > build.log 2>&1 || { grep -m20 -B2 -A10 -E 'error|FAILED' build.log; exit 1; }
  DESTDIR=/w/staging meson install -C build --no-rebuild --strip > install.log 2>&1
"
echo "== built $MESA_TAG:"
find "$WORK/staging" -name '*.so*' -printf '  %P\n' | sort

[ -d "$TREE/build/soong" ] && stage
