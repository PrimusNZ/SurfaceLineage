#!/usr/bin/env bash
# Stage iptsd (multi-touch and pen on Surface models with an Intel touch controller) into
# <tree>/vendor/surfacelineage/iptsd: linux-surface's source at the commit pinned in
# touch/iptsd/manifest.txt with the patches in touch/iptsd/patches, the libraries iptsd pins, and our
# Android build files from touch/iptsd.
# The Android build compiles it.
# Usage: scripts/iptsd-stage.sh [tree-dir]
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${1:-${LINEAGE_DIR:-$TOP/lineage}}"
WORK="$TOP/work/iptsd"
# shellcheck disable=SC1091
source "$REPO_ROOT/touch/iptsd/manifest.txt"
D="$TREE/vendor/surfacelineage/iptsd"
SRC="$WORK/src"

mkdir -p "$WORK/downloads"
[ -d "$SRC/.git" ] || git init -q "$SRC"
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null || true)" != "$iptsd_commit" ]; then
  git -C "$SRC" fetch -q --depth=1 "$iptsd_url" "$iptsd_commit"
  git -C "$SRC" checkout -q --force --detach FETCH_HEAD
fi

rm -rf "$D"; mkdir -p "$D/deps"
# dep <iptsd subproject> <name in deps/> <paths to copy...>: download at iptsd's own pin and checksum
dep() {
  local wrap="$SRC/subprojects/$1.wrap" out="$D/deps/$2" dir url file sum p
  shift 2
  dir="$(sed -n 's/^directory = //p' "$wrap")"; url="$(sed -n 's/^source_url = //p' "$wrap")"
  file="$WORK/downloads/$(sed -n 's/^source_filename = //p' "$wrap")"; sum="$(sed -n 's/^source_hash = //p' "$wrap")"
  if ! echo "$sum  $file" | sha256sum -c --status 2>/dev/null; then
    curl -fsSL --retry 3 -o "$file" "$url"
    echo "$sum  $file" | sha256sum -c --status || { echo "$(basename "$file") checksum mismatch"; exit 1; }
  fi
  rm -rf "$WORK/x"; mkdir -p "$WORK/x" "$out"
  case "$file" in
    *.zip) python3 -I -m zipfile -e "$file" "$WORK/x" ;;
    *) tar xf "$file" -C "$WORK/x" ;;
  esac
  for p in "$@"; do mkdir -p "$out/$(dirname "$p")"; cp -r "$WORK/x/$dir/$p" "$out/$p"; done
}
dep cli11 cli11 include LICENSE
dep eigen eigen Eigen COPYING.MPL2
dep fmt fmt include LICENSE
dep inih inih ini.c ini.h cpp LICENSE.txt
dep microsoft-gsl gsl include LICENSE
dep spdlog spdlog include LICENSE
rm -rf "$WORK/x"

cp -r "$SRC/src" "$SRC/LICENSE" "$D/"
cp -r "$SRC/etc/presets" "$D/presets"
cp -r "$REPO_ROOT/touch/iptsd/." "$D/"
rm -rf "$D/patches"
for p in "$REPO_ROOT"/touch/iptsd/patches/*.patch; do
  patch -d "$D" -p1 -s --no-backup-if-mismatch < "$p" || { echo "$(basename "$p") does not apply"; exit 1; }
done
echo "staged iptsd ${iptsd_commit:0:12} into $D"
