#!/usr/bin/env python3
"""
make_map_icons.py – erzeugt die Symbole der Kartenoptions-Tasten (an der Minimap) als SVG.

Pro Symbol zwei Dateien:  <name>_off.svg  dunkel eingeprägt (Taste aus)
                          <name>_on.svg   grün leuchtend (Taste an, wie die grüne Schrift im Original)

Die Motive lehnen sich an die Original-Tasten von M.A.X. an (SURVEY, HITS, SCAN, STATUS, AMMO,
GRID, COLORS, RANGE, NAMES) und an die kleinen I_-Symbole aus MAX.RES.
Farben, Größe und Prägung stehen oben – einmal ändern, Script laufen lassen, fertig.

Beispiel:
  python3 tools/make_map_icons.py re-m.a.x/scenes/game_world/hud/minimap/icons
"""

from __future__ import annotations

import sys
from pathlib import Path

SIZE = 48                      # Ausgabegröße in Pixeln (Taste ~66 px, etwas Rand)
VIEW = 64                      # Zeichenfläche, in der die Motive unten beschrieben sind
STROKE = 5                     # Linienstärke der Motive

# Zustand -> (Hauptfarbe, Prägung). Die Prägung ist eine versetzte Kopie unter dem Motiv:
# hell unten rechts = vertieft (Licht kommt wie überall von oben links).
STYLES = {
    "off": {"color": "#2a2117", "relief": "#ecd6ad", "offset": 1.5},
    "on": {"color": "#46e046", "relief": "#0f3a0f", "offset": 1.5},
}

# Motive in einem 64×64-Feld. {c} = Farbe, {w} = Linienstärke.
ICONS = {
    # Rohstoffe: Survey-Markierung wie auf der Karte (Ring mit Tortenstück)
    "survey": """
        <circle cx="32" cy="32" r="22" fill="none" stroke="{c}" stroke-width="{w}"/>
        <path d="M32 32 L32 10 A22 22 0 0 1 54 32 Z" fill="{c}"/>""",
    # Trefferpunkte: Tropfen (wie I_HITS)
    "hits": """
        <path d="M32 8 C40 22 48 31 48 41 A16 16 0 0 1 16 41 C16 31 24 22 32 8 Z" fill="{c}"/>""",
    # Sichtweite: Radarschüssel mit Wellen (wie I_SCAN)
    "scan": """
        <path d="M8 22 A24 24 0 0 0 40 50 L35 43 A16 16 0 0 1 15 26 Z" fill="{c}"/>
        <line x1="22" y1="37" x2="36" y2="24" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <circle cx="37" cy="23" r="4" fill="{c}"/>
        <line x1="24" y1="44" x2="24" y2="56" stroke="{c}" stroke-width="{w}"/>
        <rect x="13" y="54" width="22" height="5" fill="{c}"/>
        <path d="M45 15 A9 9 0 0 1 51 21" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <path d="M47 5 A19 19 0 0 1 60 18" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>""",
    # Zustand: Schild (wie I_ARMOR)
    "status": """
        <path d="M32 7 L52 14 L52 30 C52 44 43 52 32 57 C21 52 12 44 12 30 L12 14 Z" fill="{c}"/>""",
    # Munition: Rakete (wie I_AMMO)
    "ammo": """
        <path d="M32 5 C39 12 41 22 41 32 L41 46 L23 46 L23 32 C23 22 25 12 32 5 Z" fill="{c}"/>
        <path d="M23 36 L14 48 L23 48 Z" fill="{c}"/>
        <path d="M41 36 L50 48 L41 48 Z" fill="{c}"/>
        <rect x="27" y="50" width="10" height="8" fill="{c}"/>""",
    # Raster: 3 × 3 Felder
    "grid": """
        <rect x="9" y="9" width="46" height="46" fill="none" stroke="{c}" stroke-width="{w}"/>
        <line x1="24.3" y1="9" x2="24.3" y2="55" stroke="{c}" stroke-width="{w}"/>
        <line x1="39.7" y1="9" x2="39.7" y2="55" stroke="{c}" stroke-width="{w}"/>
        <line x1="9" y1="24.3" x2="55" y2="24.3" stroke="{c}" stroke-width="{w}"/>
        <line x1="9" y1="39.7" x2="55" y2="39.7" stroke="{c}" stroke-width="{w}"/>""",
    # Teamfarben: Flagge
    "colors": """
        <line x1="16" y1="8" x2="16" y2="58" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <path d="M18 10 C28 5 36 15 50 10 L50 32 C36 37 28 27 18 32 Z" fill="{c}"/>""",
    # Reichweite: Fadenkreuz (wie I_RANGE)
    "range": """
        <circle cx="32" cy="32" r="20" fill="none" stroke="{c}" stroke-width="{w}"/>
        <line x1="32" y1="4" x2="32" y2="22" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="32" y1="42" x2="32" y2="60" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="4" y1="32" x2="22" y2="32" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="42" y1="32" x2="60" y2="32" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <circle cx="32" cy="32" r="3.5" fill="{c}"/>""",
    # Namen: Namensschild mit Schriftzeilen
    "names": """
        <path d="M6 18 L48 18 L58 32 L48 46 L6 46 Z" fill="none" stroke="{c}" stroke-width="{w}" stroke-linejoin="round"/>
        <line x1="14" y1="28" x2="40" y2="28" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="14" y1="37" x2="32" y2="37" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>""",
    # Minimap vergrößern: Lupe mit Plus
    "zoom": """
        <circle cx="27" cy="27" r="17" fill="none" stroke="{c}" stroke-width="{w}"/>
        <line x1="40" y1="40" x2="56" y2="56" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="27" y1="19" x2="27" y2="35" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>
        <line x1="19" y1="27" x2="35" y2="27" stroke="{c}" stroke-width="{w}" stroke-linecap="round"/>""",
}


def svg(motif: str, style: dict) -> str:
    def layer(color: str, dx: float) -> str:
        body = motif.format(c=color, w=STROKE)
        return f'<g transform="translate({dx} {dx})">{body}\n</g>'

    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" '
            f'viewBox="0 0 {VIEW} {VIEW}">\n'
            f'{layer(style["relief"], style["offset"])}\n'     # Prägung zuerst, liegt darunter
            f'{layer(style["color"], 0)}\n</svg>\n')


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for name, motif in ICONS.items():
        for state, style in STYLES.items():
            (out / f"{name}_{state}.svg").write_text(svg(motif, style), encoding="utf-8")
    print(f"{len(ICONS)} Symbole × {len(STYLES)} Zustände nach {out}")


if __name__ == "__main__":
    main()
