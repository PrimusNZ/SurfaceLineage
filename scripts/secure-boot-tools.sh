#!/usr/bin/env bash
# Download the boot loaders and tools for the signed boot files (scripts/lineage-bootfs.sh) into
# ../work/secure-boot. Nothing is installed on this computer. Every file is pinned by its checksum.
#   shim       the first boot loader, signed by Microsoft (UEFI CA 2011), and its key manager
#              MokManager, from Ubuntu
#   systemd    systemd-boot, the stub that makes a kernel and its files one program, and ukify, which
#              puts them together, from Ubuntu
#   sbsign     signs them with your key, from Ubuntu
#   pefile     a Python module that ukify needs
# Usage: scripts/secure-boot-tools.sh   (lineage-bootfs.sh runs it when something is missing)
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
D="${SECURE_BOOT_TOOLS:-$REPO_ROOT/../work/secure-boot}"
UBUNTU="${UBUNTU_MIRROR:-http://archive.ubuntu.com/ubuntu}/pool"
FILES=(
  "f8ed71ce2d91a304b6d5eb84997f846f331b554578bc02dbfe78e13ad8ac81a9 $UBUNTU/main/s/shim-signed/shim-signed_1.59+15.8-0ubuntu2_amd64.deb"
  "068d9c2f0c450c47869669367738057a604e5b8bab3b194ec7808c6e6e712ca6 $UBUNTU/universe/s/systemd/systemd-boot-efi_259.5-0ubuntu3_amd64.deb"
  "433ec6e00f448463bc7ca4129798ba59c61eb4be5cefba378514ee3d54342d35 $UBUNTU/universe/s/systemd/systemd-ukify_259.5-0ubuntu3_all.deb"
  "ae14776b92b5ae136c1a122086eadedd2110075319df4f54632fba717c85c35f $UBUNTU/main/s/sbsigntool/sbsigntool_0.9.4-3.1ubuntu7_amd64.deb"
  "76f8b485dcd3b1bb8166f1128d395fa3d87af26360c2358fb75b80019b957c6f https://files.pythonhosted.org/packages/54/16/12b82f791c7f50ddec566873d5bdd245baa1491bac11d15ffb98aecc8f8b/pefile-2024.8.26-py3-none-any.whl"
)
WANT="$(printf '%s\n' "${FILES[@]}" | sha256sum | cut -c1-64)"
[ "$(cat "$D/complete" 2>/dev/null)" = "$WANT" ] && exit 0
for t in curl dpkg-deb python3; do command -v $t >/dev/null || { echo "$t not found"; exit 1; }; done
echo "== downloading the boot loaders and signing tools"
rm -rf "${D:?}/root" "${D:?}/python"
rm -f "${D:?}/complete"
mkdir -p "$D/downloads" "$D/root" "$D/python"
for f in "${FILES[@]}"; do
  sum="${f%% *}"; url="${f#* }"; file="$D/downloads/${url##*/}"
  if ! echo "$sum  $file" | sha256sum -c --status 2>/dev/null; then
    curl -fsSL --retry 5 --retry-delay 10 -o "$file" "$url"
    echo "$sum  $file" | sha256sum -c --status || { echo "${url##*/} checksum mismatch"; exit 1; }
  fi
  case "$file" in
    *.deb) dpkg-deb -x "$file" "$D/root" ;;
    *.whl) python3 -I -m zipfile -e "$file" "$D/python" ;;
  esac
done
cp "$D/root/usr/lib/shim/shimx64.efi.signed.latest" "$D/shimx64.efi"
cp "$D/root/usr/lib/shim/mmx64.efi" "$D/mmx64.efi"
cp "$D"/root/usr/lib/systemd/boot/efi/{systemd-bootx64.efi,linuxx64.efi.stub,addonx64.efi.stub} "$D/"
# Updates put this shim on every tablet, and a tablet with Secure Boot on can't start one that its firmware
# doesn't accept. The Surface Pro 3 and 4 only know Microsoft's 2011 certificate, not the 2023 one.
"$D/root/usr/bin/sbverify" --list "$D/shimx64.efi" 2>/dev/null | grep "issuer:.*Microsoft Corporation UEFI CA 2011" >/dev/null \
  || { echo "shim isn't signed with Microsoft's UEFI CA 2011: tablets with Secure Boot on couldn't start it"; exit 1; }
echo "$WANT" > "$D/complete"
