# SurfaceLineage bring-up: save the kernel log, logcat and device state to /metadata/bootlog
# (/metadata is ext4 and unencrypted: readable from another computer). Every 30 s for the first
# 5 minutes, then every 2 minutes for as long as the system runs (latest snapshot only).
L=/metadata/bootlog
mkdir -p $L
n=$(cat $L/boot_count 2>/dev/null || echo 0); n=$((n + 1)); echo $n > $L/boot_count
snap() {
  dmesg > $L/dmesg.txt
  logcat -d -b all -v threadtime > $L/logcat.txt
  getprop > $L/props.txt
  ps -A > $L/ps.txt
  ls -l /dev/dri /dev/input /dev/snd /sys/class/drm > $L/dev.txt 2>&1
  { cat /proc/cmdline; echo; cat /proc/asound/cards; echo; ip -d link; echo; ip addr;
    echo; cat /sys/class/rfkill/*/name /sys/class/rfkill/*/soft /sys/class/rfkill/*/hard; } > $L/state.txt 2>&1
  dumpsys wifi > $L/dumpsys-wifi.txt 2>&1
  dumpsys media.audio_flinger > $L/dumpsys-audio.txt 2>&1
  date > $L/last_snapshot.txt
  sync
}
i=0
while true; do
  if [ $i -lt 10 ]; then sleep 30; else sleep 120; fi
  i=$((i + 1))
  snap
done
