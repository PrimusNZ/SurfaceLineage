# SurfaceLineage bring-up: save the kernel log, logcat and device state of each start. Every 30 s for
# the first 5 minutes, then every 2 minutes for the first hour (latest snapshot per start). After that
# only the logcat stream continues, to keep writes to the drive low.
# - Installed system: full logs in /data/surfacelineage-bootlog (boot-N, the last 4 starts). Android
#   undoes the changes to /data after an update that doesn't start, and /data may not be reached at
#   all, so a short log of the current and the previous start is also in /metadata/bootlog (start-N, at
#   most about 1.5 MiB each, until Android has started). /metadata is ext4 and unencrypted: readable
#   from another computer. It is small and Android needs it for updates, so keep little there.
# - USB stick: everything is in RAM, so the full logs go to the stick's own metadata partition (boot-N:
#   the last 4 starts and the stick's first, as far as they fit).
# Bluetooth logs in detail (verbose stack log and the HCI snoop log), from the second start on: the
# settings are saved properties, read when Bluetooth starts.
# init restarts this service if it exits; a restart continues in the same folder.
M=/metadata/bootlog   # the start counter, and the short logs
LIVE=
if [ "$(getprop ro.boot.fstab_suffix)" = surface_live ]; then
  LIVE=1
  # The only thing written to the stick, and only with development defaults
  S=/mnt/surfacelineage-stick
  mkdir -p $S
  if ! grep -q " $S " /proc/mounts; then
    mount -t ext4 -o noatime /dev/block/by-name/metadata $S 2>/dev/null \
      || { mke2fs -t ext4 -q /dev/block/by-name/metadata && mount -t ext4 -o noatime /dev/block/by-name/metadata $S; }
  fi
  M=$S/bootlog
fi
mkdir -p $M
N=$(getprop debug.surfacelineage.bootlog.boot)
if [ -z "$N" ]; then
  # Make room first: the new folder and the counter need it
  [ -n "$LIVE" ] || rm -rf $M/boot-*
  N=$(cat $M/boot_count 2>/dev/null || echo 0); N=$((N + 1)); echo $N > $M/boot_count
  setprop debug.surfacelineage.bootlog.boot $N
fi
EARLY=
if [ -z "$LIVE" ]; then
  E=$M/start-$N
  for d in $M/start-*; do
    case "$d" in "$E"|$M/start-$((N - 1))) ;; *) rm -rf "$d" ;; esac
  done
  if [ "$(getprop sys.boot_completed)" != 1 ]; then
    mkdir -p $E
    logcat -b all -v threadtime -f $E/logcat.txt -r 512 -n 1 &
    EARLY=$!
  fi
  # Until /data is ready (surface-bootlog.rc), the kernel log too, for at most 5 minutes
  t=0
  while [ "$(getprop debug.surfacelineage.bootlog.data)" != 1 ]; do
    if [ $t -lt 150 ]; then
      t=$((t + 1))
      dmesg | tail -c 524288 > $E/dmesg.txt; sync
    elif [ -n "$EARLY" ]; then
      kill $EARLY; EARLY=
    fi
    sleep 2
  done
  B=/data/surfacelineage-bootlog
  MAX_MB=150
else
  B=$M
  MAX_MB=28   # of about 52 MiB: the current start can add up to about 20
fi
early() { # the short log ends when Android has started
  [ -n "$EARLY" ] || return
  dmesg | tail -c 524288 > $E/dmesg.txt
  [ "$(getprop sys.boot_completed)" = 1 ] && { kill $EARLY; EARLY=; }
}
L=$B/boot-$N
# Delete the oldest starts that are too old or don't fit, but not the stick's first
trim() {
  local d k
  for d in $(ls -d $B/boot-[0-9]* 2>/dev/null | sort -t- -k3 -n); do
    k=${d##*-}
    [ $k = $N ] && continue
    [ -n "$LIVE" ] && [ $k = 1 ] && continue
    if [ $k -le $((N - 4)) ] || [ $k -gt $N ] || [ "$(du -sm $B | cut -f1)" -gt $MAX_MB ]; then rm -rf $d; fi
  done
}
mkdir -p $B
trim
[ -d $L ] && echo "$(date) logger restarted (uptime $(cut -d' ' -f1 /proc/uptime))" >> $L/restarts.txt
mkdir -p $L
# Detailed Bluetooth logging (takes effect when Bluetooth next starts, i.e. the next boot)
setprop persist.bluetooth.btsnooplogmode full
setprop persist.log.tag.bluetooth VERBOSE
setprop log.tag.bluetooth VERBOSE
# Stream every log buffer (incl. kernel) from the start, so nothing is lost when logd's small
# (256 KiB) ring buffers wrap. 4 x 1.5 MiB per start; only the first, the previous and the current
# start keep their stream.
[ $((N - 2)) -gt 1 ] && rm -f $B/boot-$((N - 2))/logcat-stream*
stream() { logcat -b all -v threadtime -f $L/logcat-stream.txt -r 1536 -n 4 & STREAM=$!; }
stream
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
  # Bluetooth HCI snoop log (open in Wireshark), copied while it is 3 MiB or smaller
  S=/data/misc/bluetooth/logs/btsnoop_hci.log
  if [ -f $S ]; then
    sz=$(stat -c %s $S)
    if [ $sz -le 3145728 ]; then cp $S $L/btsnoop_hci.log; else echo "$(date) snoop log $sz bytes, not copied" > $L/btsnoop-size.txt; fi
  fi
  date > $L/last_snapshot.txt
  echo "$(date) uptime=$(cut -d' ' -f1 /proc/uptime) cycle=$i" >> $L/heartbeat.txt
  sync
}
i=0
while [ "$(cut -d. -f1 /proc/uptime)" -lt 3600 ]; do
  if [ $i -lt 10 ]; then sleep 30; else sleep 120; fi
  i=$((i + 1))
  early
  snap
  # keep the first minutes of logcat: later snapshots overwrite logcat.txt once the buffers wrap
  [ $i -le 4 ] && cp $L/logcat.txt $L/logcat-early-$i.txt
done
[ -n "$EARLY" ] && kill $EARLY
# Don't exit, or init would start the logger again
while true; do
  wait $STREAM
  sleep 60
  stream
done
