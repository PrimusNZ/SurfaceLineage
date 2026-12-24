#!/system/bin/sh
# DEVELOPMENT DEFAULTS - remove before release (see surfacelineage-dev.rc).
# KernelSU: "su" is handed to KernelSU's helper /data/adb/ksud, which is normally only installed
# the first time the KernelSU app is opened. Install it now from the copy inside the app package
# (what the app runs itself), so adb shell root works from the first boot.
if [ ! -e /data/adb/ksud ] && [ -f /product/etc/surfacelineage/KernelSU.apk ]; then
  T=/data/adb/ksud.surfacelineage
  if unzip -p /product/etc/surfacelineage/KernelSU.apk lib/x86_64/libksud.so > $T && [ -s $T ]; then
    chmod 0755 $T && $T install 2>&1 | log -t surfacelineage_dev
    [ -e /data/adb/ksud ] && log -t surfacelineage_dev "KernelSU helper installed"
  fi
  rm -f $T
fi

# The setup wizard and Wi-Fi setup can turn adb off again, so wait until setup is finished
# (up to 30 minutes), then switch Developer options and adb debugging on.
for i in $(seq 1 360); do
  [ "$(settings get secure user_setup_complete)" = 1 ] && break
  sleep 5
done
sleep 10
settings put global development_settings_enabled 1
settings put global adb_enabled 1
log -t surfacelineage_dev "Developer options and adb debugging turned on"
# From now on, init switches adb back on whenever it stops (surfacelineage-dev.rc)
setprop surfacelineage.dev.ready 1

# KernelSU: list Shell (uid 2000) as granted root in KernelSU's saved list, so the KernelSU app
# shows it. (Root already works through the kernel option kernelsu.allow_shell=1.) The list file
# is read when KernelSU starts, so this shows from the next boot. Format: 8-byte header (magic
# 0x7f4b5355, version 4), then one 784-byte app profile per app (KernelSU uapi/app_profile.h).
# The Shell entry was saved from a real KernelSU grant. Skipped if the format doesn't match.
# On a fresh stick the list is written on the first boot and KernelSU loads it on the second.
F=/data/adb/ksu/.allowlist
H=/product/etc/surfacelineage/ksu-allowlist-header-v4.bin
E=/product/etc/surfacelineage/ksu-shell-entry-v4.bin
# On a freshly written stick KernelSU's folder doesn't exist yet; create it the way ksud does
# (plain mkdir as root, 0755; it takes /data/adb's SELinux label). ksud doesn't treat an existing
# folder as "already set up", so this doesn't change its first run.
[ -d /data/adb ] && mkdir -p -m 0755 /data/adb/ksu
if [ -d /data/adb/ksu ]; then
  if [ ! -s $F ]; then
    cat $H $E > $F && chmod 644 $F && log -t surfacelineage_dev "KernelSU list created with Shell"
  elif [ "$(head -c 8 $F | od -An -tx1)" != "$(od -An -tx1 $H)" ]; then
    log -t surfacelineage_dev "KernelSU list format is not version 4; Shell not added"
  else
    size=$(stat -c %s $F); n=$(( (size - 8) / 784 ))
    if [ $(( (size - 8) % 784 )) -ne 0 ]; then
      log -t surfacelineage_dev "KernelSU list has an unexpected size; Shell not added"
    else
      found=0; i=0
      while [ $i -lt $n ]; do
        uid=$(dd if=$F bs=1 skip=$(( 8 + i * 784 + 260 )) count=4 2>/dev/null | od -An -tx1)
        [ "$(echo $uid)" = "d0 07 00 00" ] && found=1
        i=$((i + 1))
      done
      [ $found = 0 ] && cat $E >> $F && log -t surfacelineage_dev "Shell added to the KernelSU list"
    fi
  fi
fi
