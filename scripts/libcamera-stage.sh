#!/usr/bin/env bash
# Stage libcamera (cameras of Surface models with an Intel IPU3, such as the Surface Pro 4) into
# <tree>/vendor/surfacelineage/libcamera: src (libcamera), patches (camera/libcamera/patches) and aospext
# (builds it as part of the Android build), at the commits pinned in camera/libcamera/manifest.txt.
# Also installs the Python build tools that libcamera needs in ../work/libcamera/tools.
# Usage: scripts/libcamera-stage.sh [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$TOP/lineage}}"
WORK="$TOP/work/libcamera"
# shellcheck disable=SC1091
source "$REPO_ROOT/camera/libcamera/manifest.txt"
D="$TREE/vendor/surfacelineage/libcamera"

for t in openssl rsync; do
  command -v "$t" >/dev/null || { echo "missing $t (package: $t)"; exit 1; }
done

# fetch <dir> <url> <commit>
fetch() {
  [ -d "$1/.git" ] || git init -q "$1"
  if [ "$(git -C "$1" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$3" ]; then
    git -C "$1" fetch -q --depth=1 "$2" "$3"
    git -C "$1" checkout -q --force --detach FETCH_HEAD
  fi
}
mkdir -p "$WORK"
fetch "$WORK/src" "$libcamera_url" "$libcamera_commit"
fetch "$WORK/aospext" "$aospext_url" "$aospext_commit"

# Every patch must apply before anything in the tree is replaced
rm -rf "$WORK/check"; mkdir "$WORK/check"
git -C "$WORK/src" archive HEAD | tar x -C "$WORK/check"
for p in "$REPO_ROOT"/camera/libcamera/patches/*.patch; do
  patch -d "$WORK/check" -p1 -f -s < "$p" || { echo "$(basename "$p") does not apply"; exit 1; }
done
rm -rf "$WORK/check"

# Python tools: a virtual environment, made again when the pins change
if [ "$(cat "$WORK/tools/.pins" 2>/dev/null || true)" != "$python_tools" ]; then
  rm -rf "$WORK/tools"
  python3 -m venv "$WORK/tools" || { echo "python3 venv failed (package: python3-venv)"; exit 1; }
  # shellcheck disable=SC2086
  "$WORK/tools/bin/pip" install -q --disable-pip-version-check $python_tools
  [ -x "$WORK/tools/bin/pkg-config" ] || ln -s pkgconf "$WORK/tools/bin/pkg-config"
  echo "$python_tools" > "$WORK/tools/.pins"
fi

rm -rf "$D"; mkdir -p "$D/src" "$D/aospext"
git -C "$WORK/src" archive HEAD | tar x -C "$D/src"
git -C "$WORK/aospext" archive HEAD | tar x -C "$D/aospext"
# pkg-config from the Python tools, not the computer's
sed -i "s|^pkgconfig = .*|pkgconfig = '$WORK/tools/bin/pkg-config'|" "$D/aospext/tools/meson_aosp_cross.cfg"
cp -r "$REPO_ROOT/camera/libcamera/patches" "$D/patches"
echo "staged libcamera ${libcamera_commit:0:12} into $D"
