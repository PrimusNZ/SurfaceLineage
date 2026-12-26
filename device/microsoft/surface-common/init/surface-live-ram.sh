#!/system/bin/sh
# Running from the USB stick (fstab.surface_live): make the compressed RAM drives that hold /metadata
# and /data, so nothing is written to the stick. Run by init before the partitions are mounted.
# Sizes follow the RAM: user data may hold up to the RAM size (it's compressed, typically 2-3x), but
# never uses more than 60% of the RAM; metadata is 64 MB like the partition it's copied to on install.
# (vendor's own copies of the tools: SELinux doesn't let vendor scripts run the system's)
export PATH=/vendor/bin
mem_kb=$(awk '$1 == "MemTotal:" {print $2}' /proc/meminfo)
make_drive() { # <name> <size> [memory limit]
  local id i
  id=$(cat /sys/class/zram-control/hot_add) || return 1
  echo lz4 > /sys/block/zram$id/comp_algorithm 2>/dev/null
  echo $2 > /sys/block/zram$id/disksize || return 1
  [ -n "$3" ] && echo $3 > /sys/block/zram$id/mem_limit
  i=0; while [ ! -b /dev/block/zram$id ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  ln -sf /dev/block/zram$id /dev/block/surfacelineage-live-$1
  echo "surfacelineage: live $1 on zram$id ($2${3:+, at most $3 of RAM})" > /dev/kmsg
}
make_drive metadata 64M
make_drive userdata ${mem_kb}K $((mem_kb * 6 / 10))K
