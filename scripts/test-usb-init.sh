#!/bin/sh
# /init of the SurfaceLineage kernel test stick (busybox sh).
# Loads every vendor module, exercises the Surface hardware, writes a report to the stick
# (its own FAT partition, found by the test files on it), then powers off. Never mounts or writes internal disks.
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
mount -t proc proc /proc
mount -t sysfs sys /sys
/bin/setup-dev
mount -t tmpfs tmpfs /tmp
mount -t tmpfs tmpfs /run
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null
R=/tmp/report
mkdir -p $R
exec > $R/init.log 2>&1
set -x

sec() { echo; echo "===== $* ====="; }
run() { echo "\$ $*"; "$@" 2>&1; echo "[rc=$?]"; }

# 1. Vendor modules
/bin/load-vendor-modules $R/modules.txt
sleep 3
mdev -s

# 2. Find the stick: a partition on a USB disk holding this test's own files
USB=""
mkdir -p /mnt/probe
for i in $(seq 1 30); do
  mdev -s
  for p in /sys/class/block/*; do
    [ -e "$p/partition" ] || continue
    readlink -f "$p" | grep -q /usb || continue
    d=/dev/$(basename "$p")
    if mount -t vfat -o ro "$d" /mnt/probe 2>/dev/null; then
      [ -e /mnt/probe/surfacelineage/bzImage ] && [ -e /mnt/probe/README.txt ] && USB="$d"
      umount /mnt/probe
    fi
    [ -n "$USB" ] && break
  done
  [ -n "$USB" ] && break
  sleep 1
done

# 3. Report
{
sec "system"
run uname -a
run cat /proc/cmdline
run dmidecode -t system -t bios
run cat /proc/cpuinfo
run cat /proc/meminfo
sec "modules"
cat $R/modules.txt
run cat /proc/modules
sec "pci / usb"
run lspci -nnk
run lsusb
run lsusb -t
sec "graphics: drm"
for c in /sys/class/drm/card*-*; do
  [ -e "$c/status" ] || continue
  echo "$(basename $c): status=$(cat $c/status) enabled=$(cat $c/enabled 2>/dev/null) modes=$(tr '\n' ' ' < $c/modes)"
done
run ls -l /sys/class/drm /dev/dri
run modetest -M i915 -c
sec "power supply"
for p in /sys/class/power_supply/*; do echo "--- $p"; cat $p/uevent; done
sec "input devices"
run cat /proc/bus/input/devices
sec "sensors (iio)"
for d in /sys/bus/iio/devices/iio:device*; do
  [ -e "$d/name" ] || continue
  echo "--- $(basename $d): $(cat $d/name)"
  for f in $d/in_*_raw $d/in_*_input $d/in_*_scale; do [ -e "$f" ] && echo "$(basename $f)=$(cat $f 2>&1)"; done
done
sec "rfkill"
run rfkill list
sec "network"
run ip link
WL="$(ls /sys/class/net | grep -E '^(wlan|mlan|wlp)' | head -1)"
if [ -n "$WL" ]; then
  run ip link set "$WL" up
  sleep 2
  run iw dev
  run iw phy
  echo "\$ iw dev $WL scan (SSID / signal / freq)"
  iw dev "$WL" scan 2>&1 | grep -E '^BSS|SSID:|signal:|freq:' | head -120
else
  echo "no wireless interface"
fi
sec "bluetooth"
run btmgmt info
run btmgmt le on
run btmgmt power on
run btmgmt info
run timeout 15 btmgmt find
sec "audio"
run cat /proc/asound/cards
run aplay -l
# Internal speakers/headphones: the PCH card (the other HDA card is HDMI/DP)
PCH="$(sed -n 's/^ *\([0-9]*\) \[PCH *\].*/\1/p' /proc/asound/cards | head -1)"
echo "PCH card: ${PCH:-none}"
if [ -n "$PCH" ]; then
  for c in Master Speaker Headphone PCM; do amixer -c "$PCH" -q sset "$c" 80% unmute 2>/dev/null; done
  run amixer -c "$PCH" scontents
fi
} > $R/report.txt 2>&1

# 4. Interactive part: test pattern on the internal panel + touch/pen capture + test tone
{
sec "display test pattern"
EDP="$(modetest -M i915 -c 2>/dev/null | awk '$3=="connected" && $4 ~ /^eDP/ {print $1; exit}')"
MODE="$(modetest -M i915 -c 2>/dev/null | awk -v id="$EDP" '$1==id {f=1; next} f && /#0 / {print $2; exit}')"
echo "eDP connector=$EDP mode=$MODE"
if [ -n "$EDP" ] && [ -n "$MODE" ]; then
  (sleep 30 | modetest -M i915 -s "$EDP:$MODE" > $R/modetest.txt 2>&1) &
  MT=$!
fi
sleep 2
sec "i2c / hid devices"
run ls /sys/bus/i2c/devices
for d in /sys/bus/i2c/devices/*; do [ -e "$d/name" ] && echo "$(basename $d): $(cat $d/name) driver=$(basename "$(readlink $d/driver)" 2>/dev/null)"; done
run ls /sys/bus/hid/devices
sec "input device properties (for Android touchscreen classification)"
# Android treats a device as a touchscreen when it reports INPUT_PROP_DIRECT (properties bit 1)
# plus ABS_MT_POSITION_X/Y; without DIRECT it becomes a pointer/touchpad unless an .idc overrides it.
for i in /sys/class/input/input*; do
  [ -e "$i/name" ] || continue
  echo "--- $(basename $i): $(cat $i/name)"
  echo "    id: bus=$(cat $i/id/bustype) vendor=$(cat $i/id/vendor) product=$(cat $i/id/product) version=$(cat $i/id/version)"
  echo "    driver: $(basename "$(readlink -f $i/device/driver)" 2>/dev/null)  phys: $(cat $i/phys 2>/dev/null)"
  echo "    properties=$(cat $i/properties) ev=$(cat $i/capabilities/ev) abs=$(cat $i/capabilities/abs) key=$(cat $i/capabilities/key | cut -c1-60)"
  ls -d $i/event* 2>/dev/null | sed 's/^/    /'
done
for e in /dev/input/event*; do
  n="$(cat /sys/class/input/$(basename $e)/device/name 2>/dev/null)"
  case "$n" in *[Nn][Tt][Rr][Gg]*|*[Nn]-[Tt]rig*|*1B96*|*Touch*|*Pen*)
    echo "--- evtest capabilities: $e ($n)"; timeout 2 evtest $e < /dev/null 2>&1 | sed -n '1,80p' | grep -v '^Testing';;
  esac
done
sec "touch / pen events (20 s)"
for ev in /sys/class/input/event*; do
  n="$(cat $ev/device/name 2>/dev/null)"
  case "$n" in *[Nn]-[Tt]rig*|*NTRG*|*Touch*|*Pen*|*Stylus*|*Digitizer*|*1B96*)
    e=/dev/input/$(basename $ev)
    (timeout 20 evtest $e > $R/evtest-$(basename $ev).txt 2>&1) &
    echo "capturing $e ($n)";;
  esac
done
sleep 4
sec "test tone"
[ -n "$PCH" ] && run timeout 8 speaker-test -D plughw:$PCH,0 -c 2 -t sine -f 440 -l 1
sleep 18
for f in $R/evtest-*.txt; do [ -e "$f" ] && echo "$(basename $f): $(grep -c '^Event:' $f) events"; done
[ -n "$MT" ] && wait $MT
cat $R/modetest.txt 2>/dev/null | head -20
} >> $R/report.txt 2>&1

sec "dmesg" >> $R/report.txt
dmesg > $R/dmesg.txt
grep -E 'Unknown symbol|disagrees about version|Oops|BUG:|WARNING:|Call Trace|firmware|i915|mwifiex|btmrvl|Bluetooth|surface|hid-ntrig|snd_hda' $R/dmesg.txt >> $R/report.txt

# 5. Save to the stick and power off
set +x
echo "stick: ${USB:-NOT FOUND}"
# Mirror the log to the serial port (QEMU, or a serial adapter)
[ -c /dev/ttyS0 ] && { cat $R/init.log; tail -5 $R/modules.txt; } > /dev/ttyS0 2>/dev/null
if [ -n "$USB" ]; then
  mkdir -p /mnt/usb
  if mount -t vfat "$USB" /mnt/usb; then
    n=1; while [ -e /mnt/usb/reports/$n ]; do n=$((n + 1)); done
    mkdir -p /mnt/usb/reports/$n
    cp $R/* /mnt/usb/reports/$n/
    sync
    umount /mnt/usb
  fi
fi
sync
poweroff -f
