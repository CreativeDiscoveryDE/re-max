#!/usr/bin/env python3
"""
flc2strip.py – wandelt Original-Animationen (.FLC, Autodesk Animator) in einen Bildstreifen um,
den Godot abspielen kann: alle Bilder nebeneinander in einem PNG.

Godot kann FLC nicht direkt lesen; ffmpeg kann es (muss installiert sein).
Bildanzahl = Breite / Höhe des Streifens, das Tempo steht im FLC-Kopf und wird ausgegeben.

Beispiele:
  python3 tools/flc2strip.py original/SURVEYOR.FLC re-m.a.x/assets/units/animations/surveyor.png
  python3 tools/flc2strip.py original/*.FLC --out-dir re-m.a.x/assets/units/animations
"""

from __future__ import annotations

import argparse
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image


def flc_info(path: Path) -> tuple[int, int, int, int]:
    """(Bilder, Breite, Höhe, Millisekunden pro Bild) aus dem FLC-Kopf."""
    head = path.read_bytes()[:20]
    _size, magic, frames, width, height, _depth, _flags, speed = struct.unpack_from("<IHHHHHHI", head, 0)
    if magic == 0xAF11:                 # altes FLI: Tempo in 1/70 Sekunden
        speed = round(speed * 1000 / 70)
    elif magic != 0xAF12:
        raise ValueError(f"{path.name}: keine FLC/FLI-Datei (Kennung {magic:#x})")
    return frames, width, height, speed


def convert(src: Path, dst: Path) -> None:
    frames, width, height, speed = flc_info(src)
    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(["ffmpeg", "-loglevel", "error", "-i", str(src), "-fps_mode", "passthrough",
                        str(Path(tmp) / "%04d.png")], check=True)
        images = sorted(Path(tmp).glob("*.png"))
        # FLC endet mit einem "Ring-Bild", das zurück zum ersten Bild führt (für die Schleife).
        # Es gleicht Bild 1 – weglassen, sonst steht Bild 1 beim Übergang doppelt.
        if len(images) == frames + 1:
            images = images[:-1]
        if not images:
            sys.exit(f"{src.name}: ffmpeg hat keine Bilder geliefert")
        strip = Image.new("RGBA", (width * len(images), height))
        for i, image in enumerate(images):
            strip.paste(Image.open(image).convert("RGBA"), (i * width, 0))
    dst.parent.mkdir(parents=True, exist_ok=True)
    strip.save(dst)
    print(f"{src.name} -> {dst}  ({len(images)} Bilder à {width}×{height}, {speed} ms pro Bild)")
    if len(images) != frames:
        print(f"  Hinweis: Kopf nennt {frames} Bilder, ffmpeg lieferte {len(images)}")


def main():
    ap = argparse.ArgumentParser(description="FLC-Animation -> Bildstreifen (PNG)")
    ap.add_argument("paths", nargs="+", help="FLC-Datei + Ziel-PNG, oder mehrere FLC mit --out-dir")
    ap.add_argument("--out-dir", help="Zielordner, Dateiname = FLC-Name in Kleinbuchstaben")
    args = ap.parse_args()

    if args.out_dir:
        for src in map(Path, args.paths):
            convert(src, Path(args.out_dir) / (src.stem.lower() + ".png"))
    elif len(args.paths) == 2:
        convert(Path(args.paths[0]), Path(args.paths[1]))
    else:
        sys.exit("Eine FLC-Datei + Ziel-PNG angeben, oder mehrere FLC-Dateien mit --out-dir")


if __name__ == "__main__":
    main()
