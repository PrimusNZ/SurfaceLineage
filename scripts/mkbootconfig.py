#!/usr/bin/env python3
"""Write an Android bootconfig blob to append to the initrd (systemd-boot loads it as the last initrd).

Layout: params text, NUL-padded to 4 bytes, le32 size, le32 checksum (byte sum), "#BOOTCONFIG\\n".
Usage: mkbootconfig.py <out> key=value [key=value ...]
"""
import struct
import sys

out, params = sys.argv[1], sys.argv[2:]
data = ("\n".join(params) + "\n").encode()
data += b"\0" * (-len(data) % 4)
with open(out, "wb") as f:
    f.write(data + struct.pack("<II", len(data), sum(data) & 0xFFFFFFFF) + b"#BOOTCONFIG\n")
