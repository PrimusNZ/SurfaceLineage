#!/usr/bin/env bash
# Make your own signing keys for SurfaceLineage. scripts/lineage-build.sh signs Android and its apps with
# them, and scripts/lineage-ota.sh signs updates. A tablet only installs updates signed with the same key as
# the system it runs, so make them once, keep them private, and back them up.
# Usage: scripts/make-keys.sh <name> [folder]   (default: keys, which git ignores)
#   <name>  who the keys belong to, such as your GitHub name. Everyone who has an image can read it.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="${1:-}"
KEYS="$(realpath -m "${2:-${KEYS_DIR:-$REPO_ROOT/keys}}")"
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ ]] \
  || { echo "usage: scripts/make-keys.sh <name> [folder]   (letters, digits, spaces and . _ - in the name)"; exit 1; }
command -v openssl >/dev/null || { echo "openssl not found"; exit 1; }
# Never where git or the web server for updates could share them
case "$KEYS/" in
  "$(realpath -m "$REPO_ROOT/../out")"/*) echo "keep the keys out of ../out: a web server may share it"; exit 1;;
  "$REPO_ROOT"/*) git -C "$REPO_ROOT" check-ignore -q "$KEYS/releasekey.pk8" \
    || { echo "git doesn't ignore $KEYS, so the keys could end up on GitHub: use the keys folder"; exit 1; };;
esac
[ -z "$(find "$KEYS" \( -name '*.pk8' -o -name '*.pem' \) 2>/dev/null)" ] \
  || { echo "$KEYS already has keys: nothing changed. With new keys, installed tablets refuse your updates."; exit 1; }

umask 077
mkdir -p "$KEYS"
WORK="$(mktemp -d "$KEYS/new.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
# releasekey signs updates and most apps; the others sign apps and services that share permissions
for key in releasekey platform shared media networkstack sdk_sandbox bluetooth nfc; do
  openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -nocrypt -outform DER -out "$WORK/$key.pk8"
  openssl req -new -x509 -sha256 -key "$WORK/$key.pk8" -keyform DER -out "$WORK/$key.x509.pem" -days 10000 \
    -subj "/O=$NAME/CN=SurfaceLineage $key"
done
# Android's build looks for its general key under this name too
cp "$WORK/releasekey.pk8" "$WORK/testkey.pk8"
cp "$WORK/releasekey.x509.pem" "$WORK/testkey.x509.pem"
mv "$WORK"/*.x509.pem "$WORK"/*.pk8 "$KEYS/"
echo "keys: $KEYS"
openssl x509 -in "$KEYS/releasekey.x509.pem" -noout -subject -fingerprint -sha256
echo "The .pk8 files are private: anyone who has them can make updates your tablets accept."
echo "Back up the folder somewhere else now. If it is lost, tablets can only be updated by reinstalling from USB."
