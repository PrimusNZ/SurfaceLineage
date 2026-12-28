#!/usr/bin/env bash
# Refresh the vendor module list and the KMI symbol list after changing the device fragment:
#  1. untrimmed _abi_update_symbol_list; when Kleaf reports undeclared modules, add them to
#     kernel/devices/surfacelineage/BUILD.bazel and run again
#  2. fold the updated common/gki/x86_64/symbols/surfacelineage into the 0101 commit on
#     surfacelineage-6.18 and regenerate the SurfaceLineage patches 0101+ from the branch
# Then run scripts/kernel-build.sh all (trimmed build, strict KMI checks) and scripts/kernel-test-qemu.sh.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="${KERNEL_SRC:-$REPO_ROOT/../kernel-src}"
LOG="${KMI_LOG:-$REPO_ROOT/../build-abi.log}"
BUILD_FILE="$REPO_ROOT/kernel/devices/surfacelineage/BUILD.bazel"
git_c() { git -c user.name="SurfaceLineage Build" -c user.email="build@surfacelineage.invalid" "$@"; }

cp "$REPO_ROOT"/kernel/devices/surfacelineage/* "$KSRC/devices/surfacelineage/"
cd "$KSRC"
ok=0
for attempt in $(seq 1 12); do
  echo "== abi_update_symbol_list (attempt $attempt)"
  if ./tools/bazel run --notrim //devices/surfacelineage:surfacelineage_x86_64_abi_update_symbol_list > "$LOG" 2>&1; then
    ok=1; break
  fi
  new="$(awk '/built but not copied/{f=1;next} f && /^    "[^"]+\.ko",$/{gsub(/[ ",]/,""); print; next} f && !/^    "/{f=0}' "$LOG" | sort -u)"
  [ -n "$new" ] || { grep -E '^ERROR' "$LOG" | head -20; echo "symbol list update failed (see $LOG)"; exit 1; }
  echo "adding modules:"; echo "$new" | sed 's/^/  /'
  python3 -I - "$BUILD_FILE" $new <<'PY'
import re, sys
f, new = sys.argv[1], sys.argv[2:]
s = open(f).read()
m = re.search(r'(_SURFACELINEAGE_MODULES = \[\n    # keep sorted; filled from Kleaf.s module report\n)(.*?)(\])', s, re.S)
mods = sorted(set(re.findall(r'"([^"]+)"', m.group(2)) + new))
s = s[:m.start(2)] + "".join(f'    "{x}",\n' for x in mods) + s[m.end(2):]
open(f, "w").write(s)
print(f"  {len(mods)} vendor modules")
PY
  cp "$BUILD_FILE" "$KSRC/devices/surfacelineage/"
done
[ "$ok" = 1 ] || { echo "symbol list update did not succeed (see $LOG)"; exit 1; }

cd "$KSRC/common"
if git diff --quiet -- gki/x86_64/symbols/surfacelineage; then
  echo "symbol list unchanged"
else
  git diff --stat -- gki/x86_64/symbols/surfacelineage
  target="$(git log --format='%H %s' | awk '$3=="0101-surfacelineage-kmi-symbol-list.patch"{print $1; exit}')"
  [ -n "$target" ] || { echo "0101 commit not found on $(git rev-parse --abbrev-ref HEAD)"; exit 1; }
  git_c commit -q --fixup="$target" -- gki/x86_64/symbols/surfacelineage
  GIT_SEQUENCE_EDITOR=true git_c rebase -q -i --autosquash "$target~1"
fi
# Regenerate every SurfaceLineage patch from 0101 on from the branch
for c in $(git log --reverse --format=%H "$(git log --format='%H %s' | awk '$3=="0101-surfacelineage-kmi-symbol-list.patch"{print $1; exit}')~1..HEAD"); do
  name="$(git log -1 --format=%s "$c" | sed 's/^SurfaceLineage: //')"
  case "$name" in *.patch) ;; *) continue ;; esac   # not a patch file, e.g. the KernelSU commit
  git format-patch -1 --stdout "$c" > "$REPO_ROOT/kernel/patches/surfacelineage/$name"
done
echo "KMI updated; next: scripts/kernel-build.sh all && scripts/kernel-test-qemu.sh"
