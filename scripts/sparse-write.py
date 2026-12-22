#!/usr/bin/env python3
"""Copy only the data of a sparse disk image to a block device, then verify by read-back.

Ranges written: every data extent of the image file (SEEK_DATA/SEEK_HOLE), rounded out to 4 MiB,
plus the first 16 MiB of every GPT partition and the image's first/last 1 MiB (GPT headers), so
stale filesystem superblocks (an old userdata) are always overwritten with the image's zeros.
Holes elsewhere are skipped: old bytes there are unused space of the new filesystems.
Called by write-usb.sh, which has already checked the target.
Usage: sparse-write.py <image> <device>
"""
import hashlib
import json
import os
import subprocess
import sys

ALIGN = 4 << 20
HEAD = 16 << 20
MIB = 1 << 20


def data_extents(fd, size):
    off = 0
    while off < size:
        try:
            start = os.lseek(fd, off, os.SEEK_DATA)
        except OSError:
            break
        end = os.lseek(fd, start, os.SEEK_HOLE)
        yield start, min(end, size)
        off = end


def partition_heads(image, size):
    out = subprocess.run(["sfdisk", "-J", image], capture_output=True, text=True, check=True).stdout
    table = json.loads(out)["partitiontable"]
    sector = table.get("sectorsize", 512)
    for p in table["partitions"]:
        start = p["start"] * sector
        yield start, min(start + min(HEAD, p["size"] * sector), size)


def merged(ranges, size):
    rs = sorted((max(0, s // ALIGN * ALIGN), min(size, -(-e // ALIGN) * ALIGN)) for s, e in ranges if e > s)
    out = []
    for s, e in rs:
        if out and s <= out[-1][1]:
            out[-1] = (out[-1][0], max(out[-1][1], e))
        else:
            out.append((s, e))
    return out


def copy_ranges(src, dst, ranges, h_src=None, h_dst=None, write=True):
    for s, e in ranges:
        off = s
        while off < e:
            n = min(ALIGN, e - off)
            buf = os.pread(src, n, off)
            if len(buf) < n:
                buf += b"\0" * (n - len(buf))
            if write:
                os.pwrite(dst, buf, off)
            else:
                h_src.update(buf)
                got = os.pread(dst, n, off)
                h_dst.update(got)
                if got != buf:
                    sys.exit(f"verification FAILED at byte {off}")
            off += n


def main():
    image, device = sys.argv[1], sys.argv[2]
    size = os.stat(image).st_size
    src = os.open(image, os.O_RDONLY)
    ranges = merged(list(data_extents(src, size)) + list(partition_heads(image, size))
                    + [(0, MIB), (size - MIB, size)], size)
    total = sum(e - s for s, e in ranges)
    print(f"writing {total // MIB} MiB of {size // MIB} MiB ({len(ranges)} ranges)", flush=True)
    dst = os.open(device, os.O_WRONLY)
    copy_ranges(src, dst, ranges)
    os.fsync(dst)
    os.close(dst)
    subprocess.run(["sync"])
    try:
        with open("/proc/sys/vm/drop_caches", "w") as f:
            f.write("3")
    except OSError:
        pass
    dst = os.open(device, os.O_RDONLY)
    h_src, h_dst = hashlib.sha256(), hashlib.sha256()
    copy_ranges(src, dst, ranges, h_src, h_dst, write=False)
    print(f"image sha256 (written ranges): {h_src.hexdigest()}")
    print(f"stick sha256 (written ranges): {h_dst.hexdigest()}")
    print("VERIFIED")


if __name__ == "__main__":
    main()
