#!/usr/bin/env bash
# Apply the linux-surface 6.18 series + SurfaceLineage patches to kernel-src/common,
# commit the result on branch surfacelineage-6.18, and install devices/surfacelineage.
# Idempotent: if common is already on surfacelineage-6.18, only the device dir is refreshed
# and any SurfaceLineage patches not yet committed are applied.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${1:-${KERNEL_SRC:-$REPO_ROOT/../kernel-src}}"
COMMON="$KSRC/common"
BRANCH=surfacelineage-6.18
LS_DIR="$REPO_ROOT/kernel/patches/linux-surface"
SD_DIR="$REPO_ROOT/kernel/patches/surfacelineage"
# shellcheck disable=SC1091
source <(grep -E '^[a-z_]+=' "$REPO_ROOT/kernel/manifest.txt")

# Rejected hunks that are expected on 6.18.39 (AOSP lacks later stable context).
# They are fixed up by 0100-surfacelineage-fixups.patch. Format: <patch>:<file>.rej
KNOWN_REJECTS=(
  "0005:drivers/iommu/intel/iommu.c.rej"
  "0010:drivers/hid/hid-multitouch.c.rej"
  "0013:drivers/iommu/intel/iommu.c.rej"
  "0016:drivers/hid/hid-multitouch.c.rej"
)

cd "$COMMON"
git_c() { git -c user.name="SurfaceLineage Build" -c user.email="build@surfacelineage.invalid" "$@"; }

if [ "$(git rev-parse --abbrev-ref HEAD)" != "$BRANCH" ]; then
  [ "$(git rev-parse HEAD)" = "$common_commit" ] || { echo "common is not at pinned $common_commit; run kernel-sync.sh"; exit 1; }
  git status --porcelain | grep -q . && { echo "common has uncommitted changes; refusing"; exit 1; }
  git checkout -q -b "$BRANCH"

  : > "$KSRC/.surfacelineage-rejects"
  for p in "$LS_DIR"/*.patch; do
    name="$(basename "$p")"
    log="$KSRC/.surfacelineage-patch-${name%.patch}.log"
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
      echo "   known reject: $key"; echo "$key" >> "$KSRC/.surfacelineage-rejects"
      rm -f "$f"
    done < <(comm -13 "$KSRC/.rej-before" "$KSRC/.rej-after")
  done
  rm -f "$KSRC/.rej-before" "$KSRC/.rej-after"
  find . -name '*.rej' -delete
  find . -name '*.orig' -delete
  git add -A
  git_c commit -q -m "SurfaceLineage: apply linux-surface ${linux_surface_patch_dir} (${linux_surface_commit})"
fi

# SurfaceLineage patches: applied one commit each, skipped when already applied.
for p in "$SD_DIR"/*.patch; do
  [ -e "$p" ] || continue
  name="$(basename "$p")"
  if git log --format=%s | grep -xF "SurfaceLineage: $name" >/dev/null; then
    echo "== $name already applied"; continue
  fi
  echo "== surfacelineage $name"
  patch -p1 --no-backup-if-mismatch --dry-run -s < "$p" >/dev/null
  patch -p1 --no-backup-if-mismatch -s < "$p"
  git add -A
  git_c commit -q -m "SurfaceLineage: $name"
done

# KernelSU, built into the GKI vmlinux (one commit). The source is copied into drivers/kernelsu
# (Kleaf does not follow KernelSU setup.sh's symlink out of common/); its version comes from the
# manifest because the copy has no KernelSU git history. x86_64 needs the runtime syscall
# dispatcher patch (KSU_X86_PATCH_SYSCALL_DISPATCHER, KernelSU >= 3.3.0).
KSU_MSG="SurfaceLineage: KernelSU ${kernelsu_tag}"
if ! git log --format=%s | grep -xF "$KSU_MSG" >/dev/null; then
  echo "== KernelSU ${kernelsu_tag}"
  KSU_SRC="$KSRC/KernelSU"
  [ -d "$KSU_SRC/.git" ] || git clone -q "$kernelsu_url" "$KSU_SRC"
  git -C "$KSU_SRC" fetch -q origin tag "$kernelsu_tag" 2>/dev/null || true
  git -C "$KSU_SRC" checkout -q "$kernelsu_commit"
  rm -rf drivers/kernelsu
  cp -rL "$KSU_SRC/kernel" drivers/kernelsu   # -L: include/uapi is a symlink to ../../uapi
  sed -i "1i # SurfaceLineage: KernelSU ${kernelsu_tag} copied without git history; version pinned\\nKSU_GIT_VERSION := $((kernelsu_version - 30000))\\nKSU_GIT_VERSION_VALID := 1\\n" drivers/kernelsu/Kbuild
  grep -q kernelsu drivers/Makefile || printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> drivers/Makefile
  grep -q 'drivers/kernelsu/Kconfig' drivers/Kconfig || sed -i '/^endmenu/i source "drivers/kernelsu/Kconfig"' drivers/Kconfig
  D=arch/x86/configs/gki_defconfig
  # savedefconfig order (GKI checks it): CONFIG_KSU defaults to y; the dispatcher option goes
  # after CONFIG_INTERCONNECT (drivers/kernelsu is sourced at the end of the drivers menu)
  grep -q '^CONFIG_KSU_X86_PATCH_SYSCALL_DISPATCHER=y' "$D" || \
    sed -i '/^CONFIG_INTERCONNECT=y$/a CONFIG_KSU_X86_PATCH_SYSCALL_DISPATCHER=y' "$D"
  git add -A
  git_c commit -q -m "$KSU_MSG"
fi

# Device build files
rm -rf "$KSRC/devices/surfacelineage"
mkdir -p "$KSRC/devices"
cp -r "$REPO_ROOT/kernel/devices/surfacelineage" "$KSRC/devices/surfacelineage"
echo "kernel tree ready: $(git log -1 --oneline)"
