#!/usr/bin/env python3
"""Drive a SurfaceLineage QEMU guest's serial console (userdebug `console` service on ttyS0).

Connects to QEMU's serial unix socket, logs everything to a file, waits for Android to get as
far as it will, then runs diagnostic commands in the guest shell and saves their output.
Usage: lineage-qemu-console.py <socket> <serial.log> <wait-seconds> <diag.txt>
"""
import socket, sys, time

sock_path, log_path, wait_s, diag_path = sys.argv[1], sys.argv[2], int(sys.argv[3]), sys.argv[4]

for _ in range(100):
    try:
        s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        s.connect(sock_path)
        break
    except OSError:
        time.sleep(0.2)
else:
    sys.exit("could not connect to QEMU serial socket")
s.settimeout(0.5)
log = open(log_path, "wb")
buf = bytearray()


def pump(seconds):
    end = time.time() + seconds
    while time.time() < end:
        try:
            d = s.recv(65536)
            if not d:
                return False
            log.write(d); log.flush(); buf.extend(d)
        except socket.timeout:
            pass
    return True


def run(cmd, seconds):
    start = len(buf)
    s.sendall(cmd.encode() + b"\n")
    pump(seconds)
    return buf[start:].decode(errors="replace")


alive = pump(wait_s)
diag = []
if alive:
    run("", 2)  # wake the console
    run("su 0 dmesg -n 1", 2)  # keep kernel messages off the console while we talk to the shell
    cmds = [
        ("boot state", "getprop sys.boot_completed; getprop ro.boot.selinux; getprop ro.hardware.egl; getenforce", 4),
        ("services", "getprop | grep -E 'init.svc\\.' | grep -v running", 4),
        ("running services", "getprop | grep -E 'init.svc\\.' | grep -c running", 3),
        ("vendor modules", "getprop vendor.dlkm.modules.ready; cat /proc/modules | wc -l", 3),
        ("mounts", "mount | grep -E ' /(data|metadata|vendor|system|vendor_dlkm|system_dlkm) '", 3),
        ("graphics stack", "ls -l /dev/dri; ps -A | grep -E 'allocator|composer|surfaceflinger|zygote|system_server'; getprop | grep -E 'init.svc.(vendor.graphics|vendor.hwcomposer|surfaceflinger|zygote)'", 4),
        ("logcat graphics", "su 0 logcat -d -b all -v brief | grep -i -E 'minigbm|gralloc|allocator|hwc|composer|SurfaceFlinger|RenderEngine' | grep -v -E 'Waited one second|lazy AIDL|lazy service' | tail -n 60", 10),
        ("logcat errors", "su 0 logcat -d -b all -v brief '*:E' | tail -n 250", 12),
        ("logcat gatekeeper/servicemanager", "su 0 logcat -d -b all -v brief | grep -i -E 'gatekeeper|sharedsecret|servicemanager.*(denied|not found|failed)' | tail -n 80", 10),
        ("avc denials (unique)", "su 0 dmesg | grep 'avc:  denied' | sed -E 's/.*denied  \\{ ([^}]*)\\}.*(comm=\"[^\"]*\").* scontext=u:r:([a-z0-9_]+):s0 tcontext=u:object_r:([a-z0-9_]+):s0 tclass=([a-z_]+).*/\\3 \\4:\\5 {\\1} \\2/' | sort | uniq -c | sort -rn | head -n 60", 8),
        ("service manager denials", "su 0 logcat -d -b all | grep -E 'avc:  denied  \\{ (add|find) \\}' | sed -E 's/.*name=([^ ]+) scontext=u:r:([a-z0-9_]+).*tcontext=u:object_r:([a-z0-9_]+).*/\\2 \\1 \\3/' | sort | uniq -c", 8),
    ]
    for title, cmd, t in cmds:
        diag.append(f"===== {title}\n$ {cmd}\n" + run(cmd, t))
open(diag_path, "w").write("\n".join(diag) if diag else "guest console not reachable\n")
log.close()
