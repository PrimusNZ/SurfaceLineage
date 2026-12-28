#!/usr/bin/env bash
# Make your own Secure Boot key for SurfaceLineage. scripts/lineage-bootfs.sh signs the boot loader and
# the boot files with it. Each tablet that starts with Secure Boot on has to accept its certificate once.
# It's separate from the update keys (scripts/make-keys.sh): replacing it doesn't affect updates, but
# each of those tablets then has to accept the new certificate.
# Usage: scripts/make-secure-boot-key.sh <name> [folder]   (default: keys, which git ignores)
#   <name>  who the key belongs to, such as your GitHub name. It is shown when a tablet accepts the key.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="${1:-}"
KEYS="$(realpath -m "${2:-${KEYS_DIR:-$REPO_ROOT/keys}}")"
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ ]] \
  || { echo "usage: scripts/make-secure-boot-key.sh <name> [folder]   (letters, digits, spaces and . _ - in the name)"; exit 1; }
command -v openssl >/dev/null || { echo "openssl not found"; exit 1; }
# Never where git or the web server for updates could share it
case "$KEYS/" in
  "$REPO_ROOT/out"/*) echo "keep the key out of the out folder: a web server may share it"; exit 1;;
  "$REPO_ROOT"/*) git -C "$REPO_ROOT" check-ignore -q "$KEYS/secureboot.key" \
    || { echo "git doesn't ignore $KEYS, so the key could end up on GitHub: use the keys folder"; exit 1; };;
esac
for f in secureboot.key secureboot.crt; do
  [ ! -e "$KEYS/$f" ] || { echo "$KEYS/$f already exists: nothing changed"; exit 1; }
done

umask 077
mkdir -p "$KEYS"
WORK="$(mktemp -d "$KEYS/new.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
openssl req -new -x509 -newkey rsa:2048 -nodes -sha256 -days 10000 \
  -keyout "$WORK/secureboot.key" -out "$WORK/secureboot.crt" -subj "/O=$NAME/CN=SurfaceLineage Secure Boot" \
  -addext "keyUsage=critical,digitalSignature" -addext "extendedKeyUsage=codeSigning" 2>/dev/null
mv "$WORK/secureboot.key" "$WORK/secureboot.crt" "$KEYS/"
echo "key: $KEYS/secureboot.key"
openssl x509 -in "$KEYS/secureboot.crt" -noout -subject -fingerprint -sha1
echo "secureboot.key is private: anyone who has it can make boot files your tablets accept."
echo "Back up the folder somewhere else now."
