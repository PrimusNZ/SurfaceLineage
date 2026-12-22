# Shared helpers for the SurfaceLineage kernel test images (sourced, not run).

# Download the static busybox .deb (never installs it on the host).
fetch_busybox_static() {
  local debs="$1"
  mkdir -p "$debs"
  ls "$debs"/busybox-static_*.deb >/dev/null 2>&1 || (cd "$debs" && apt-get download busybox-static >/dev/null 2>&1)
}

# Minimal busybox root: /bin/busybox plus applet links.
make_busybox_root() {
  local root="$1" debs="$2" x
  mkdir -p "$root"/{bin,sbin,etc,proc,sys,dev,tmp,run,mnt,root,lib/firmware,usr/bin,usr/sbin}
  x="$(mktemp -d)"
  dpkg-deb -x "$(ls "$debs"/busybox-static_*.deb | head -1)" "$x"
  install -m755 "$x/usr/bin/busybox" "$root/bin/busybox"
  rm -rf "$x"
  # The kernel opens /dev/console for init before devtmpfs is mounted
  [ -e "$root/dev/console" ] || mknod -m 600 "$root/dev/console" c 5 1
  local a
  for a in $("$root/bin/busybox" --list); do
    [ -e "$root/bin/$a" ] || ln -s busybox "$root/bin/$a"
  done
  install -m755 /dev/stdin "$root/bin/setup-dev" <<'EOF'
#!/bin/sh
# GKI has no devtmpfs (Android uses ueventd): populate /dev with busybox mdev.
if ! mount -t devtmpfs dev /dev 2>/dev/null; then
  mount -t tmpfs -o mode=0755 dev /dev
  mknod -m 600 /dev/console c 5 1
  mknod -m 666 /dev/null c 1 3
  [ -e /proc/sys/kernel/hotplug ] && echo /bin/mdev > /proc/sys/kernel/hotplug
  mdev -s
fi
mkdir -p /dev/pts /dev/shm
mount -t devpts devpts /dev/pts 2>/dev/null
EOF
  install -m755 /dev/stdin "$root/bin/load-vendor-modules" <<'EOF'
#!/bin/sh
# Load every SurfaceLineage vendor module and classify failures.
# Real failures: unknown symbols, symbol version mismatches, bad module format.
# Anything else (no such device, missing firmware) is expected without the hardware.
out="${1:-/dev/console}"
K=/lib/modules/$(uname -r)
loaded=0; failed=0; real=0; total=0
for ko in $(cat $K/vendor_modules.load); do
  m="${ko%.ko}"
  total=$((total + 1))
  msg="$(modprobe "$m" 2>&1)"; rc=$?
  mdev -s 2>/dev/null
  n="$(echo "$m" | tr - _)"
  if grep -q "^$n " /proc/modules; then
    loaded=$((loaded + 1)); echo "RESULT $m loaded" >> "$out"
  else
    failed=$((failed + 1)); echo "MODULE-FAIL $m rc=$rc $msg" >> "$out"
  fi
done
dmesg > /tmp/dmesg.txt
grep -E 'Unknown symbol|disagrees about version of symbol|Invalid module format|Exec format error|no symbol version for|unknown symbol' /tmp/dmesg.txt > /tmp/real-errors.txt
real=$(wc -l < /tmp/real-errors.txt)
sed 's/^/REAL-ERROR /' /tmp/real-errors.txt >> "$out"
echo "SUMMARY real_errors=$real total=$total loaded=$loaded not_loaded=$failed" >> "$out"
EOF
}

# Kernel modules: GKI modules from system_dlkm plus the vendor modules, indexed with depmod.
install_modules() {
  local dist="$1" root="$2" krel="$3" mdir
  mdir="$root/lib/modules/$krel"
  mkdir -p "$root/lib/modules"
  tar xzf "$dist/system_dlkm_staging_archive.tar.gz" -C "$root" "./lib/modules/$krel"
  mkdir -p "$mdir/vendor"
  local f
  while read -r f; do
    mkdir -p "$mdir/vendor/$(dirname "$f")"
    cp "$dist/$(basename "$f")" "$mdir/vendor/$f"
  done < "$dist/vendor_modules.list"
  cp "$dist/modules.builtin" "$dist/modules.builtin.modinfo" "$mdir/"
  cp "$dist/vendor_modules.load" "$mdir/"
  depmod -b "$root" "$krel"
}
