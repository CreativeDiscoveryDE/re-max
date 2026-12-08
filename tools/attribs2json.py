#!/usr/bin/env python3
"""
attribs2json.py – wandelt die Original-Werttabelle ATTRIBS (aus MAX.RES) in
unsere units.json um. Läuft nur einmal: Danach wird units.json von Hand gepflegt
und um Dinge erweitert, die ATTRIBS nicht kennt (Größe, Fähigkeiten, Baulisten …).

Beispiel:
  python3 tools/attribs2json.py original/out/ATTRIBS.txt re-m.a.x/data/units.json

ATTRIBS.txt entsteht mit:  python3 tools/maxres.py export original/MAX.RES original/out --only ATTRIBS
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

COLUMNS = ["turns", "hits", "armor", "attack", "move_and_fire", "speed", "fuel",
           "range", "shots", "scan", "storage", "ammo", "blast_radius"]

# Kommentar-Name in ATTRIBS -> unsere ID. None = kein Spielobjekt (Trümmer, Effekte …)
NAMES = {
    "COMM_TOWER": "comm_tower", "POWER_STN": "power_station", "POWER_GEN": "power_generator",
    "BARRACKS": "barracks", "SHIELD_GEN": "shield_generator", "RADAR": "radar",
    "SMALL STORAGE": "storage_unit", "SMALL FUEL_TANK": "fuel_tank", "SMALL GOLD VAULT": "gold_vault",
    "DEPOT": "depot", "HANGAR": "hangar", "DOCK": "dock", "CONNECTOR_4W": "connector",
    "LARGE_RUBBLE": None, "SMALL_RUBBLE": None, "LARGE_TAPE": None, "SMALL_TAPE": None,
    "LARGE_SLAB": None, "SMALL_SLAB": None, "LARGE_CONES": None, "SMALL_CONES": None,
    "ROAD": "road", "LANDING_PAD": "landing_pad", "SHIPYARD": "shipyard",
    "LIGHT_UNIT_PLANT": "light_vehicle_plant", "LAND_UNIT_PLANT": "heavy_vehicle_plant",
    "SUPPORT_PLANT": "support_plant", "AIR_UNIT_PLANT": "air_unit_plant", "HABITAT": "habitat",
    "RESEARCH_CENTER": "research_center", "GREEN HOUSE": "eco_sphere", "REC CENTER": "recreation_center",
    "TRAINING HALL": "training_hall", "SEA RIG": "water_platform", "GUN TURRET": "gun_turret",
    "ANTI_AIRCRAFT": "anti_aircraft", "ARTILLERY TURRET": "artillery_turret",
    "FIXED MISSILE LAUNCHER": "missile_turret", "BLOCK": "concrete_block", "BRIDGE": "bridge",
    "MINING_STATION": "mining_station", "LAND MINE": "land_mine", "SEA MINE": "sea_mine",
    "LAND EXPLOSION": None, "AIR EXPLOSION": None, "SEA EXPLOSION": None,
    "BUILDING EXPLOSION": None, "HIT EXPLOSION": None,
    "MASTER_UNIT": "master_builder", "CONSTRUCTOR": "constructor", "SCOUT": "scout", "TANK": "tank",
    "ASSUALT GUN": "assault_gun", "ROCKET LAUNCHER": "rocket_launcher",
    "MISSLE_LAUNCHER": "missile_crawler", "MOBILE ANTI AIRCRAFT": "mobile_anti_aircraft",
    "MINE_LAYER": "mine_layer", "SURVEYOR": "surveyor", "SCANNER": "scanner",
    "SUPPLY TRUCK": "supply_truck", "GOLD TRUCK": "gold_truck", "ENGINEER": "engineer",
    "BULLDOZER": "bulldozer", "REPAIR": "repair_unit", "FUEL TRUCK": "fuel_truck",
    "COLONIST TRANSPORT": "personnel_carrier", "COMMANDO": "infiltrator", "INFANTRY": "infantry",
    "AA BOAT": "escort", "CORVETTE": "corvette", "HEAVY ATTACK BOAT": "gunboat",
    "SUBMARINE": "submarine", "SEA_TRANSPORT": "sea_transport", "MISSLE_BOAT": "missile_cruiser",
    "SEA MINE LAYER": "sea_mine_layer", "CARGO SHIP": "cargo_ship",
    "FIGHTER": "fighter", "BOMBER": "ground_attack_plane", "AIR_TRANSPORT": "air_transport",
    "AWAC": "awac",
    "ALIEN GUN BOAT (JUGGERNAUT)": "alien_gunboat", "ALIEN TANK": "alien_tank",
    "ALIEN ASSAULT GUN": "alien_assault_gun", "ALIEN ATTACK PLANE": "alien_attack_plane",
    "ROCKET": None, "TORPEDO": None, "ALIEN MISSLE": None, "ALIEN TANK PLASMA BALL": None,
    "ALIEN ARTILLERY PLASMA BALL": None, "SMOKE_TRAIL": None, "BUBBLE_TRAIL": None,
    "HARVESTER": None, "WALDO": None,
}

# Untergrund für bewegliche Einheiten. Fehlt eine ID, gilt "land".
# Wird beim Einbau jeder Einheit geprüft und in units.json korrigiert.
TERRAIN = {
    "surveyor": "amphibious",
    "escort": "water", "corvette": "water", "gunboat": "water", "submarine": "water",
    "sea_transport": "water", "missile_cruiser": "water", "sea_mine_layer": "water",
    "cargo_ship": "water", "alien_gunboat": "water",
    "fighter": "air", "ground_attack_plane": "air", "air_transport": "air", "awac": "air",
    "alien_attack_plane": "air",
}

# Bekannte Größen (2×2-Gebäude). Fehlt eine ID, gilt 1. Ergänzen beim Einbau.
SIZE = {"mining_station": 2}


def parse(text: str) -> list[tuple[str, list[int]]]:
    """Liefert (Kommentar-Name, 13 Werte) in Dateireihenfolge."""
    rows, name = [], None
    for line in text.splitlines():
        s = line.strip()
        if s.startswith(";"):
            label = s[1:].strip()
            # Spaltenköpfe und Trennlinien überspringen
            if label and not label.startswith(("-", "Turn", "Move", "Attribute", "NOTE", "units", "also")) \
                    and label != "EOD":
                name = label.upper()
        elif s and name:
            values = [int(v) for v in re.findall(r"\d+", s)]
            if len(values) != len(COLUMNS):
                sys.exit(f"{name}: {len(values)} Werte statt {len(COLUMNS)}")
            rows.append((name, values))
            name = None
    return rows


def to_unit(uid: str, original: str, v: dict[str, int]) -> dict:
    unit = {
        "original_name": original,
        "name": "UNIT_" + uid.upper(),
        "size": SIZE.get(uid, 1),
        "turns_to_build": v["turns"],
        "hit_points": v["hits"],
        "armor": v["armor"],
        "scan": v["scan"],
        "storage": v["storage"],
    }
    if v["speed"] > 0:
        unit["movement"] = {"points": v["speed"], "fuel": v["fuel"], "terrain": TERRAIN.get(uid, "land")}
    if v["attack"] > 0:
        unit["weapon"] = {"attack": v["attack"], "range": v["range"], "shots": v["shots"],
                          "ammo": v["ammo"], "blast_radius": v["blast_radius"],
                          "move_and_fire": v["move_and_fire"] == 1}
    return unit


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    rows = parse(Path(sys.argv[1]).read_text(encoding="utf-8"))
    units = {}
    for original, values in rows:
        if original not in NAMES:
            sys.exit(f"Unbekannter Name in ATTRIBS: {original!r} – bitte in NAMES ergänzen")
        uid = NAMES[original]
        if uid:
            units[uid] = to_unit(uid, original, dict(zip(COLUMNS, values)))
    data = {
        "_source": "Werte aus ATTRIBS (MAX.RES, M.A.X. 1996). Erzeugt mit tools/attribs2json.py, "
                   "danach von Hand gepflegt.",
        "units": units,
    }
    out = Path(sys.argv[2])
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"{len(rows)} Zeilen gelesen, {len(units)} Einheiten nach {out}")


if __name__ == "__main__":
    main()
