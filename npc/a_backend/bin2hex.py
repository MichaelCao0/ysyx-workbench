#!/usr/bin/env python3
import struct, sys

data = open(sys.argv[1], "rb").read()
if len(data) % 4:
    data += b"\x00" * (4 - (len(data) % 4))
for i in range(0, len(data), 4):
    w, = struct.unpack_from("<I", data, i)
    print(f"{w:08x}")
