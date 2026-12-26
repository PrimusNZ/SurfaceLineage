#!/usr/bin/env bash
# Make an over-the-air update from the last LineageOS build, in a folder that any web server can
# share: the update zip and updates.json, the list the Updater app reads. The folder's web address is set
# before the build (device/microsoft/surface-common/config.mk) and can be changed in the app.
# It's labelled unstable, so only tablets that opted in to unstable updates are offered it. Once it's
# tested, scripts/ota_channel.py stable labels it stable, for every tablet.
# The newest 5 stable and 5 unstable updates are kept in the folder.
# It is a full update, so it installs over any older build. It's signed with Android's public test key.
# Usage: scripts/lineage-ota.sh -c "change" [-c "change"]... [out-folder]   (default: ../out)
#   -c   a line of the change log that the Updater app shows: what changed since the previous update,
#        stable or unstable, such as "Test camera support"
# Run after scripts/lineage-build.sh.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TOP="$(cd "$REPO_ROOT/.." && pwd)"
TREE="${LINEAGE_DIR:-$TOP/lineage}"
P="${PRODUCT_OUT:-$TREE/out/target/product/surface}"
HOST="$TREE/out/host/linux-x86"
CHANGES=()
while getopts c: o; do
  case "$o" in c) CHANGES+=("$OPTARG");; *) exit 1;; esac
done
shift $((OPTIND - 1))
[ ${#CHANGES[@]} -gt 0 ] || { echo 'say what changed since the previous update: -c "change", for each change'; exit 1; }
OUT="$(realpath -m "${1:-$TOP/out}")"
WORK="${WORK_DIR:-$TOP/work/lineage-ota}"
TARGET_FILES="$(ls -t "$P"/obj/PACKAGING/target_files_intermediates/*target_files*.zip 2>/dev/null | head -1 || true)"
[ -n "$TARGET_FILES" ] && [ -x "$HOST/bin/ota_from_target_files" ] \
  || { echo "no target files or OTA tools in $TREE/out: run scripts/lineage-build.sh"; exit 1; }
# The boot files must be from the same build as the system in the target files
[ "$P/ramdisk.img" -nt "$TARGET_FILES" ] || [ "$P/vendor_ramdisk.img" -nt "$TARGET_FILES" ] \
  && { echo "$TARGET_FILES is older than the ramdisks: run scripts/lineage-build.sh"; exit 1; }
for t in zip unzip; do command -v $t >/dev/null || { echo "$t not found"; exit 1; }; done

rm -rf "$WORK"; mkdir -p "$WORK/RADIO" "$WORK/META" "$OUT"
trap 'rm -rf "$WORK"' EXIT

# Add the boot files as the bootfs partition: its image is made after the Android build
echo "== boot files"
"$REPO_ROOT/scripts/lineage-bootfs.sh" "$WORK/RADIO/bootfs.img"
cp --reflink=auto "$TARGET_FILES" "$WORK/target_files.zip"
unzip -p "$TARGET_FILES" META/ab_partitions.txt | sed '/^$/d' > "$WORK/META/ab_partitions.txt"
echo bootfs >> "$WORK/META/ab_partitions.txt"
(cd "$WORK" && zip -q -1 target_files.zip RADIO/bootfs.img META/ab_partitions.txt)

echo "== update package"
JAVA_BIN="$(ls -d "$TREE"/prebuilts/jdk/jdk*/linux-x86/bin 2>/dev/null | sort -V | tail -1)"
(cd "$TREE" && PATH="$HOST/bin:$JAVA_BIN:$PATH" \
  ota_from_target_files -p "$HOST" "$WORK/target_files.zip" "$WORK/update.zip")

echo "== update list"
for f in SYSTEM/build.prop SYSTEM_EXT/etc/build.prop PRODUCT/etc/build.prop; do
  unzip -p "$TARGET_FILES" "$f" 2>/dev/null || true
done > "$WORK/build.prop"
python3 -IB - "$WORK/update.zip" "$WORK/build.prop" "$OUT" "$REPO_ROOT/scripts" "${CHANGES[@]}" <<'PY'
import hashlib, os, shutil, sys, time, zipfile

package, build_prop, out, scripts, *lines = sys.argv[1:]
sys.path.insert(0, scripts)
import ota_channel

def key_values(text):
    return dict(l.strip().split("=", 1) for l in text.splitlines() if "=" in l and not l.startswith("#"))

prop = key_values(open(build_prop).read())
with zipfile.ZipFile(package) as z:
    meta = key_values(z.read("META-INF/com/android/metadata").decode())
stamp = int(meta["post-timestamp"])
version = prop["ro.lineage.build.version"]
build = time.strftime("%Y%m%d-%H%M", time.gmtime(stamp))
name = f"surfacelineage-{version}-{build}.zip"
with open(package, "rb") as f:
    sha256 = hashlib.file_digest(f, "sha256").hexdigest()

# Everything the Updater app reads. The URL is relative to updates.json.
update = {
    "channel": "unstable",
    "datetime": stamp,
    "type": prop["ro.lineage.releasetype"],
    "version": f"{version} build {build}",  # the app shows it as it is
    "changes": {"unstable": ota_channel.changes(lines)},
    "files": [{
        "filename": name,
        "url": name,
        "size": os.path.getsize(package),
        "sha256": sha256,
        "os_patch_level": meta["post-security-patch-level"],
        "os_sdk_level": int(meta["post-sdk-level"]),
        "ota_property_files": meta["ota-property-files"].strip(),
    }],
}
# The package first, under a temporary name until it's complete: a tablet may check at any time
path = os.path.join(out, name)
shutil.copyfile(package, path + ".part")
os.chmod(path + ".part", 0o644)
os.replace(path + ".part", path)
# Updates whose zip is gone leave the list, and old updates are deleted
ota_channel.save(out, [update] + [u for u in ota_channel.load(out) if u["files"][0]["filename"] != name])
print(f"update (unstable): {os.path.join(out, name)} ({os.path.getsize(package) >> 20} MiB)")
print(f"list:   {os.path.join(out, 'updates.json')}")
PY
