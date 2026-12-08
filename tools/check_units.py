#!/usr/bin/env python3
"""
check_units.py – prüft, ob die Einheiten aus data/units.json vollständig eingebaut sind.

Eine Einheit gilt als "eingebaut", sobald ihr Sprite-Blatt im Projekt liegt. Für jede eingebaute
Einheit wird geprüft (siehe Checkliste "Neue Einheit einbauen" in docs/DESIGN.md):
  - MAX.RES-Name (res_name) für die Konsole
  - Sprite, Teamfarben-Maske, Schatten
  - Blattaufbau: Zeilen im Bild passen zu sprite_rows, Turm hat turret_offsets
  - Infofeld-Bild (Animation aus der FLC)
  - Sounds: Datei liegt im Projekt, und unser Code spielt diese Sound-Art überhaupt ab
  - Name in allen Sprachen (en/de/fr)
  - Waffe: Zielarten (targets)

Beispiele:
  python3 tools/check_units.py              eingebaute Einheiten prüfen + Fortschritt
  python3 tools/check_units.py tank         nur eine Einheit (auch wenn noch nicht eingebaut)
  python3 tools/check_units.py --all        dazu alle noch nicht eingebauten Einheiten auflisten
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent / "re-m.a.x"
SPRITES = ROOT / "assets/units/sprites"
ANIMATIONS = ROOT / "assets/units/animations"
SOUNDS = ROOT / "assets/units/sounds"
LOCALES = ["en", "de", "fr"]
## Stehen in MAX.RES/SOUNDVOL, wurden aber nie ausgeliefert (fehlen schon auf der Original-CD).
## Das Spiel nimmt dafür den Standard-Sound – bei uns genauso. Nur ein Hinweis, kein Mangel.
NEVER_SHIPPED = {"attack14.wav", "gunbt14.wav", "mstat17.wav"}
FRAME = 64


def po_keys(lang: str) -> set[str]:
    text = (ROOT / f"resources/locales/{lang}.po").read_text(encoding="utf-8")
    return set(re.findall(r'^msgid "([^"]+)"\nmsgstr "[^"]+"', text, re.M))


def code_literals() -> set[str]:
    """Zeichenketten in den Skripten, die Einheiten-Sounds abspielen – daran erkennen wir, welche
    Sound-Arten benutzt werden. Nur diese Dateien, sonst zählte z. B. "land" (Gelände) mit."""
    found: set[str] = set()
    for path in list((ROOT / "scenes").rglob("*.gd")) + list((ROOT / "scripts").rglob("*.gd")):
        text = path.read_text(encoding="utf-8")
        if re.search(r"get_sound\(|_play_engine\(|_play_effect\(", text) and "func get_sound" not in text:
            found |= set(re.findall(r'"([a-z_]+)"', text))
    return found


def check_unit(uid: str, u: dict, data: dict, keys: dict[str, set[str]], literals: set[str]) -> list[str]:
    problems: list[str] = []
    mobile = u.get("movement") is not None

    if not u.get("res_name"):
        problems.append("res_name fehlt (Konsole /spawn)")

    # Bilder
    sprite = SPRITES / f"{uid}.png"
    for suffix, what in (("_team", "Teamfarben-Maske"), ("_shadow", "Schatten")):
        if not (SPRITES / f"{uid}{suffix}.png").exists():
            problems.append(f"{what} fehlt ({uid}{suffix}.png)")

    # Blattaufbau
    cell = u.get("sprite_cell") or FRAME * u.get("size", 1)
    width, height = Image.open(sprite).size
    rows = height // cell
    meaning = u.get("sprite_rows", ["body", "water"])
    if mobile and rows > len(meaning):
        problems.append(f"Blatt hat {rows} Zeilen, sprite_rows erklärt nur {len(meaning)}: {meaning}")
    if mobile and width // cell != 8:
        problems.append(f"Blatt hat {width // cell} Spalten statt 8 Richtungen (sprite_cell {cell}?)")
    if "turret" in meaning and len(u.get("turret_offsets", [])) != 8:
        problems.append("Turm ohne turret_offsets (8 Werte aus D_…)")

    # Infofeld
    animation = u.get("animation", {}).get("file")
    if not animation and not u.get("portrait"):
        problems.append("Infofeld-Bild fehlt (FLC → animation)")
    elif animation and not (ANIMATIONS / animation).exists():
        problems.append(f"Infofeld-Animation fehlt im Projekt ({animation})")

    # Sounds
    for kind, sound in (u.get("sounds") or {}).items():
        base = kind.removesuffix("_water")
        if sound["file"] in NEVER_SHIPPED:
            pass                                   # bekannt, Standard-Sound wie im Original
        elif not (SOUNDS / sound["file"]).exists():
            fallback = base in data.get("default_sounds", {})   # wie im Original, auch bei Gebäuden
            note = "Standard-Sound springt ein" if fallback else "bleibt stumm"
            problems.append(f"Sound '{kind}': {sound['file']} fehlt im Projekt – {note}")
        # Wasser-Varianten (idle_water …) hängt UnitData.get_sound selbst an – zählt die Grundart
        if base not in literals:
            problems.append(f"Sound '{kind}' wird vom Code noch nirgends abgespielt")

    # Name in allen Sprachen
    for lang in LOCALES:
        if u.get("name") not in keys[lang]:
            problems.append(f"Name {u.get('name')} fehlt in {lang}.po")

    # Waffe
    weapon = u.get("weapon")
    if weapon and not weapon.get("targets"):
        problems.append("Waffe ohne targets (Zielarten)")
    return problems


def main() -> None:
    ap = argparse.ArgumentParser(description="Prüft, ob die Einheiten vollständig eingebaut sind.")
    ap.add_argument("unit", nargs="?", help="nur diese Einheit (ID aus units.json, z. B. tank)")
    ap.add_argument("--all", action="store_true", help="auch alle noch nicht eingebauten auflisten")
    args = ap.parse_args()

    data = json.loads((ROOT / "data/units.json").read_text(encoding="utf-8"))
    units: dict = data["units"]
    keys = {lang: po_keys(lang) for lang in LOCALES}
    literals = code_literals()

    # Standard-Sounds (gelten für Fahrzeuge ohne eigene)
    for kind, sound in data.get("default_sounds", {}).items():
        if not (SOUNDS / sound["file"]).exists():
            print(f"Standard-Sound '{kind}': {sound['file']} fehlt im Projekt")

    if args.unit:
        if args.unit not in units:
            sys.exit(f"Unbekannte Einheit: {args.unit}")
        selected = [args.unit]
    else:
        selected = [uid for uid in units if (SPRITES / f"{uid}.png").exists()]

    total_problems = 0
    for uid in selected:
        u = units[uid]
        label = f"{uid} ({u.get('res_name', '?')})"
        if not (SPRITES / f"{uid}.png").exists():
            print(f"✗ {label}: noch nicht eingebaut (kein Sprite)")
            continue
        problems = check_unit(uid, u, data, keys, literals)
        total_problems += len(problems)
        print(f"{'✓' if not problems else '!'} {label}")
        for p in problems:
            print(f"    - {p}")

    built = [uid for uid in units if (SPRITES / f"{uid}.png").exists()]
    print(f"\nEingebaut: {len(built)} von {len(units)} Einheiten, {total_problems} offene Punkte.")
    if args.all:
        missing = [f"{uid} ({units[uid].get('res_name', '?')})" for uid in units if uid not in built]
        print("Noch nicht eingebaut: " + ", ".join(missing))


if __name__ == "__main__":
    main()
