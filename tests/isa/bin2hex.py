#!/usr/bin/env python3
"""bin2hex.py WIDTH in.bin out.hex -- little-endian flat binary to one
WIDTH-bit word per line for $readmemh (WIDTH = 32 or 64). Always writes at
least one word so an empty section still gives a valid file."""
import sys
width = int(sys.argv[1]) // 8
data = open(sys.argv[2], "rb").read()
if len(data) % width or not data:
    data += b"\x00" * (width - len(data) % width)
words = [int.from_bytes(data[i:i + width], "little") for i in range(0, len(data), width)]
with open(sys.argv[3], "w") as f:
    f.write("\n".join(f"{w:0{width * 2}x}" for w in words) + "\n")
