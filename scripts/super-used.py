#!/usr/bin/env python3
"""Print how many MiB of a raw super image are in use: up to the end of the last partition in its table.
The format is in system/core/fs_mgr/liblp/include/liblp/metadata_format.h.
Usage: super-used.py <super.raw>"""
import struct
import sys

GEOMETRY, TABLE = 4096, 12288  # the first copy of each
with open(sys.argv[1], "rb") as f:
    f.seek(GEOMETRY)
    assert struct.unpack("<I", f.read(4))[0] == 0x616C4467, "not a raw super image"
    f.seek(TABLE)
    header = f.read(128)
    magic, major, _, header_size = struct.unpack_from("<IHHI", header)
    assert magic == 0x414C5030 and major == 10, "unknown super partition table"
    offset, count, size = struct.unpack_from("<III", header, 92)  # the table of extents
    f.seek(TABLE + header_size + offset)
    end = 0
    for _ in range(count):
        sectors, kind, start, device = struct.unpack_from("<QIQI", f.read(size))
        assert device == 0, "super is on more than one drive"
        if kind == 0:  # linear: blocks of super (the other kind is zeros)
            end = max(end, start + sectors)
assert end, "no partitions in super"
print((end * 512 + (1 << 20) - 1) >> 20)
