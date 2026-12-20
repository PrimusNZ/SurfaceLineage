# SurfaceLineage bring-up: save the kernel log and logcat to /metadata/bootlog every 30 s for the
# first 5 minutes (/metadata is ext4 and unencrypted: readable from another computer).
L=/metadata/bootlog
mkdir -p $L
n=$(cat $L/boot_count 2>/dev/null || echo 0); n=$((n + 1)); echo $n > $L/boot_count
for i in 1 2 3 4 5 6 7 8 9 10; do
  sleep 30
  dmesg > $L/dmesg.txt
  logcat -d -b all -v threadtime > $L/logcat.txt
  getprop > $L/props.txt
  ps -A > $L/ps.txt
  ls -l /dev/dri /dev/input /sys/class/drm > $L/dev.txt 2>&1
  cat /proc/cmdline > $L/cmdline.txt
  sync
done
