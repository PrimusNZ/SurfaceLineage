#!/system/bin/sh
# SurfaceLineage installer back end. Runs as root, started by init (surfacelineage-installer.rc)
# when the Install SurfaceLineage app sets surfacelineage.installer.request:
#   detect          (at boot) live system? -> surfacelineage.installer.live=1, installer app enabled
#                   and Updater app disabled (only an installed system can be updated)
#   list            write the internal drives that can be installed to, to $W/drives.txt
#   install:<disk>:<id>  install SurfaceLineage to /dev/block/<disk>, progress in $W/status.txt
#                   (tagged with <id>); surfacelineage.installer.running=1 while it runs
#   firmware:<on|off>  open the firmware settings at the next restart, or don't; the answer is in
#                   surfacelineage.installer.firmware (on, off, or failed)
# At the end of an install, surfacelineage.installer.secureboot says what the app can offer: on (Secure
# Boot is already on), ask (it's off, and a restart can open the firmware settings) or manual (it can't).
# The installed drive gets EFI (512 MB), misc, metadata, super (copied from the stick, but larger: the
# stick's only holds one copy of the system) and userdata filling the rest, plus bootfs_a and bootfs_b
# (before super), where over-the-air updates put new boot files. Android formats metadata and userdata on first start.
W=/data/surfacelineage-installer
# Android's shell only does 32-bit arithmetic: sizes in bytes go through awk (big()).
MIN_SECTORS=33554432   # 16 GiB in 512-byte sectors
ESP_MB=512; MISC_MB=4; META_MB=64; BOOTFS_MB=128
SUPER_MB=8192 # BOARD_SUPER_PARTITION_SIZE
EFI_GUID=8be4df61-93ca-11d2-aa0d-00e098032b8c

# (the expression is bracketed: Android's awk can't parse a bare "a <= b" after printf)
big() { awk "BEGIN { printf \"%.0f\", ($1) }"; }
note() { echo "$(date '+%H:%M:%S') $*" >> $W/install.log; log -t surfacelineage_installer "$*" 2>/dev/null; }

# Disk that the running system booted from (ueventd's by-name links point at it)
boot_disk() {
  local p
  p=$(readlink -f /dev/block/by-name/super) || return
  p=${p##*/}
  basename "$(readlink -f /sys/class/block/$p/..)"
}

# Partition device for <disk> <number>: sda1, nvme0n1p1, mmcblk0p1
part() { case $1 in *[0-9]) echo /dev/block/${1}p$2 ;; *) echo /dev/block/$1$2 ;; esac; }

is_usb() { readlink -f /sys/block/$1 | grep -q /usb; }

# Operating systems found on <disk>, e.g. "Windows", "Ubuntu", "Linux"; empty if none found
detect_os() {
  local d=$1 n code e found=""
  add() { case " $found " in *" $1 "*) ;; *) found="${found:+$found, }$1" ;; esac; }
  mkdir -p $W/probe
  # Android's sgdisk only takes long options; --android-dump prints "PART <n> <type> <guid> <name>"
  sgdisk --android-dump /dev/block/$d 2>/dev/null | awk '$1 == "PART" {print $2, $3}' > $W/parts.$d
  while read n code; do
    case "$code" in
      C12A7328-F81F-11D2-BA4B-00A0C93EC93B*)
        if mount -t vfat -o ro "$(part $d $n)" $W/probe 2>/dev/null; then
          for e in $W/probe/EFI/* $W/probe/efi/*; do
            [ -d "$e" ] || continue
            case "$(basename "$e" | tr 'A-Z' 'a-z')" in
              microsoft) add Windows ;;
              boot|tools|surfacelineage*) ;;
              ubuntu) add Ubuntu ;; debian) add Debian ;; fedora) add Fedora ;;
              opensuse*) add openSUSE ;; arch*) add "Arch Linux" ;; refind|systemd) ;;
              *) add "$(basename "$e")" ;;
            esac
          done
          [ -d $W/probe/surfacelineage ] && add SurfaceLineage
          umount $W/probe
        fi ;;
      EBD0A0A2-B9E5-4433-87C0-68B6B72699C7*) add Windows ;;
      0FC63DAF-8483-4772-8E79-3D69D8477DE4*) [ -z "$found" ] && add Linux ;;
    esac
  done < $W/parts.$d
  rm -f $W/parts.$d
  echo "$found"
}

do_list() {
  local bd s d sectors bytes model
  bd=$(boot_disk)
  : > $W/drives.tmp
  for s in /sys/block/*; do
    d=${s##*/}
    case $d in loop*|ram*|zram*|dm-*|sr*|mmcblk*boot*|mmcblk*rpmb) continue ;; esac
    [ "$d" = "$bd" ] && continue
    is_usb $d && continue
    [ "$(cat $s/removable 2>/dev/null)" = 1 ] && continue
    sectors=$(cat $s/size)
    [ "$(big "$sectors < $MIN_SECTORS")" = 1 ] && continue
    bytes=$(big "$sectors * 512")
    model=$(cat $s/device/model 2>/dev/null | sed 's/ *$//')
    echo "$d|$bytes|${model:-Internal drive}|$(detect_os $d)" >> $W/drives.tmp
  done
  mv $W/drives.tmp $W/drives.txt
  chmod 0644 $W/drives.txt
}

status() { # <state> <step> <percent> <message>; RUN_ID is the app's ID for this install
  printf 'id=%s\nstate=%s\nstep=%s\nsteps=%s\npercent=%s\nmessage=%s\nstarted=%s\nwork=%s\ntotal=%s\n' \
    "$RUN_ID" "$1" "$2" "$STEPS" "$3" "$4" "$STARTED" "$WORK" "$TOTAL" > $W/status.tmp
  chmod 0644 $W/status.tmp; mv $W/status.tmp $W/status.txt
}

# Progress in "work units" (1 unit = copying 1 MB of the system), weighted by how long each part
# takes on a Surface Pro 3 (USB 3 stick to SATA SSD): the system copy ran at about 50 MB/s, checking
# it took 1.45 times as long, the session copy (RAM to SSD) about 0.15 units per MB, and the
# partitioning, boot loader and boot list about 650 units together. The app divides the work left by
# the speed measured since STARTED to show the time left; percent follows the same units.
STARTED=0; WORK=0; TOTAL=0
# Steps shown as "Step X of Y": 8 when the session is kept (copying it is step 7), otherwise 7
STEPS=7
progress() { # <step> <work-done> <message>
  WORK=$2; local pct=0
  [ "$TOTAL" -gt 0 ] && pct=$((WORK * 100 / TOTAL))
  [ $pct -gt 99 ] && pct=99
  status running $1 $pct "$3"
}
fail() { note "FAILED: $*"; status error 0 0 "$*"; umount $W/src 2>/dev/null; umount $W/dst 2>/dev/null; exit 1; }

# EFI GUID string -> the 16 bytes as stored on disk, as lowercase hex
guid_hex() {
  echo "$1" | tr 'A-Z' 'a-z' | awk -F- '{
    a=$1; b=$2; c=$3
    printf "%s%s%s%s%s%s%s%s%s%s\n", substr(a,7,2), substr(a,5,2), substr(a,3,2), substr(a,1,2),
      substr(b,3,2), substr(b,1,2), substr(c,3,2), substr(c,1,2), $4, $5 }'
}
le() { printf "%0$(( $2 * 2 ))x" "$1" | awk -v n=$2 '{ for (i = n; i >= 1; i--) printf "%s", substr($0, i * 2 - 1, 2) }'; }
ucs2() { printf '%s' "$1" | od -An -tx1 -v | tr -d ' \n' | sed 's/../&00/g'; echo 0000; }
hexfile() { od -An -tx1 -v "$1" | tr -d ' \n'; }

# Make the copied boot entries start with user data on the drive instead of in RAM: they choose boot
# options inside the signed boot file by number (scripts/lineage-bootfs.sh)
fix_entries() {
  local E=$W/dst/loader/entries/surfacelineage-a
  rm -f $E-permissive.conf   # only for the stick
  sed -i 's/^options @6$/options @0/' $E.conf && grep -qx 'options @0' $E.conf &&
    sed -i 's/^options @7$/options @1/' $E-safe.conf && grep -qx 'options @1' $E-safe.conf &&
    sed -i 's/^options @8$/options @2/' $E-debug.conf && grep -qx 'options @2' $E-debug.conf &&
    sed -i 's/^default .*/default surfacelineage-a.conf/' $W/dst/loader/loader.conf
}

# Remove firmware boot entries that point at any of the given partition GUIDs (the wiped drive)
# Android doesn't mount the firmware variables; mount them for the boot list changes
efivars() {
  V=/sys/firmware/efi/efivars
  [ -d $V ] || return 1
  grep -q " $V " /proc/mounts || mount -t efivarfs efivarfs $V
  grep -q " $V " /proc/mounts
}

remove_boot_entries() { # <guid>...
  local V f h g num
  efivars || return 0
  V=/sys/firmware/efi/efivars
  [ -f "$V/BootOrder-$EFI_GUID" ] || return 0
  for g in "$@"; do echo "$(guid_hex $g)"; done > $W/oldguids
  [ -s $W/oldguids ] || return 0
  for f in $V/Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-$EFI_GUID; do
    [ -f "$f" ] || continue
    h=$(hexfile "$f")
    while read g; do
      case "$h" in *"$g"*)
        note "removing firmware boot entry ${f##*/}"
        chattr -i "$f" 2>/dev/null; rm -f "$f"
        num=$(echo "${f##*/Boot}" | cut -c1-4)
        echo "$num" >> $W/removed
        break ;;
      esac
    done < $W/oldguids
  done
}

# Make a firmware boot entry and set $num to its number. It isn't in the boot list yet.
new_boot_entry() { # <disk> <esp-guid> <file> <title>
  local V=/sys/firmware/efi/efivars start end count i n file filelen hd fp dp desc
  start=$(sgdisk --info=1 /dev/block/$1 | awk '/First sector/{print $3}')
  end=$(sgdisk --info=1 /dev/block/$1 | awk '/Last sector/{print $3}')
  count=$((end - start + 1))
  i=0; num=""
  while [ $i -lt 65535 ]; do
    n=$(printf '%04X' $i)
    [ -e "$V/Boot$n-$EFI_GUID" ] || { num=$n; break; }
    i=$((i + 1))
  done
  [ -n "$num" ] || return 1
  file=$(ucs2 "$3")
  filelen=$(( ${#file} / 2 + 4 ))
  hd="0401""2a00""$(le 1 4)$(le $start 8)$(le $count 8)$(guid_hex $2)0202"
  fp="0404$(le $filelen 2)$file"
  dp="$hd$fp""7fff0400"
  desc=$(ucs2 "$4")
  echo "07000000$(le 1 4)$(le $(( ${#dp} / 2 )) 2)$desc$dp" | xxd -r -p > $W/bootentry
  dd if=$W/bootentry of="$V/Boot$num-$EFI_GUID" bs=$(stat -c %s $W/bootentry) count=1 2>/dev/null
}

# Add SurfaceLineage to the firmware's boot list: first its boot loader, then the fallback copy of it. The
# boot control service looks for the fallback's title and folder (boot_control/LoaderVars.cpp, BootFiles.cpp).
add_boot_entries() { # <disk> <esp-guid>
  local V num main previous O order old e v new
  efivars || return 1
  V=/sys/firmware/efi/efivars
  new_boot_entry $1 $2 '\EFI\BOOT\BOOTX64.EFI' SurfaceLineage || return 1
  main=$num
  new_boot_entry $1 $2 '\EFI\surfacelineage-previous\shimx64.efi' 'SurfaceLineage (previous)' && previous=$num \
    || note "couldn't add a firmware boot entry for the fallback boot loader"
  # BootOrder: the new entries first, then the old order without the removed and new entries
  O="$V/BootOrder-$EFI_GUID"
  order=""
  if [ -f "$O" ]; then
    old=$(hexfile "$O" | cut -c9-)
    while [ -n "$old" ]; do
      e=$(echo "$old" | cut -c1-4); old=$(echo "$old" | cut -c5-)
      v=$(echo "$e" | awk '{ printf "%s%s", toupper(substr($0,3,2)), toupper(substr($0,1,2)) }')
      grep -qx "$v" $W/removed 2>/dev/null && continue
      [ "$v" = "$main" ] || [ "$v" = "$previous" ] && continue
      order="$order$e"
    done
    chattr -i "$O" 2>/dev/null
  fi
  new=$(echo $main $previous | awk '{ for (i = 1; i <= NF; i++) printf "%s%s", tolower(substr($i,3,2)), tolower(substr($i,1,2)) }')
  echo "07000000$new$order" | xxd -r -p > $W/bootorder
  dd if=$W/bootorder of="$O" bs=$(stat -c %s $W/bootorder) count=1 2>/dev/null
  note "firmware boot entries added and put first: Boot$main${previous:+, fallback Boot$previous}"
}

# First byte of a firmware variable's value, as a number (after its 4 bytes of attributes)
first_byte() {
  local h
  h=$(hexfile "$V/$1-$EFI_GUID" 2>/dev/null | cut -c9-10)
  [ -n "$h" ] && echo $((0x$h))
}

secure_boot_state() {
  local V=/sys/firmware/efi/efivars b
  efivars || { echo manual; return; }
  [ "$(first_byte SecureBoot)" = 1 ] && { echo on; return; }
  b=$(first_byte OsIndicationsSupported)
  [ $((${b:-0} & 1)) = 1 ] && echo ask || echo manual
}

# Bit 0 of OsIndications makes the firmware open its settings once at the next restart
open_firmware() { # <on|off>
  local V=/sys/firmware/efi/efivars f old b new
  efivars || return 1
  f="$V/OsIndications-$EFI_GUID"
  old=$(hexfile "$f" 2>/dev/null | cut -c9-24)
  [ ${#old} = 16 ] || old=0000000000000000
  b=$((0x$(echo $old | cut -c1-2)))
  [ "$1" = on ] && b=$((b | 1)) || b=$((b & 254))
  new=07000000$(printf %02x $b)$(echo $old | cut -c3-)
  [ -f "$f" ] && chattr -i "$f" 2>/dev/null
  echo $new | xxd -r -p > $W/osindications
  dd if=$W/osindications of="$f" bs=12 count=1 2>/dev/null
  [ "$(hexfile "$f" 2>/dev/null)" = $new ]
}

power_ok() { # asks Android: SELinux lets only the health service read the battery's files
  local s level
  for s in ac usb dock wireless; do
    [ "$(cmd battery get $s 2>/dev/null)" = true ] && return 0
  done
  level=$(cmd battery get level 2>/dev/null)
  case "$level" in ''|*[!0-9]*) return 1 ;; esac
  [ "$level" -ge 50 ]
}

# Copy the live session (the RAM drives holding /metadata and /data, see surface-live-ram.sh) to the
# new metadata and userdata partitions, so the installed system starts where the session left off.
# Both are frozen while they're copied, so nothing may write to /data or /metadata meanwhile (the
# log and status files are in /data: no note/status until they're thawed). The copy stays sealed by
# the metadata encryption layer; the installed system grows /data to the whole partition in the
# background on its first start (surfacelineage_grow_data).
LIVE_META=/dev/block/surfacelineage-live-metadata
LIVE_DATA=/dev/block/surfacelineage-live-userdata
copy_session() { # <disk>
  local d=$1 msz usz psz r
  if [ ! -b $LIVE_META ] || [ ! -b $LIVE_DATA ]; then
    note "no live session to copy (not running from RAM drives); the installed system starts fresh"
    return 0
  fi
  msz=$(blockdev --getsize64 $LIVE_META); usz=$(blockdev --getsize64 $LIVE_DATA)
  [ "$(big "$msz <= $(blockdev --getsize64 "$(part $d 3)")")" = 1 ] || fail "The session's settings don't fit the new metadata partition"
  psz=$(blockdev --getsize64 "$(part $d 5)")
  [ "$(big "$usz <= $psz")" = 1 ] || fail "This drive is too small to keep the session"
  note "copying the live session: metadata $msz bytes, user data $usz bytes"
  sync
  # While paused, nothing may write to /data or /metadata, including this script's own log and
  # status (they're in /data): progress goes to the kernel log only. A watchdog unpauses both if
  # the copy hasn't finished within 10 minutes, so the device can never be left stuck. /data is always unpaused first: a flush of /metadata can be waiting on /data.
  kmsg() { echo "surfacelineage_installer: $*" > /dev/kmsg; }
  wd_secs=600   # hard limit: 10 minutes
  rm -f /dev/surfacelineage-watchdog   # /dev is RAM: the watchdog's marker, never on /data
  ( sleep $wd_secs; echo fired > /dev/surfacelineage-watchdog
    kmsg "watchdog: unpausing /data and /metadata after $wd_secs s"
    toybox fsfreeze -u /data 2>/dev/null; toybox fsfreeze -u /metadata 2>/dev/null ) &
  wd=$!
  kmsg "pausing /metadata and /data for the session copy (watchdog $wd_secs s)"
  toybox fsfreeze -f /metadata || { kill $wd; fail "Couldn't pause /metadata to copy the session"; }
  if ! toybox fsfreeze -f /data; then toybox fsfreeze -u /metadata; kill $wd; fail "Couldn't pause /data to copy the session"; fi
  r=0
  dd if=$LIVE_META of="$(part $d 3)" bs=4M conv=fsync 2>/dev/null || r=1
  kmsg "metadata copied (r=$r)"
  [ $r = 0 ] && { dd if=$LIVE_DATA of="$(part $d 5)" bs=4M conv=fsync 2>/dev/null || r=2; }
  kmsg "user data copied (r=$r), unpausing"
  toybox fsfreeze -u /data; toybox fsfreeze -u /metadata
  kill $wd 2>/dev/null
  kmsg "unpaused"
  # If the watchdog had to unpause during the copy, the copy may not be consistent: don't use it
  [ -e /dev/surfacelineage-watchdog ] && { rm -f /dev/surfacelineage-watchdog; fail "Copying the session took too long"; }
  [ $r = 0 ] || fail "Copying the session failed"
  note "live session copied"
}

do_install() {
  d=$1; dev=/dev/block/$d
  # surfacelineage.installer.running=1 only while an install runs (the app shows progress while
  # it's set); cleared on success, on failure, and by any restart (properties don't persist)
  [ "$(getprop surfacelineage.installer.running)" = 1 ] && return 0
  rm -f $W/status.txt
  setprop surfacelineage.installer.running 1
  # (also never leave /data or /metadata frozen, whatever happens during the session copy)
  trap 'toybox fsfreeze -u /data 2>/dev/null; toybox fsfreeze -u /metadata 2>/dev/null; setprop surfacelineage.installer.running 0' EXIT
  : > $W/install.log; rm -f $W/removed
  STARTED=$(date +%s)
  status running 1 0 "Checking the drive"
  note "install to $d requested ($MODE)"
  do_list
  grep -q "^$d|" $W/drives.txt || fail "This drive can't be installed to"
  power_ok || fail "Connect the charger or charge the battery above 50%"
  grep -q "^$dev" /proc/mounts && fail "The drive is in use"
  src_super=/dev/block/by-name/super
  super_bytes=$(blockdev --getsize64 $src_super) || fail "Can't read the system from the USB stick"
  super_mb=$(big "int(($super_bytes + 1048575) / 1048576)")
  [ $super_mb -le $SUPER_MB ] || fail "The system on the USB stick is too large"
  bd=$(boot_disk)
  src_esp=$(part $bd 1)

  SETUP_W=600; COPY_W=$super_mb; CHECK_W=$((super_mb * 145 / 100)); SESSION_W=0; FINAL_W=50
  if [ "$MODE" = keep ] && [ -b $LIVE_DATA ]; then
    SESSION_W=$(( $(big "int($(blockdev --getsize64 $LIVE_DATA) / 1048576)") * 15 / 100 ))
  fi
  TOTAL=$((SETUP_W + COPY_W + CHECK_W + SESSION_W + FINAL_W))
  [ "$MODE" = keep ] && STEPS=8

  # Keeping the session: make sure it fits before anything is erased
  if [ "$MODE" = keep ] && [ -b $LIVE_DATA ]; then
    need=$(big "($ESP_MB + $MISC_MB + $META_MB + 2 * $BOOTFS_MB + $SUPER_MB + 2) * 1048576 + $(blockdev --getsize64 $LIVE_DATA)")
    [ "$(big "$need <= $(blockdev --getsize64 $dev)")" = 1 ] || fail "This drive is too small to keep the session"
  fi

  progress 2 100 "Removing the old partitions"
  old=$(sgdisk --android-dump $dev 2>/dev/null | awk '$1 == "PART" {print $4}')
  remove_boot_entries $old
  sgdisk --zap-all $dev >> $W/install.log 2>&1
  esp_guid=$(cat /proc/sys/kernel/random/uuid)
  sgdisk --new=1:1M:+${ESP_MB}M --typecode=1:EF00 --change-name=1:EFI --partition-guid=1:$esp_guid \
         --new=2:0:+${MISC_MB}M --typecode=2:8300 --change-name=2:misc \
         --new=3:0:+${META_MB}M --typecode=3:8300 --change-name=3:metadata \
         --new=6:0:+${BOOTFS_MB}M --typecode=6:8300 --change-name=6:bootfs_a \
         --new=7:0:+${BOOTFS_MB}M --typecode=7:8300 --change-name=7:bootfs_b \
         --new=4:0:+${SUPER_MB}M --typecode=4:8300 --change-name=4:super \
         --new=5:0:0 --typecode=5:8300 --change-name=5:userdata $dev >> $W/install.log 2>&1 \
    || fail "Partitioning failed"
  blockdev --rereadpt $dev; sleep 2
  for n in 1 2 3 4 5 6 7; do
    i=0; while [ ! -b "$(part $d $n)" ] && [ $i -lt 20 ]; do sleep 1; i=$((i + 1)); done
    [ -b "$(part $d $n)" ] || fail "The new partitions didn't appear"
  done

  progress 3 300 "Installing the boot loader"
  newfs_msdos -F 32 -c 8 -L SLBOOT "$(part $d 1)" >> $W/install.log 2>&1 || fail "Formatting the boot partition failed"
  mkdir -p $W/src $W/dst
  mount -t vfat -o ro $src_esp $W/src || fail "Can't read the USB stick's boot partition"
  mount -t vfat "$(part $d 1)" $W/dst || fail "Can't open the new boot partition"
  cp -r $W/src/EFI $W/src/loader $W/src/surfacelineage $W/src/surfacelineage.cer $W/dst/ || fail "Copying the boot loader failed"
  fix_entries || fail "Setting up the boot entries failed"
  # A fallback copy of the boot loader, for when the firmware can't start the first one
  mkdir -p $W/dst/EFI/surfacelineage-previous
  for f in BOOTX64.EFI:shimx64.efi mmx64.efi:mmx64.efi grubx64.efi:grubx64.efi; do
    cp $W/dst/EFI/BOOT/${f%:*} $W/dst/EFI/surfacelineage-previous/${f#*:} &&
      cmp $W/src/EFI/BOOT/${f%:*} $W/dst/EFI/surfacelineage-previous/${f#*:} \
      || fail "Copying the fallback boot loader failed"
  done
  sync; umount $W/src; umount $W/dst

  progress 4 550 "Preparing the data partitions"
  for n in 2 3 5 6 7; do dd if=/dev/zero of="$(part $d $n)" bs=1M count=4 2>/dev/null; done

  dst_super=$(part $d 4)
  chunk=64; total=$super_mb; done_mb=0
  while [ $done_mb -lt $total ]; do
    [ $((total - done_mb)) -lt $chunk ] && chunk=$((total - done_mb))
    dd if=$src_super of=$dst_super bs=1M skip=$done_mb seek=$done_mb count=$chunk conv=notrunc 2>/dev/null \
      || fail "Copying the system failed"
    done_mb=$((done_mb + chunk))
    progress 5 $((SETUP_W + done_mb)) "Copying the system ($done_mb of $total MB)"
  done
  sync

  # Check the copy piece by piece, so the progress (and the app's time estimate) keeps moving: it
  # takes about as long as the copy itself. The percentages follow how long each step takes.
  chunk=64; done_mb=0
  while [ $done_mb -lt $total ]; do
    [ $((total - done_mb)) -lt $chunk ] && chunk=$((total - done_mb))
    a=$(dd if=$src_super bs=1M skip=$done_mb count=$chunk 2>/dev/null | sha256sum | cut -c1-64)
    b=$(dd if=$dst_super bs=1M skip=$done_mb count=$chunk 2>/dev/null | sha256sum | cut -c1-64)
    [ "$a" = "$b" ] || fail "The copied system doesn't match the USB stick"
    done_mb=$((done_mb + chunk))
    progress 6 $((SETUP_W + COPY_W + done_mb * 145 / 100)) "Checking the copy ($done_mb of $total MB)"
  done

  if [ "$MODE" = keep ]; then
    progress 7 $((SETUP_W + COPY_W + CHECK_W)) "Copying your apps and settings. The screen may freeze for up to a minute; this is normal."
    copy_session $d
  fi

  progress $STEPS $((TOTAL - FINAL_W)) "Adding SurfaceLineage to the firmware boot list"
  add_boot_entries $d $esp_guid || note "couldn't add a firmware boot entry; the firmware's own fallback will be used"

  setprop surfacelineage.installer.secureboot "$(secure_boot_state)"
  WORK=$TOTAL; status done $STEPS 100 "SurfaceLineage is installed"
  note "install finished"
}

do_detect() {
  bd=$(boot_disk)
  if [ -n "$bd" ] && is_usb $bd; then
    setprop surfacelineage.installer.live 1
    pm enable org.surfacelineage.installer >/dev/null 2>&1
    pm disable org.lineageos.updater >/dev/null 2>&1
  else
    setprop surfacelineage.installer.live 0
    pm disable org.surfacelineage.installer >/dev/null 2>&1
    pm enable org.lineageos.updater >/dev/null 2>&1
  fi
}

mkdir -p $W; chmod 0755 $W
req=$(getprop surfacelineage.installer.request)
setprop surfacelineage.installer.request ""
case "$req" in
  detect) do_detect ;;
  list) do_list; setprop surfacelineage.installer.listed "$(date +%s)" ;;
  firmware:on|firmware:off)
    if open_firmware ${req#firmware:}; then setprop surfacelineage.installer.firmware ${req#firmware:}
    else setprop surfacelineage.installer.firmware failed; fi ;;
  install:*)   # install:<disk>:<run-id>[:keep|:fresh]
    r=${req#install:}; disk=${r%%:*}; r=${r#*:}; RUN_ID=${r%%:*}
    case "$r" in *:keep) MODE=keep ;; *) MODE=fresh ;; esac
    do_install "$disk" ;;
esac
