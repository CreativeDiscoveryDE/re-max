#!/usr/bin/env python3
"""
export_filter.py – trägt in re-m.a.x/export_presets.cfg bei allen Export-Vorlagen die Dateien aus
dem Original als Ausschluss ein (exclude_filter). Das veröffentlichte Spiel enthält so nur eigene
Dateien; die übrigen baut es beim ersten Start aus der Installation des Spielers (Startdialog).

Quelle ist die Bauliste re-m.a.x/data/asset_recipes.json (asset_inventory.py --manifest). Ordner,
in denen nur Original-Dateien liegen, werden zu "ordner/*" zusammengefasst. Feste Einträge
(Tests, GUT, Intro-Video) stehen in BASE.

Schreibt außerdem in re-m.a.x/.gitignore einen Block, der dieselben Dateien vom Repo ausschließt
(ihre .import-Dateien mit Einstellungen und UIDs bleiben im Repo; die Dateien selbst schreibt
scripts/original/unpack_originals.gd aus der eigenen Installation ins Projekt).

Beispiel (aus max_projekt/), nach jeder neuen Bauliste:
  python3 tools/export_filter.py re-m.a.x
"""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path

BASE = ["addons/gut/*", "tests/*", ".gutconfig.json",
        "assets/movies/*"]                 # Intro läuft direkt aus MAXINT.MVE der Installation
SKIP = (".import", ".uid")                 # gehören zur Datei, zählen beim Zusammenfassen nicht


def project_files(game: Path, folder: Path) -> list[str]:
    """Alle Dateien unter folder (relativ zu game), ohne .import/.uid."""
    return [p.relative_to(game).as_posix() for p in folder.rglob("*")
            if p.is_file() and not p.name.endswith(SKIP)]


def exclusions(game: Path, originals: set[str]) -> list[str]:
    """Original-Dateien, ganze Ordner als "ordner/*" zusammengefasst (oberster passender Ordner)."""
    out: list[str] = []
    done: set[str] = set()
    for rel in sorted(originals):
        if rel in done:
            continue
        parts = Path(rel).parts
        for depth in range(1, len(parts)):
            folder = Path(*parts[:depth])
            files = project_files(game, game / folder)
            if files and all(f in originals for f in files):
                out.append(folder.as_posix() + "/*")
                done.update(files)
                break
        else:
            out.append(rel)
            done.add(rel)
    return out


GITIGNORE_START = "# --- Dateien aus dem Original (tools/export_filter.py, nicht von Hand ändern) ---"
GITIGNORE_END = "# --- Ende Dateien aus dem Original ---"


def gitignore_lines(game: Path, entries: list[str]) -> list[str]:
    """Ordner "x/*" werden zu "/x/**/*.<endung>" je vorkommender Endung, damit .import bleibt."""
    lines = []
    for e in entries:
        if e.endswith("/*"):
            folder = e[:-2]
            exts = sorted({Path(f).suffix for f in project_files(game, game / folder)})
            lines += [f"/{folder}/**/*{ext}" for ext in exts]
        else:
            lines.append("/" + e)
    return lines


def write_gitignore(game: Path, entries: list[str]) -> None:
    path = game / ".gitignore"
    text = path.read_text() if path.exists() else ""
    block = "\n".join([GITIGNORE_START, *gitignore_lines(game, entries), GITIGNORE_END]) + "\n"
    if GITIGNORE_START in text:
        before, rest = text.split(GITIGNORE_START, 1)
        after = rest.split(GITIGNORE_END, 1)[1].lstrip("\n")
        text = before + block + after
    else:
        text = (text.rstrip("\n") + "\n\n" if text else "") + block
    path.write_text(text)


def main() -> None:
    ap = argparse.ArgumentParser(description="Original-Dateien vom Export ausschließen")
    ap.add_argument("game", type=Path, help="Godot-Projekt (re-m.a.x)")
    args = ap.parse_args()

    manifest = json.loads((args.game / "data/asset_recipes.json").read_text())
    originals = set(manifest["files"])
    found = exclusions(args.game, originals)
    entries = BASE + found
    write_gitignore(args.game, found)
    value = ", ".join(entries)

    cfg = args.game / "export_presets.cfg"
    text = cfg.read_text()
    text, n = re.subn(r'^exclude_filter=".*"$', lambda _m: f'exclude_filter="{value}"', text, flags=re.M)
    cfg.write_text(text)
    folders = sum(e.endswith("/*") for e in entries) - len([b for b in BASE if b.endswith("/*")])
    print(f"{cfg}: {n} Vorlagen, {len(originals)} Original-Dateien als {folders} Ordner "
          f"+ {len(entries) - len(BASE) - folders} Einzeldateien")


if __name__ == "__main__":
    main()
