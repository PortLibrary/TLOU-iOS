"""Prints the title ID from param.sfo, or stops when it is not the supported base game."""
from pathlib import Path
import struct
import sys


def read(data):
    if data[:4] != b"\0PSF":
        raise ValueError("not a param.sfo file")
    keys, values, count = struct.unpack_from("<III", data, 8)
    out = {}
    for i in range(count):
        key, _, size, _, offset = struct.unpack_from("<HHIII", data, 20 + i * 16)
        name = data[keys + key:data.index(b"\0", keys + key)].decode()
        out[name] = data[values + offset:values + offset + size]
    return out


try:
    info = read(Path(sys.argv[1]).read_bytes())
except (OSError, ValueError, struct.error) as error:
    sys.exit(f"Could not read param.sfo: {error}")
title, version = (info.get(k, b"").rstrip(b"\0").decode(errors="replace") for k in ("TITLE_ID", "APP_VER"))
GAMES = ("CUSA00552", "CUSA00554", "CUSA00556", "CUSA00557", "CUSA00559")
if title not in GAMES or version != "01.00":
    sys.exit(f"Found {title or 'no title'} version {version or 'unknown'}. This port needs version 01.00 of one of {', '.join(GAMES)}.")
print(title)
