#!/system/bin/sh
# An install that kept the live session copied a RAM-sized /data to the internal drive. Grow it to
# fill the whole partition (online; does nothing when it already does).
[ "$(getprop ro.boot.fstab_suffix)" = surface_live ] && exit 0
dev=$(awk '$2 == "/data" {print $1; exit}' /proc/mounts)
[ -b "$dev" ] || exit 0
resize2fs "$dev" > /dev/kmsg 2>&1
