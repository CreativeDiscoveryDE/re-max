#!/usr/bin/env python3
"""
wrl2godot.py – wandelt eine M.A.X.-Karte (*.WRL) in Godot-freundliche Dateien um.

Erzeugt im Zielordner:
  <name>_tiles.png    Kachel-Atlas (alle Tiles, 64x64, ATLAS_COLUMNS pro Zeile)
  <name>_minimap.png  Minimap (1 Pixel je Feld)
  <name>.json         Kartendaten: Größe, Tile-Index je Feld, Geländetyp je Tile

Benötigt maxres.py im selben Ordner und Pillow.

Beispiel:
  python3 tools/wrl2godot.py original/SNOW_1.WRL re-m.a.x/assets/maps/snow_1
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

from PIL import Image

from maxres import TILE, WrlFile

ATLAS_COLUMNS = 32


def convert(wrl_path: Path, outdir: Path) -> None:
    wrl = WrlFile(wrl_path)
    problems = wrl.check()
    if problems:
        sys.exit("Karte fehlerhaft:\n  " + "\n  ".join(problems))

    name = wrl_path.stem.lower()
    outdir.mkdir(parents=True, exist_ok=True)

    # Kachel-Atlas
    rows = (wrl.tile_count + ATLAS_COLUMNS - 1) // ATLAS_COLUMNS
    atlas = Image.new("RGB", (ATLAS_COLUMNS * TILE, rows * TILE))
    for i in range(wrl.tile_count):
        x, y = i % ATLAS_COLUMNS, i // ATLAS_COLUMNS
        atlas.paste(wrl.tile_image(i).convert("RGB"), (x * TILE, y * TILE))
    atlas.save(outdir / f"{name}_tiles.png")

    # Index-Atlas (Graustufen: Helligkeit = Palettenindex) + Palette 256x1
    # für die Farbrotation (Wasseranimation) per Shader
    index_atlas = Image.new("L", atlas.size)
    for i in range(wrl.tile_count):
        x, y = i % ATLAS_COLUMNS, i // ATLAS_COLUMNS
        t = wrl.tiles[i * TILE * TILE:(i + 1) * TILE * TILE]
        index_atlas.paste(Image.frombytes("L", (TILE, TILE), t), (x * TILE, y * TILE))
    index_atlas.save(outdir / f"{name}_index.png")
    Image.frombytes("RGB", (256, 1), wrl.palette).save(outdir / f"{name}_palette.png")

    # Minimap
    wrl.render_minimap().save(outdir / f"{name}_minimap.png")

    # Kartendaten
    data = {
        "name": name,
        "width": wrl.width,
        "height": wrl.height,
        "tile_size": TILE,
        "tile_count": wrl.tile_count,
        "atlas_columns": ATLAS_COLUMNS,
        "terrain_names": ["land", "water", "shore", "blocked"],
        "terrain": list(wrl.terrain),   # Geländetyp je Tile
        "cells": list(wrl.map),         # Tile-Index je Feld, zeilenweise
    }
    (outdir / f"{name}.json").write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")

    print(f"{wrl_path.name}: {wrl.width}x{wrl.height} Felder, {wrl.tile_count} Tiles -> {outdir}")


def main() -> None:
    ap = argparse.ArgumentParser(description="M.A.X. WRL -> Godot")
    ap.add_argument("wrl", nargs="+", help="eine oder mehrere WRL-Dateien")
    ap.add_argument("outdir", help="Zielordner (bei mehreren Karten: je Karte ein Unterordner)")
    args = ap.parse_args()

    out = Path(args.outdir)
    for w in args.wrl:
        p = Path(w)
        convert(p, out / p.stem.lower() if len(args.wrl) > 1 else out)


if __name__ == "__main__":
    main()
