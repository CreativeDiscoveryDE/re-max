#!/usr/bin/env python3
"""
soundvol2json.py – trägt die Einheiten-Sounds aus dem Original in unsere units.json ein.

Quellen:
  * SOUNDVOL (aus MAX.RES): Lautstärke 0–100 je Sound, GEN_… = Standard je Sound-Art
  * MAX.RES: Verweise Sound-Name -> WAV-Datei (z. B. SURVY5 -> survy5.wav)

Die Endnummer eines Sound-Namens ist die Sound-Art (siehe SLOTS), z. B. SURVY5 = Surveyor fährt.
Bestehende "sounds"-Blöcke in units.json werden überschrieben, alles andere bleibt unverändert.

Beispiel:
  python3 tools/soundvol2json.py original/MAX.RES original/out/SOUNDVOL.txt re-m.a.x/data/units.json
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from maxres import ResFile  # noqa: E402

# Endnummer -> (unser Name, Name des Standardwerts in SOUNDVOL)
SLOTS = {
    1: ("idle", "GEN_IDLE"), 2: ("idle_water", "WGN_IDLE"),
    5: ("drive", "GEN_DRVE"), 6: ("drive_water", "WGN_DRVE"),
    7: ("stop", "GEN_STOP"), 8: ("stop_water", "WGN_STOP"),
    9: ("transform", "GEN_XFRM"), 10: ("building", "GEN_BLDG"),
    11: ("shrink", "GEN_SHNK"), 12: ("expand", "GEN_XPND"),
    13: ("turret", "GEN_TRRT"), 14: ("fire", "GEN_FIRE"),
    15: ("hit", "GEN_HIT"), 16: ("explode", "GEN_XPLD"),
    17: ("power_on", "GEN_PRCS"), 18: ("power_off", "GEN_PRCE"),
    19: ("land", "GEN_LAND"), 20: ("take_off", "GEN_TAKE"),
}

# Sound-Präfix im Original -> unsere Einheiten-ID (Reihenfolge wie in SOUNDVOL)
PREFIXES = {
    "MONOP": "comm_tower", "POWST": "power_station", "POWGN": "power_generator",
    "BARRA": "barracks", "GOLDR": "shield_generator", "RADAR": "radar",
    "SSTOR": "storage_unit", "SFUEL": "fuel_tank", "SGOLD": "gold_vault",
    "DEPOT": "depot", "HANGR": "hangar", "DOCK": "dock", "ROAD": "road",
    "LPAD": "landing_pad", "SUNIT": "shipyard", "LVP": "light_vehicle_plant",
    "HVP": "heavy_vehicle_plant", "AUNIT": "air_unit_plant", "DORMI": "habitat",
    "RESEAR": "research_center", "ECOSP": "eco_sphere", "TRAIN": "training_hall",
    "WPLAT": "water_platform", "FGUN": "gun_turret", "FANTI": "anti_aircraft",
    "FARTY": "artillery_turret", "FROCK": "missile_turret", "BLOCK": "concrete_block",
    "BRIDG": "bridge", "MSTAT": "mining_station", "LMINE": "land_mine", "CMINE": "sea_mine",
    "MASTR": "master_builder", "CONST": "constructor", "SCOUT": "scout", "TANK": "tank",
    "ASGUN": "assault_gun", "RLNCH": "rocket_launcher", "MSLNC": "missile_crawler",
    "MANTI": "mobile_anti_aircraft", "MLAYER": "mine_layer", "SURVY": "surveyor",
    "SCAN": "scanner", "MTRUK": "supply_truck", "GTRUK": "gold_truck", "ENGIN": "engineer",
    "BULL": "bulldozer", "REPAIR": "repair_unit", "FTRUK": "fuel_truck",
    "APC": "personnel_carrier", "INFIL": "infiltrator", "INFAN": "infantry",
    "ESCRT": "escort", "CORVT": "corvette", "GUNBT": "gunboat", "SUB": "submarine",
    "STRANS": "sea_transport", "MSLCR": "missile_cruiser", "SMINE": "sea_mine_layer",
    "CSHIP": "cargo_ship", "FIGHT": "fighter", "ATACK": "ground_attack_plane",
    "ATRANS": "air_transport", "AWAC": "awac", "JUGGR": "alien_gunboat",
    "ALNTK": "alien_tank", "ALNAG": "alien_assault_gun", "ALNPL": "alien_attack_plane",
}


def read_soundvol(text: str) -> dict[str, int]:
    values = {}
    for line in text.splitlines():
        line = line.strip()
        if "=" in line and not line.startswith((";", "[", "!")):
            key, value = line.split("=", 1)
            values[key.strip().upper()] = int(value)
    return values


def main():
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    res = ResFile(sys.argv[1])
    volumes = read_soundvol(Path(sys.argv[2]).read_text(encoding="utf-8"))
    units_path = Path(sys.argv[3])
    data = json.loads(units_path.read_text(encoding="utf-8"))

    def wav_of(name: str) -> str | None:
        if name in res.entries and res.kind(name) == "fileref":
            return res.raw(name).rstrip(b"\0").decode("ascii").lower()
        return None

    # Standard-Sounds je Art (für Einheiten ohne eigenen Sound, z. B. Treffer/Explosion)
    defaults = {}
    for slot, (name, gen) in SLOTS.items():
        wav = wav_of(gen)
        if wav:
            defaults[name] = {"file": wav, "volume": volumes.get(gen, 60)}
    data["default_sounds"] = defaults

    found, missing = 0, []
    for prefix, uid in PREFIXES.items():
        if uid not in data["units"]:
            missing.append(uid)
            continue
        sounds = {}
        for slot, (name, gen) in SLOTS.items():
            wav = wav_of(f"{prefix}{slot}")
            if wav:
                sounds[name] = {"file": wav, "volume": volumes.get(f"{prefix}{slot}", volumes.get(gen, 60))}
        if sounds:
            data["units"][uid]["sounds"] = sounds
            found += 1

    units_path.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Sounds für {found} Einheiten eingetragen, {len(defaults)} Standard-Sounds")
    if missing:
        print("Nicht in units.json:", ", ".join(missing))
    without = [u for u in data["units"] if "sounds" not in data["units"][u]]
    if without:
        print("Ohne eigene Sounds:", ", ".join(without))


if __name__ == "__main__":
    main()
