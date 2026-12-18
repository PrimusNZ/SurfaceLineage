#!/usr/bin/env bash
# Apply the linux-surface 6.18 series + SurfaceDroid patches to kernel-src/common,
# commit the result on branch surfacedroid-6.18, and install devices/surfacedroid.
# Idempotent: if common is already on surfacedroid-6.18, only the device dir is refreshed
# and any SurfaceDroid patches not yet committed are applied.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${1:-${KERNEL_SRC:-$REPO_ROOT/../kernel-src}}"
COMMON="$KSRC/common"
BRANCH=surfacedroid-6.18
LS_DIR="$REPO_ROOT/kernel/patches/linux-surface"
SD_DIR="$REPO_ROOT/kernel/patches/surfacedroid"
# shellcheck disable=SC1091
source <(grep -E '^[a-z_]+=' "$REPO_ROOT/kernel/manifest.txt")

# Rejected hunks that are expected on 6.18.39 (AOSP lacks later stable context).
# They are fixed up by 0100-surfacedroid-fixups.patch. Format: <patch>:<file>.rej
KNOWN_REJECTS=(
  "0005:drivers/iommu/intel/iommu.c.rej"
  "0010:drivers/hid/hid-multitouch.c.rej"
  "0013:drivers/iommu/intel/iommu.c.rej"
  "0016:drivers/hid/hid-multitouch.c.rej"
)

cd "$COMMON"
git_c() { git -c user.name="SurfaceDroid Build" -c user.email="build@surfacedroid.invalid" "$@"; }

if [ "$(git rev-parse --abbrev-ref HEAD)" != "$BRANCH" ]; then
  [ "$(git rev-parse HEAD)" = "$common_commit" ] || { echo "common is not at pinned $common_commit; run kernel-sync.sh"; exit 1; }
  git status --porcelain | grep -q . && { echo "common has uncommitted changes; refusing"; exit 1; }
  git checkout -q -b "$BRANCH"

  : > "$KSRC/.surfacedroid-rejects"
  for p in "$LS_DIR"/*.patch; do
    name="$(basename "$p")"
    log="$KSRC/.surfacedroid-patch-${name%.patch}.log"
    echo "== linux-surface $name"
    find . -name '*.rej' -not -path './.git/*' | sort > "$KSRC/.rej-before"
    patch -p1 -N --no-backup-if-mismatch < "$p" > "$log" 2>&1 || true
    if grep -qE 'malformed|can.t find file|Only garbage' "$log"; then echo "patch error in $name (see $log)"; exit 1; fi
    find . -name '*.rej' -not -path './.git/*' | sort > "$KSRC/.rej-after"
    while read -r f; do
      [ -n "$f" ] || continue
      key="${name%%-*}:${f#./}"
      ok=0; for k in "${KNOWN_REJECTS[@]}"; do [ "$k" = "$key" ] && ok=1; done
      if [ $ok = 0 ]; then echo "UNEXPECTED reject: $key (see $log)"; exit 1; fi
      echo "   known reject: $key"; echo "$key" >> "$KSRC/.surfacedroid-rejects"
      rm -f "$f"
    done < <(comm -13 "$KSRC/.rej-before" "$KSRC/.rej-after")
  done
  rm -f "$KSRC/.rej-before" "$KSRC/.rej-after"
  find . -name '*.rej' -delete
  find . -name '*.orig' -delete
  git add -A
  git_c commit -q -m "SurfaceDroid: apply linux-surface ${linux_surface_patch_dir} (${linux_surface_commit})"
fi

# SurfaceDroid patches: applied one commit each, skipped when already applied.
for p in "$SD_DIR"/*.patch; do
  [ -e "$p" ] || continue
  name="$(basename "$p")"
  if git log --format=%s | grep -qxF "SurfaceDroid: $name"; then
    echo "== $name already applied"; continue
  fi
  echo "== surfacedroid $name"
  patch -p1 --no-backup-if-mismatch --dry-run -s < "$p" >/dev/null
  patch -p1 --no-backup-if-mismatch -s < "$p"
  git add -A
  git_c commit -q -m "SurfaceDroid: $name"
done

# Device build files
rm -rf "$KSRC/devices/surfacedroid"
mkdir -p "$KSRC/devices"
cp -r "$REPO_ROOT/kernel/devices/surfacedroid" "$KSRC/devices/surfacedroid"
echo "kernel tree ready: $(git log -1 --oneline)"
