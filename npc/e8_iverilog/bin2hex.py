#!/usr/bin/env python3
import sys, pathlib
data = pathlib.Path(sys.argv[1]).read_bytes()
data += b'\0' * ((4 - len(data) % 4) % 4)
for i in range(0, len(data), 4):
    print(f'{int.from_bytes(data[i:i+4], "little"):08x}')
