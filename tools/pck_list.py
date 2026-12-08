#!/usr/bin/env python3
"""pck_list.py – listet die Dateien eines Godot-4-Pakets (.pck): Pfad und Größe.

Beispiel:  python3 tools/pck_list.py Exports/Linux/ReM.A.X..pck
"""
from __future__ import annotations

import struct
import sys
from pathlib import Path


def entries(path: Path) -> list[tuple[str, int]]:
    d = path.read_bytes()
    at = d.find(b"GDPC")
    if at < 0:
        raise ValueError(f"{path}: kein Godot-Paket")
    version, = struct.unpack_from("<I", d, at + 4)
    flags, = struct.unpack_from("<I", d, at + 20)
    if flags & 1:
        raise ValueError(f"{path}: Verzeichnis verschlüsselt")
    file_base, = struct.unpack_from("<Q", d, at + 24)
    if version >= 3:
        dir_offset, = struct.unpack_from("<Q", d, at + 32)
        p = at + dir_offset if flags & 2 else dir_offset    # PACK_REL_FILEBASE
    else:
        p = at + 32 + 16 * 4
    count, = struct.unpack_from("<I", d, p)
    p += 4
    out = []
    for _ in range(count):
        n, = struct.unpack_from("<I", d, p)
        p += 4
        name = d[p:p + n].rstrip(b"\0").decode("utf-8")
        p += n
        _off, size = struct.unpack_from("<QQ", d, p)
        p += 16 + 16 + 4                                    # Offset, Größe, MD5, Flags
        out.append((name.removeprefix("res://"), size))
    return out


if __name__ == "__main__":
    for name, size in entries(Path(sys.argv[1])):
        print(f"{size:>10}  {name}")
