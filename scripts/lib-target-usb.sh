# Shared check for the one approved USB stick (config/target-usb.conf). Sourced by the usb-* scripts.
# Sets DEV (resolved whole disk) after verifying the by-id link, USB, removable, serial and size.
# shellcheck source=config/target-usb.conf
source "$(dirname "${BASH_SOURCE[0]}")/../config/target-usb.conf"
die() { echo "REFUSED: $*" >&2; exit 1; }
check_target_usb() {
  [ -L "$TARGET_BY_ID" ] || die "approved stick not present ($TARGET_BY_ID missing)"
  DEV="$(readlink -f "$TARGET_BY_ID")"
  local name; name="$(basename "$DEV")"
  [ -b "$DEV" ] && [ -e "/sys/block/$name" ] || die "$TARGET_BY_ID does not resolve to a whole disk ($DEV)"
  [ "$(lsblk -dno TRAN "$DEV" | tr -d ' ')" = usb ] || die "$DEV is not a USB disk"
  [ "$(cat "/sys/block/$name/removable")" = 1 ] || die "$DEV is not removable"
  [ "$(udevadm info --query=property --name="$DEV" | sed -n 's/^ID_SERIAL_SHORT=//p')" = "$TARGET_SERIAL" ] || die "$DEV serial does not match"
  [ "$(lsblk -bdno SIZE "$DEV" | tr -d ' ')" = "$TARGET_SIZE_BYTES" ] || die "$DEV size does not match"
}
# Partition of the approved stick by GPT name, addressed through its by-id path (…-partN)
target_part() { # <gpt-name>
  local n; n="$(sfdisk -l -o Device,Name "$TARGET_BY_ID" 2>/dev/null | awk -v want="$1" '$2==want {print $1}' | grep -o '[0-9]*$')"
  [ -n "$n" ] || die "partition '$1' not found on the approved stick"
  echo "${TARGET_BY_ID}-part$n"
}
