#!/usr/bin/env python3
"""Todesbilder von Infanterie und Infiltrator als eigenes Blatt mit 256er-Zellen.

Im Original fliegen beim Sterben Teile bis gut 100 Pixel weit (Hotspot-Abstand bis 105) – das passt
nicht in die 128er-Zellen des normalen Blatts, die Bilder liefen dort in die Nachbarzellen.
Bilder 168–199 (4 Richtungen × 8), Hotspot in der Zellmitte wie beim normalen Blatt.

Erzeugt in re-m.a.x/assets/units/sprites/: <id>_death.png, <id>_death_team.png, <id>_death_cycle.png

    python3 tools/infantry_death.py
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from maxres import ResFile, cycle_mask, decode_big, decode_sprites, normalize_palette, unit_sheet  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "re-m.a.x" / "assets" / "units" / "sprites"
UNITS = {"INFANTRY": "infantry", "COMMANDO": "infiltrator"}
FIRST, COUNT = 168, 32
CELL = 256


def main() -> None:
    res = ResFile(ROOT / "original" / "MAX.RES")
    pal = normalize_palette(decode_big(res.raw("MAINPIC"))[4])
    for name, unit_id in UNITS.items():
        frames = decode_sprites(res.raw(name))[FIRST:FIRST + COUNT]
        color, team = unit_sheet(frames, pal, cell=CELL)
        color.save(SPRITES / f"{unit_id}_death.png")
        team.save(SPRITES / f"{unit_id}_death_team.png")
        cycle = cycle_mask(frames, cell=CELL)
        if cycle:
            cycle.save(SPRITES / f"{unit_id}_death_cycle.png")
        print(unit_id, color.size, "cycle" if cycle else "")


if __name__ == "__main__":
    main()
