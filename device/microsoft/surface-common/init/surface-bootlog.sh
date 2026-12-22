# SurfaceLineage bring-up: save the kernel log, logcat and device state to /metadata/bootlog
# (/metadata is ext4 and unencrypted: readable from another computer). Every 30 s for the first
# 5 minutes, then every 2 minutes for as long as the system runs (latest snapshot per boot).
# One folder per boot (boot-N), the last 5 kept.
# init restarts this service if it exits; a restart continues in the same boot folder.
B=/metadata/bootlog
mkdir -p $B
n=$(getprop debug.surfacelineage.bootlog.boot)
if [ -z "$n" ]; then
  n=$(cat $B/boot_count 2>/dev/null || echo 0); n=$((n + 1)); echo $n > $B/boot_count
  setprop debug.surfacelineage.bootlog.boot $n
  L=$B/boot-$n
  mkdir -p $L
  rm -rf $B/boot-$((n - 5))
else
  L=$B/boot-$n
  mkdir -p $L
  echo "$(date) logger restarted (uptime $(cut -d' ' -f1 /proc/uptime))" >> $L/restarts.txt
fi
# Stream every log buffer (incl. kernel) to the stick from the start, so nothing is lost when
# logd's small (256 KiB) ring buffers wrap. 4 x 2 MiB per boot; only the current and previous
# boot keep their stream (/metadata is 64 MiB).
rm -f $B/boot-$((n - 2))/logcat-stream*
logcat -b all -v threadtime -f $L/logcat-stream.txt -r 2048 -n 4 &
snap() {
  dmesg > $L/dmesg.txt
  logcat -d -b all -v threadtime > $L/logcat.txt
  getprop > $L/props.txt
  ps -A > $L/ps.txt
  ls -l /dev/dri /dev/input /dev/snd /dev/dma_heap /dev/video* /sys/class/drm /sys/class/net /sys/class/bluetooth > $L/dev.txt 2>&1
  { for v in /sys/class/video4linux/*; do echo "$v: $(cat $v/name) index=$(cat $v/index 2>/dev/null)"; done
    ls -lZ /dev/video* ; echo; dumpsys media.camera; } > $L/camera.txt 2>&1
  { service list | grep -iE 'supplicant|wifi|camera'; echo; ls -lZ /data/vendor/wifi/wpa /data/vendor/wifi/wpa/sockets;
    echo; cat /proc/$(pidof wpa_supplicant)/status 2>/dev/null | head -8; logcat -g; } > $L/services.txt 2>&1
  { cat /proc/cmdline; echo; cat /proc/asound/cards; echo; ip -d link; echo; ip addr;
    echo; cat /sys/class/rfkill/*/name /sys/class/rfkill/*/soft /sys/class/rfkill/*/hard; } > $L/state.txt 2>&1
  dumpsys wifi > $L/dumpsys-wifi.txt 2>&1
  dumpsys media.audio_flinger > $L/dumpsys-audio.txt 2>&1
  { for c in /proc/asound/card*/codec#*; do echo "== $c"; cat $c; done
    for n in 0 1 2; do [ -e /dev/snd/controlC$n ] && { echo "== tinymix -D $n"; tinymix -D $n; }; done; } > $L/audio-mixer.txt 2>&1
  dumpsys bluetooth_manager > $L/dumpsys-bt.txt 2>&1
  date > $L/last_snapshot.txt
  echo "$(date) uptime=$(cut -d' ' -f1 /proc/uptime) cycle=$i" >> $L/heartbeat.txt
  sync
}
# Bring-up: verbose Wi-Fi logging (framework + wpa_supplicant debug level follows it),
# as soon as the Wi-Fi service exists (before the setup wizard), and again after boot completes
( for i in $(seq 1 120); do service check wifi 2>/dev/null | grep -q ': found' && break; sleep 1; done
  cmd wifi set-verbose-logging enabled -l 1
  while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 5; done
  cmd wifi set-verbose-logging enabled -l 1 ) &
i=0
while true; do
  if [ $i -lt 10 ]; then sleep 30; else sleep 120; fi
  i=$((i + 1))
  snap
  # keep the first minutes of logcat: later snapshots overwrite logcat.txt once the buffers wrap
  [ $i -le 4 ] && cp $L/logcat.txt $L/logcat-early-$i.txt
done
