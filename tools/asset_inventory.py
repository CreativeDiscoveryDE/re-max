#!/usr/bin/env python3
"""
asset_inventory.py – Bestandsliste: Welche Dateien in re-m.a.x stammen aus dem Original, und lassen
sie sich daraus automatisch nachbauen? Ändert nichts, liest nur.

Je Datei (Bilder, Sounds, Musik, Videos, Karten-JSON unter assets/ und scenes/):
  Familie   woher sie stammt (maxres, unit, flc, wrl, audio, music, movie, eigen?)
  Status    ok        = aus dem Original neu erzeugt und gleich (Rezept steht fest)
            gleichw.  = aus dem Original nachbaubar, aber nicht bitgleich: andere Rundung beim
                        Vergrößern, bilinear statt nearest, verlustbehaftet umgewandelt (Musik)
            gleich?   = Quelle gefunden, Nachbau noch nicht geprüft
            eigen     = in re-m.a.x selbst gemacht (Blender, eigene Bilder), wird mitgeliefert
            anders    = Quelle gefunden, Nachbau weicht ab (Rezept unklar)
            eigen?    = keine Quelle im Original gefunden
Die Rezepte der Sonderfälle stehen in RECIPES, die Liste in re-m.a.x/docs/ASSET_RECIPES.md.

Beispiel (aus max_projekt/):
  python3 tools/asset_inventory.py original re-m.a.x --json /tmp/inventar.json
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
from maxres import (ResFile, WrlFile, Frame, decode_big, decode_simple, decode_sprites,  # noqa: E402
                    decode_shadows, normalize_palette, to_image, corner_mask, unit_sheet, cycle_mask,
                    shadow_sheet, strip, WATER_COLORS)
import flc2strip  # noqa: E402
import wrl2godot  # noqa: E402
import tempfile  # noqa: E402
import contextlib  # noqa: E402

EXTS = {".png", ".jpg", ".wav", ".ogg", ".ogv", ".json"}
SKIP_DIRS = {".godot", "addons", "tests", "docs"}
SCALES = (1.0, 3.0, 4.0, 4.5)           # Menüs ×4,5, Porträts und Logo ×4, Einstellungen ×3
CENTER_MATCH = 0.995                    # ab hier "gleichwertig": Zellmitten haben die Originalfarbe

# Diese Paletten zuerst probieren: passt eine, steht sie in der Bauliste (einheitlicher, schneller)
PREFERRED_PALETTES = ("MAINPIC",)

# Selbst gemacht (Blender-Renders und Bilder aus grafiken/) – keine Quelle im Original.
OWN = {
    "scenes/game_world/hud/rahmen_4k.png", "scenes/game_world/hud/coordinates/coordinates.png",
    "scenes/game_world/hud/minimap/minimap_up.png", "scenes/game_world/hud/minimap/minimap_down.png",
    "scenes/game_world/hud/unit_info/bottom_center_info.png",
    "scenes/game_world/hud/unit_info/bottom_center_name.png",
    "scenes/game_world/hud/resource_bar/top_bar_left_resourcen.png",
    "scenes/game_world/hud/top_bar/top_bar_center_menu_pause_play.png",
    "scenes/game_world/hud/top_bar/top_bar_center_menu_pause_play_down.png",
    "scenes/game_world/hud/top_bar/top_bar_right_end_turn_down.png",
    "scenes/game_world/hud/top_bar/top_bar_right_turn_end_counter_timer.png",
    "scenes/settings_menu/title_bar.png", "assets/ui/Mapschrim.png", "assets/ui/background.png",
    "scenes/main_menu/logo_remake.png",          # blender/logo_remake.py --menu
    "assets/icon.png", "assets/icon.ico",        # Renes Spiel-Icon (Cyborg-Kopf Messing/Rot)
    "scenes/credits/credits_plus.png",           # Renes vier neue Tanks neben dem Original-CREDITS
    # tools/rocket_sprites.py aus Renes Bildern (Verbindungsstücke aus der Ausbildungshalle, s. Liste)
    "assets/units/sprites/launch_pad.png", "assets/units/sprites/launch_pad_team.png",
    "assets/units/sprites/launch_pad_shadow.png", "assets/units/sprites/launch_pad_lights.png",
    "assets/units/sprites/launch_pad_beacons.png", "assets/units/sprites/satellite_rocket.png",
    "assets/units/sprites/satellite_rocket_team.png", "assets/units/portraits/P_LAUNCH.png",
    "assets/units/portraits/P_SATROC.png", "assets/effects/rocket_launch.png",
}

# Bewusst angenommene Abweichungen: Original per Regel gilt als gleichwertig (Datei -> Grund)
ACCEPTED = {"scenes/game_world/hud/resource_bar/HUD_RAWMaterial.png":
            "Renes übermalte Lücke bleibt weg (Entscheidung 24.11.2026)",
            "scenes/settings_menu/prefs_background.png":
            "Schlitz per Regel statt von Hand gefüllt (Entscheidung 28.11.2026)",
            "scenes/main_menu/BGRSCRNL.png":
            "Fenster und Ecken von Hand ausgeschnitten, per Rechteck nachgebaut (03.12.2026)",
            "scenes/main_menu/BGRSCRNR.png":
            "Fenster und Ecken von Hand ausgeschnitten, per Rechteck nachgebaut (03.12.2026)",
            "scenes/settings_menu/PRFSLIDE.png":
            "ein Punkt von Hand freigestellt (03.12.2026)",
            "scenes/main_menu/MenuLabel.png":
            "von Rene weich vergrößert und Ecken von Hand frei geschnitten (Entscheidung 28.11.2026)"}

# Musik: Datei -> MSC im Original (WAV im .MSC, als Ogg Vorbis umgewandelt)
MUSIC = {"MainSound": "MAIN_MSC.MSC", "win": "WINR_MSC.MSC"}


def md5(path: Path) -> str:
    return hashlib.md5(path.read_bytes()).hexdigest()


def pixels(img: Image.Image) -> np.ndarray:
    """RGBA, die Farbe ganz durchsichtiger Pixel zählt nicht."""
    a = np.asarray(img.convert("RGBA")).copy()
    a[a[..., 3] == 0] = 0
    return a


class Original:
    """Alles, was im Original-Ordner liegt: MAX.RES und lose Dateien (auch Sprachordner)."""

    def __init__(self, root: Path):
        self.root = root
        self.res = ResFile(root / "MAX.RES")
        self.files: dict[str, list[Path]] = defaultdict(list)   # NAME.EXT (groß) -> Pfade
        self.by_md5: dict[str, Path] = {}
        for p in root.rglob("*"):
            if p.is_file() and "out" not in p.relative_to(root).parts:
                self.files[p.name.upper()].append(p)
                if p.suffix.upper() in (".WAV", ".SPW", ".MSC"):            # .MSC = Musik (WAV)
                    self.by_md5.setdefault(md5(p), p)
        self._palettes: list[tuple[str, bytes]] | None = None

    def palettes(self) -> list[tuple[str, bytes]]:
        """Alle Paletten, mit denen ein einfaches Bild exportiert worden sein könnte."""
        if self._palettes is None:
            self._palettes = []
            for name in sorted(self.res.entries, key=lambda n: n not in PREFERRED_PALETTES):
                if self.res.kind(name) == "big":
                    big = decode_big(self.res.raw(name))
                    if big:
                        self._palettes.append((name, normalize_palette(big[4])))
        return self._palettes


def image_spec(name: str, size: tuple[int, int], pal: str | None = None, key: bool = False,
               filter: str = "nearest", **extra) -> dict:
    """Bauanweisung für ein Bild aus MAX.RES (siehe data/asset_recipes.json). pal None = eigene
    Palette des Vollbilds; key = Farbe links oben durchsichtig."""
    spec = {"op": "image", "res": name, "size": size if size == "?" else list(size), "filter": filter}
    if pal:
        spec["pal"] = pal
    if key:
        spec["key"] = True
    spec.update(extra)
    return spec


def try_maxres(orig: Original, name: str, path: Path) -> tuple[str, str, dict | None]:
    """Bild aus MAX.RES nachbauen: Vollbild mit eigener Palette, sonst einfaches Bild mit jeder
    Palette, mit/ohne Ecke als Transparenz, Maßstab 1 oder 4,5."""
    target = Image.open(path)
    want = pixels(target)
    kind = orig.res.kind(name)
    raw = orig.res.raw(name)
    if kind == "big":
        x, y, w, h, pal, px = decode_big(raw)
        base = to_image(w, h, px, normalize_palette(pal))
        for s in SCALES:
            img = base if s == 1.0 else base.resize((round(w * s), round(h * s)), Image.NEAREST)
            if img.size == target.size and np.array_equal(pixels(img), want):
                return "ok", f"maxres big {name} scale {s}", image_spec(name, img.size)
        img = base.resize(target.size, Image.BILINEAR)
        if np.abs(pixels(img).astype(int) - want.astype(int))[..., :3].max() <= 3:
            return ("gleichw.", f"maxres big {name} bilinear auf {target.size[0]}x{target.size[1]}",
                    image_spec(name, target.size, filter="bilinear"))
        score = center_match(base, target)
        if score >= CENTER_MATCH:
            return ("gleichw.", f"maxres big {name} nearest auf {target.size[0]}x{target.size[1]} ({score:.3f})",
                    image_spec(name, target.size))
        return "anders", f"maxres big {name} {w}x{h} -> {target.size} ({score:.3f})", None
    if kind == "simple":
        x, y, w, h, px = decode_simple(raw)
        scales = [s for s in SCALES if (round(w * s), round(h * s)) == target.size]
        for key in (False, True) if scales else ():
            mask = corner_mask(px) if key else None
            for pal_name, pal in orig.palettes():
                img = to_image(w, h, px, pal, mask)
                if scales[0] != 1.0:
                    img = img.resize(target.size, Image.NEAREST)
                if np.array_equal(pixels(img), want):
                    return ("ok", f"maxres simple {name} pal {pal_name} key {key} scale {scales[0]}",
                            image_spec(name, target.size, pal_name, key))
        best, best_pal = 0.0, ""
        for pal_name, pal in orig.palettes():
            score = center_match(to_image(w, h, px, pal), target)
            if score > best:
                best, best_pal = score, pal_name
        if best >= CENTER_MATCH:
            return "gleichw.", (f"maxres simple {name} pal {best_pal} nearest auf "
                                f"{target.size[0]}x{target.size[1]} ({best:.3f})"), \
                image_spec(name, target.size, best_pal, **alpha_rule(orig, name, None, target, cut_for(path).get("cut")),
                           **cut_for(path))
        return "anders", f"maxres simple {name} {w}x{h} -> {target.size} ({best:.3f})", None
    return "gleich?", f"maxres {kind} {name}", None


def has_alpha(img: Image.Image) -> bool:
    return bool((np.asarray(img.convert("RGBA"))[..., 3] < 255).any())


def center_match(src: Image.Image, target: Image.Image) -> float:
    """Anteil der deckenden Zielpixel, die an der Mitte jeder Quellzelle die Quellfarbe haben.
    1.0 = gleiches Bild, nur anders vergrößert (Rundung der Pixelkanten)."""
    w, h = src.size
    a = np.asarray(src.convert("RGBA")).astype(int)
    t = np.asarray(target.convert("RGBA")).astype(int)
    ys = ((np.arange(h) + 0.5) * t.shape[0] / h).astype(int)
    xs = ((np.arange(w) + 0.5) * t.shape[1] / w).astype(int)
    s = t[ys][:, xs]
    vis = s[..., 3] > 128
    if not vis.any():
        return 0.0
    return float((np.abs(s[..., :3] - a[..., :3]).max(-1)[vis] <= 6).mean())


def same_image(a: Path | Image.Image, b: Path) -> bool:
    ia = Image.open(a) if isinstance(a, Path) else a
    ib = Image.open(b)
    return ia.size == ib.size and np.array_equal(pixels(ia), pixels(ib))


def verify_wrl(orig: Original, game: Path, rows: list[dict]) -> None:
    """Karten mit wrl2godot neu erzeugen und Datei für Datei vergleichen."""
    by_map = defaultdict(list)
    for r in rows:
        if r["family"] == "wrl" and r["status"] == "gleich?":
            by_map[Path(r["file"]).parts[2]].append(r)
    for map_id, items in by_map.items():
        with tempfile.TemporaryDirectory() as tmp:
            wrl2godot.convert(orig.files[map_id.upper() + ".WRL"][0], Path(tmp))
            for r in items:
                fname = Path(r["file"]).name
                part = "json" if fname.endswith(".json") else fname.removeprefix(map_id + "_").removesuffix(".png")
                r["recipe"] = {"op": "map", "file": map_id.upper() + ".WRL", "part": part}
                new, old = Path(tmp) / fname, game / r["file"]
                if not new.exists():
                    r["status"] = "anders"; r["how"] += " (nicht erzeugt)"
                elif new.suffix == ".json":
                    r["status"] = "ok" if json.loads(new.read_text()) == json.loads(old.read_text()) else "anders"
                else:
                    r["status"] = "ok" if same_image(new, old) else "anders"


def verify_flc(orig: Original, game: Path, rows: list[dict]) -> None:
    """Jede FLC einmal umwandeln; jede Animation mit der passenden (nach Name, sonst mit allen)
    vergleichen."""
    strips: dict[str, Image.Image] = {}
    with tempfile.TemporaryDirectory() as tmp:
        for name, paths in orig.files.items():
            if name.endswith(".FLC"):
                out = Path(tmp) / (name + ".png")
                try:
                    with open("/dev/null", "w") as null, contextlib.redirect_stdout(null):
                        flc2strip.convert(paths[0], out)
                    strips[name] = Image.open(out).copy()
                except SystemExit:
                    pass
    for r in rows:
        if r["family"] != "flc":
            continue
        named = r["how"].split()[-1] if r["how"].startswith("flc2strip") else ""
        candidates = [named] if named in strips else []
        candidates += [n for n in strips if n != named]
        r["status"] = "anders"
        for name in candidates:
            if same_image(strips[name], game / r["file"]):
                r["status"], r["how"] = "ok", f"flc2strip {name}"
                r["recipe"] = {"op": "flc", "file": name}
                break


def verify_units(orig: Original, game: Path, rows: list[dict], units: dict) -> None:
    """Einheiten-Blätter: Palette (Karten oder MAINPIC), Zellgröße und Versatz suchen, bei denen
    das Farbbild gleich ist; dann Team-, Schatten-, Leucht- und Wassermaske damit prüfen."""
    pals: dict[bytes, str] = {}
    for name, pal in orig.palettes():
        if name in PREFERRED_PALETTES:
            pals.setdefault(pal, name)
    for name, paths in sorted(orig.files.items()):
        if name.endswith(".WRL"):
            try:
                pals.setdefault(WrlFile(paths[0]).palette, name)
            except Exception:
                pass
    for name, pal in orig.palettes():
        pals.setdefault(pal, name)
    groups = defaultdict(dict)
    for r in rows:
        if r["family"] == "unit" and r["status"] == "gleich?":
            stem = Path(r["file"]).stem
            base = stem
            for suffix in ("_shadow", "_team", "_cycle", "_water"):
                base = base.removesuffix(suffix)
            groups[base][stem[len(base):] or "color"] = r
    for base, parts in groups.items():
        res_name = units[base]["res_name"].upper()
        frames = decode_sprites(orig.res.raw(res_name))
        color_row = parts.get("color")
        if not color_row:
            continue
        target = Image.open(game / color_row["file"])
        want = pixels(target)
        found = None
        for n in sorted({len(frames), *range(1, len(frames) + 1)}, reverse=True):
            cols = min(8, n)
            if target.width % cols:
                continue
            cell = target.width // cols
            if target.height != ((n + cols - 1) // cols) * cell:
                continue
            for shift in (0, -1):
                for pal, pal_name in pals.items():
                    f = frames[0]
                    ox, oy = cell // 2 + shift - f.hotspot_x, cell // 2 + shift - f.hotspot_y
                    probe = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
                    try:
                        probe.alpha_composite(to_image(f.width, f.height, f.pixels, pal, f.mask), (ox, oy))
                    except ValueError:
                        continue
                    if np.array_equal(pixels(probe), want[:cell, :cell]):
                        color, mask = unit_sheet(frames[:n], pal, cell, shift=shift)
                        if np.array_equal(pixels(color), want):
                            found = (n, cell, shift, pal, pal_name)
                            break
                if found:
                    break
            if found:
                break
        if not found:
            for r in parts.values():
                r["status"] = "anders"
            continue
        n, cell, shift, pal, pal_name = found
        how = f"unit-sheet {res_name} frames {n} cell {cell} shift {shift} pal {pal_name}"
        color_row["status"], color_row["how"] = "ok", how
        color_row["recipe"] = sheet_spec(res_name, "color", cell, n, shift=shift, pal=pal_name)
        sub = frames[:n]
        made = {"_team": unit_sheet(sub, pal, cell, shift=shift)[1],
                "_cycle": cycle_mask(sub, cell, shift=shift),
                "_water": cycle_mask(sub, cell, shift=shift, colors=WATER_COLORS)}
        for suffix, r in parts.items():
            if suffix == "color":
                continue
            if suffix == "_shadow":
                ok = False
                for sname in ("S_" + res_name, "S_" + res_name[:6]):
                    if sname in orig.res.entries:
                        shadows = decode_shadows(orig.res.raw(sname))[:n]
                        shadow_target = Image.open(game / r["file"])
                        scell = shadow_target.width // min(8, len(shadows))
                        img = shadow_sheet(shadows, scell, shift=shift)
                        if same_image(img, game / r["file"]):
                            ok, r["how"] = True, f"shadow {sname} cell {scell} shift {shift}"
                            r["recipe"] = sheet_spec(sname, "shadow", scell, n, shift=shift)
                            break
                r["status"] = "ok" if ok else "anders"
            else:
                img = made.get(suffix)
                r["status"] = "ok" if img is not None and same_image(img, game / r["file"]) else "anders"
                if r["status"] == "ok":
                    r["how"] = how + " " + suffix
                    r["recipe"] = sheet_spec(res_name, suffix[1:], cell, n, shift=shift, pal=pal_name)


# ---------------------------------------------------------------------------
# Rezepte der Sonderfälle: Datei -> Funktion(Original, Palette) -> Bild
# ---------------------------------------------------------------------------

EMPTY = Frame(1, 1, 0, 0, b"\0", b"\0")


def turret_order(n: int, connectors: int = 4) -> list[int | None]:
    """Türme: Zeile 1 Sockel + Verbindungsstücke (die letzten Bilder), Rest leer; danach der Turm
    (8 Richtungen) und das Feuer-Bild bzw. die Feuer-Bilder."""
    return [0, *range(n - connectors, n), *[None] * (7 - connectors), *range(1, n - connectors)]


def picked(frames: list[Frame], order: list[int | None]) -> list[Frame]:
    return [EMPTY if i is None else frames[i] for i in order]


def sprites(orig, name, first=0, count=None, order=None):
    frames = decode_sprites(orig.res.raw(name))
    frames = frames[first:first + count] if count else frames[first:]
    return picked(frames, order(len(frames))) if order else frames


def shadows(orig, name, count=None, order=None):
    frames = decode_shadows(orig.res.raw(name))
    frames = frames[:count] if count else frames
    return picked(frames, order(len(frames))) if order else frames


# Von Hand ausgeschnittene Bereiche (Zielpixel [x0, y0, x1, y1), Eckradius innen; danach
# durchsichtig) und von Hand
# abgerundete Außenecken (Radius 38 passt am besten)
CUTS = {"scenes/main_menu/BGRSCRNL.png": {"cut": [[37, 37, 640, 985, 24]], "radius": 38, "corners": ["tl", "bl"]},
        "scenes/main_menu/BGRSCRNR.png": {"cut": [[0, 37, 589, 985, 24]], "radius": 38, "corners": ["tr", "br"]}}


def cut_for(path: Path) -> dict:
    for rel, extra in CUTS.items():
        if path.as_posix().endswith(rel):
            return dict(extra)
    return {}


def alpha_rule(orig: Original, name: str, crop: list[int] | None, target: Image.Image,
               cuts: list | None = None) -> dict:
    """Welche Farben des einfachen Bilds im Ziel durchsichtig sind: {} (keine), {"key": True}
    (nur die Farbe links oben) oder {"transparent": [Indizes]} – je Index zählt, ob das Ziel an
    den Mitten seiner Quellpunkte fast überall durchsichtig ist."""
    if not has_alpha(target) or orig.res.kind(name) != "simple":
        return {}
    x, y, w, h, px = decode_simple(orig.res.raw(name))
    idx = np.frombuffer(px, np.uint8).reshape(h, w).astype(int)
    corner = int(idx[0, 0])                                     # key gilt vor dem Ausschnitt
    if crop:
        l, t, r, b = crop
        idx = idx[t:(b if b > 0 else h + b), l:(r if r > 0 else w + r)]
    h, w = idx.shape
    a = np.asarray(target.convert("RGBA"))[..., 3]
    ys = ((np.arange(h) + 0.5) * a.shape[0] / h).astype(int)
    xs = ((np.arange(w) + 0.5) * a.shape[1] / w).astype(int)
    clear = a[ys][:, xs] <= 128
    counted = np.ones_like(clear)
    for x0, y0, x1, y1, *_r in cuts or []:                          # ausgeschnitten: zählt nicht
        counted &= ~(((ys >= y0) & (ys < y1))[:, None] & ((xs >= x0) & (xs < x1))[None, :])
    idx = np.where(counted, idx, -1)
    found = []
    for i in np.unique(idx[clear & counted]):
        here = idx == i
        if clear[here].mean() >= 0.9:
            found.append(int(i))
    if not found:
        return {}
    if found == [corner]:
        return {"key": True}
    return {"transparent": found}


def spec_of(make, target: Image.Image, pal_name: str | None, orig: Original | None = None) -> dict | None:
    """Bauanweisung eines Sonderfall-Rezepts; pal_name = die Palette, mit der es gepasst hat."""
    if isinstance(make, str):                                   # "scale:NAME[:l,t,r,b]"
        parts = make.split(":")
        extra = {}
        if len(parts) > 2:
            extra["crop"] = [int(v) for v in parts[2].split(",")]
        if orig is not None:
            extra.update(alpha_rule(orig, parts[1], extra.get("crop"), target))
        return image_spec(parts[1], target.size, pal_name, **extra)
    spec = getattr(make, "spec", None)
    if spec is None:
        return None
    spec = dict(spec)
    if spec.get("pal") == "?":
        spec["pal"] = pal_name
    if spec.get("size") == "?":
        spec["size"] = list(target.size)
    if spec.get("order") == "turret":
        raw = orig.res.raw(spec["res"])
        n = len(decode_shadows(raw) if spec["layer"] == "shadow" else decode_sprites(raw))
        spec["order"] = [-1 if i is None else i for i in turret_order(n)]
    return spec


def scaled_simple(orig, name, pal, size, crop=None, key=False):
    x, y, w, h, px = decode_simple(orig.res.raw(name))
    img = to_image(w, h, px, pal, corner_mask(px) if key else None)
    return (img.crop(crop) if crop else img).resize(size, Image.NEAREST)


def flood_from_edges(mask: np.ndarray) -> np.ndarray:
    """Alle Punkte von mask, die vom Bildrand aus über mask erreichbar sind (4er-Nachbarschaft)."""
    h, w = mask.shape
    out = np.zeros_like(mask, dtype=bool)
    todo = [(y, x) for y in range(h) for x in (0, w - 1)] + [(y, x) for x in range(w) for y in (0, h - 1)]
    while todo:
        y, x = todo.pop()
        if 0 <= y < h and 0 <= x < w and mask[y, x] and not out[y, x]:
            out[y, x] = True
            todo += [(y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)]
    return out


def big_cutout(name: str, box: tuple[int, int, int, int], clear=None, keep=None):
    """Ausschnitt aus einem Vollbild; optional durchsichtig: von außen alle Farben (Indizes) in
    clear bzw. alle außer keep wegfüllen. Hängt nicht von der Palette ab."""
    def make(orig, pal):
        x, y, w, h, own, px = decode_big(orig.res.raw(name))
        idx = np.frombuffer(px, np.uint8).reshape(h, w)[box[1]:box[3], box[0]:box[2]]
        img = to_image(w, h, px, normalize_palette(own)).convert("RGBA").crop(box)
        if clear is None and keep is None:
            return img
        bg = np.isin(idx, list(clear)) if clear is not None else ~np.isin(idx, list(keep))
        rgba = np.asarray(img).copy()
        rgba[flood_from_edges(bg)] = 0
        return Image.fromarray(rgba, "RGBA")
    make.palette_free = True
    make.spec = image_spec(name, (box[2] - box[0], box[3] - box[1]), crop=list(box))
    if clear is not None:
        make.spec["clear"] = sorted(clear)
    if keep is not None:
        make.spec["keep"] = sorted(keep)
    return make


def big_stretched(name: str, box: tuple[int, int, int, int], size: tuple[int, int], radius: int):
    """Ausschnitt aus einem Vollbild, weich (bilinear) auf size gezogen, Ecken mit radius
    (in Zielpixeln) abgerundet und durchsichtig."""
    def make(orig, pal):
        x, y, w, h, own, px = decode_big(orig.res.raw(name))
        img = to_image(w, h, px, normalize_palette(own)).convert("RGBA").crop(box)
        img = img.resize(size, Image.BILINEAR)
        mask = Image.new("L", size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, size[0] - 1, size[1] - 1), radius, fill=255)
        img.putalpha(mask)
        return img
    make.palette_free = True
    make.spec = image_spec(name, size, filter="bilinear", crop=list(box), radius=radius)
    return make


def big_patched(name: str, holes: list[tuple[int, int, int, int]], scale: int):
    """Vollbild ×scale (nearest); jedes Loch (x0,y0,x1,y1) wird mit dem gleich hohen Streifen direkt
    darunter gefüllt, gespiegelt, damit die Unterkante nahtlos anschließt."""
    def make(orig, pal):
        x, y, w, h, own, px = decode_big(orig.res.raw(name))
        a = np.asarray(to_image(w, h, px, normalize_palette(own)).convert("RGB")).copy()
        for x0, y0, x1, y1 in holes:
            a[y0:y1, x0:x1] = a[y1:y1 + (y1 - y0), x0:x1][::-1]
        return Image.fromarray(a).resize((w * scale, h * scale), Image.NEAREST)
    make.palette_free = True
    make.spec = image_spec(name, "?", holes=[list(hole) for hole in holes])
    return make


def sheet_spec(name: str, layer: str, cell: int, frames: int | None = None, first: int = 0,
               order: list | None = None, cols: int = 8, shift: int = 0, pal: str | None = "?") -> dict:
    """Bauanweisung für ein Blatt: layer color/team/cycle/water (Sprites) oder shadow (S_…).
    frames = Anzahl ab first (None = alle), order = Reihenfolge (-1 = leere Zelle)."""
    spec = {"op": "sheet", "res": name, "layer": layer, "cell": cell}
    if frames is not None:
        spec["frames"] = frames
    if first:
        spec["first"] = first
    if order is not None:                       # "turret": in spec_of aus der Bildzahl berechnet
        spec["order"] = order if isinstance(order, str) else [-1 if i is None else i for i in order]
    if cols != 8:
        spec["cols"] = cols
    if shift:
        spec["shift"] = shift
    if layer != "shadow" and pal:
        spec["pal"] = pal
    return spec


def with_spec(make, spec: dict):
    make.spec = spec
    return make


def recipes() -> dict[str, tuple]:
    """rel. Pfad -> (Familie, Beschreibung, Funktion(orig, pal) -> Image)."""
    r = {}
    sv = "assets/survey/"
    for kind, base in (("raw", "RAWMSK"), ("fuel", "FUELMK"), ("gold", "GOLDMK")):
        names = [f"{base}{i}" for i in range(17)]
        r[f"{sv}{kind}_marks.png"] = ("strip", f"strip {base}0–16, Zelle 64", with_spec(
            lambda o, p, n=names: strip(o.res, n, p), {"op": "strip", "res": names, "cell": 64, "pal": "?"}))
    names = [f"BLDMRK{i}" for i in range(1, 6)]
    r["assets/ui/tapes/build_marks.png"] = ("strip", "strip BLDMRK1–5, Zelle 64", with_spec(
        lambda o, p, n=names: strip(o.res, n, p), {"op": "strip", "res": names, "cell": 64, "pal": "?"}))
    # einfache Sprite-Blätter: (Datei, Sprite, Zelle, Versatz)
    for rel, name, cell, shift in (
            ("assets/effects/hit_explosion", "HITEXPLD", 64, 0), ("assets/effects/land_explosion", "LNDEXPLD", 128, 0),
            ("assets/effects/rocket_smoke", "RKTSMOKE", 64, 0), ("assets/effects/torpedo_bubbles", "TRPBUBLE", 64, 0),
            ("assets/effects/rocket", "ROCKET", 64, 0), ("assets/effects/torpedo", "TORPEDO", 64, 0),
            ("assets/ui/tapes/large_tape", "LRGTAPE", 128, 0), ("assets/ui/tapes/small_tape", "SMLTAPE", 64, 0),
            ("assets/ui/tapes/large_cones", "LRGCONES", 128, 0), ("assets/ui/tapes/small_cones", "SMLCONES", 64, 0),
            ("assets/units/rubble/large_rubble", "LRGRUBLE", 128, 0), ("assets/units/rubble/small_rubble", "SMLRUBLE", 64, 0),
            ("assets/units/slabs/large_slab", "LRGSLAB", 128, -1), ("assets/units/slabs/small_slab", "SMLSLAB", 64, 0)):
        how = f"unit-sheet {name} Zelle {cell}" + (" --large" if shift else "")
        r[rel + ".png"] = ("sheet", how, with_spec(
            lambda o, p, n=name, c=cell, s=shift: unit_sheet(sprites(o, n), p, c, shift=s)[0],
            sheet_spec(name, "color", cell, shift=shift)))
        r[rel + "_team.png"] = ("sheet", how + " _team", with_spec(
            lambda o, p, n=name, c=cell, s=shift: unit_sheet(sprites(o, n), p, c, shift=s)[1],
            sheet_spec(name, "team", cell, shift=shift)))
        r[rel + "_cycle.png"] = ("sheet", how + " _cycle", with_spec(
            lambda o, p, n=name, c=cell, s=shift: cycle_mask(sprites(o, n), c, shift=s),
            sheet_spec(name, "cycle", cell, shift=shift)))
    for rel, name in (("assets/units/rubble/large_rubble_shadow", "S_LRGRBL"),
                      ("assets/units/rubble/small_rubble_shadow", "S_SMLRBL")):
        r[rel + ".png"] = ("sheet", f"shadow {name}", None)          # Zellgröße aus dem Ziel, s. apply_recipes
    # Todesbilder Infanterie/Infiltrator: tools/infantry_death.py
    for name, uid in (("INFANTRY", "infantry"), ("COMMANDO", "infiltrator")):
        d = f"assets/units/sprites/{uid}_death"
        r[d + ".png"] = ("sheet", f"infantry_death.py {name} 168–199 Zelle 256", with_spec(
            lambda o, p, n=name: unit_sheet(sprites(o, n, 168, 32), p, 256)[0],
            sheet_spec(name, "color", 256, 32, 168)))
        r[d + "_team.png"] = ("sheet", f"infantry_death.py {name} _team", with_spec(
            lambda o, p, n=name: unit_sheet(sprites(o, n, 168, 32), p, 256)[1],
            sheet_spec(name, "team", 256, 32, 168)))
    # Türme: umsortiert (turret_order)
    for uid, name, sname in (("gun_turret", "GUNTURRT", "S_GUNTUR"), ("anti_aircraft", "ANTIAIR", "S_ANTIAI"),
                             ("artillery_turret", "ARTYTRRT", "S_ARTYTR"), ("missile_turret", "ANTIMSSL", "S_ANTIMS")):
        d = f"assets/units/sprites/{uid}"
        how = f"unit-sheet {name} Zelle 128, Reihenfolge turret_order"
        r[d + ".png"] = ("sheet", how, with_spec(
            lambda o, p, n=name: unit_sheet(sprites(o, n, order=turret_order), p, 128)[0],
            sheet_spec(name, "color", 128, order="turret")))
        r[d + "_team.png"] = ("sheet", how + " _team", with_spec(
            lambda o, p, n=name: unit_sheet(sprites(o, n, order=turret_order), p, 128)[1],
            sheet_spec(name, "team", 128, order="turret")))
        r[d + "_cycle.png"] = ("sheet", how + " _cycle", with_spec(
            lambda o, p, n=name: cycle_mask(sprites(o, n, order=turret_order), 128),
            sheet_spec(name, "cycle", 128, order="turret")))
        r[d + "_shadow.png"] = ("sheet", f"shadow {sname} Zelle 192, turret_order", with_spec(
            lambda o, p, n=sname: shadow_sheet(shadows(o, n, order=turret_order), 192),
            sheet_spec(sname, "shadow", 192, order="turret")))
    for uid, sname, count, cols in (("awac", "S_AWAC", 8, 8), ("connector", "S_CNCT4W", 6, 6),
                                    ("mobile_anti_aircraft", "S_FLAK", 32, 8)):
        cell = 128 if uid == "connector" else 192
        r[f"assets/units/sprites/{uid}_shadow.png"] = (
            "sheet", f"shadow {sname} erste {count}, Zelle {cell}", with_spec(
                lambda o, p, n=sname, c=count, k=cols, z=cell: shadow_sheet(shadows(o, n, c), z, cols=k),
                sheet_spec(sname, "shadow", cell, count, cols=cols)))
    r["assets/units/game_palette.png"] = ("palette", "Palette von FRAMEPIC als 256×1", with_spec(
        lambda o, p: Image.frombytes("RGB", (256, 1), normalize_palette(decode_big(o.res.raw("FRAMEPIC"))[4])),
        {"op": "palette", "res": "FRAMEPIC"}))
    # Symbole im Einheiten-Infofeld: SI_ (voll) / EI_ (leer), Ecke = transparent
    icons = "scenes/game_world/hud/unit_info/icons/"
    for stem in ("air", "ammo", "fuel", "gold", "hits_b", "hits_r", "hits_y", "land", "power", "raw", "sea",
                 "shots", "speed", "work"):
        for empty in (False, True):
            name = ("EI_" if empty else "SI_") + stem.replace("_", "").upper()
            r[f"{icons}{stem}{'_empty' if empty else ''}.png"] = (
                "maxres", f"maxres simple {name} --key-corner",
                with_spec(lambda o, p, n=name: scaled_simple(o, n, p, decode_simple(o.res.raw(n))[2:4], key=True),
                          image_spec(name, "?", "?", True)))
    # zusammengesetzte oder umbenannte Menübilder
    cd = "scenes/confirm_dialog/"
    for out, name in (("frame", "HELPFRAM"), ("ok_up", "HELPOK_U"), ("ok_dn", "HELPOK_D"),
                      ("cancel_up", "XFRCAN_U"), ("cancel_dn", "XFRCAN_D")):
        r[f"{cd}{out}.png"] = ("maxres", f"maxres simple {name} ×4", "scale:" + name)
    for rel, name in (("scenes/save_load/img/file10_up.png", "FILE10UP"), ("scenes/save_load/img/file10_dn.png", "FILE10DN"),
                      ("scenes/game_menu/game_menu_background.png", "PREFSPIC"),
                      ("scenes/main_menu/SBLNK_UP_0_0.png", "SBLNK_UP"), ("scenes/main_menu/SBLNK_DN_0_0.png", "SBLNK_DN"),
                      ("assets/ui/handpointer_big.png", "HANDPTR")):
        r[rel] = ("maxres", f"maxres {name} auf Zielgröße", "scale:" + name)
    r["scenes/save_load/img/saveload_anim.png"] = ("flc", "flc2strip SAVELOAD.FLC, 10 je Zeile, ×4,5",
                                                   flc_strip("SAVELOAD.FLC", 10))
    r["scenes/settings_menu/MNUDAROD.png"] = ("maxres", "maxres simple MNUDAROD Ausschnitt (2,3)–(25,26) ×3",
                                               "scale:MNUDAROD:2,3,25,26")
    for name, left in (("BARFUEL", 48), ("BARGOLD", 16), ("BARRAW", 16)):
        r[f"scenes/game_world/hud/resource_bar/{name}.png"] = (
            "maxres", f"maxres simple {name} ohne die linken {left} px", f"scale:{name}:{left},0,-0,-0")
    hud = "scenes/game_world/hud/resource_bar/"
    bg = {176, 177, 181, 182, 183, 217, 233, 234}                  # Hintergrund der Symbol-Kästen
    r[hud + "HUD_Fuel.png"] = ("maxres", "ALLOCFRM (489,212) 90×66, Kasten-Hintergrund von außen weg",
                               big_cutout("ALLOCFRM", (489, 212, 579, 278), clear=bg))
    r[hud + "HUD_Gold.png"] = ("maxres", "ALLOCFRM (488,329) 90×65, Kasten-Hintergrund von außen weg",
                               big_cutout("ALLOCFRM", (488, 329, 578, 394), clear=bg))
    r[hud + "HUD_RAWMaterial.png"] = ("maxres", "ALLOCFRM (473,71) 128×102, alles außer den Trägerfarben von außen weg",
                                      big_cutout("ALLOCFRM", (473, 71, 601, 173), keep={180, 205, 206, 207, 209, 212}))
    r["scenes/settings_menu/prefs_background.png"] = (
        "maxres", "PREFSPIC ×3, Titel-Schlitz (101,8)–(298,34) mit dem gespiegelten Streifen darunter gefüllt",
        big_patched("PREFSPIC", [(101, 8, 298, 34)], 3))
    r["scenes/credits/credits_original.png"] = ("maxres", "maxres big CREDITS 1:1 (im Abspann ×4 nearest)", "scale:CREDITS")
    r["scenes/main_menu/MenuLabel.png"] = (
        "maxres", "MAINPIC Titel-Schlitz (229,141)–(412,162) bilinear auf 1167×139, Ecken rund (r 24)",
        big_stretched("MAINPIC", (229, 141, 412, 162), (1167, 139), 24))
    r[hud + "HUD_Mats_frame.png"] = ("maxres", "ALLOCFRM Ausschnitt (168,65) 251×40",
                                     big_cutout("ALLOCFRM", (168, 65, 419, 105)))
    return r


def flc_strip(name: str, cols: int = 0, scale: float = 1.0):
    """FLC als Streifen; mit cols als Raster (cols Bilder je Zeile), dann mit nearest vergrößert."""
    def make(orig, pal):
        with tempfile.TemporaryDirectory() as tmp, open("/dev/null", "w") as null, contextlib.redirect_stdout(null):
            out = Path(tmp) / "strip.png"
            flc2strip.convert(orig.files[name][0], out)
            img = Image.open(out).copy()
        if cols:
            frames, w, h, _ms = flc2strip.flc_info(orig.files[name][0])
            n = img.width // w
            grid = Image.new("RGBA", (cols * w, -(-n // cols) * h))
            for i in range(n):
                grid.paste(img.crop((i * w, 0, (i + 1) * w, h)), ((i % cols) * w, (i // cols) * h))
            img = grid
        return img if scale == 1.0 else img.resize((round(img.width * scale), round(img.height * scale)), Image.NEAREST)
    return with_spec(make, {"op": "flc", "file": name, "cols": cols, "size": "?"} if cols
                     else {"op": "flc", "file": name})


def apply_recipes(orig: Original, game: Path, rows: list[dict]) -> None:
    """Sonderfälle nachbauen: exakt gleich -> ok, an allen Zellmitten gleich -> gleichwertig."""
    table = recipes()
    pals = [("MAINPIC", normalize_palette(decode_big(orig.res.raw("MAINPIC"))[4]))]
    pals += [("CRATER_1.WRL", WrlFile(orig.files["CRATER_1.WRL"][0]).palette)] if "CRATER_1.WRL" in orig.files else []
    pals += orig.palettes()
    for r in rows:
        rel = r["file"]
        if rel in OWN:
            r["family"], r["status"], r["how"] = "eigen", "eigen", "selbst gemacht (grafiken/, Blender)"
            continue
        if Path(rel).stem in MUSIC and MUSIC[Path(rel).stem] in orig.files and r["status"] != "ok":
            r["family"], r["status"] = "music", "gleich?"
            r["how"] = f"umgewandelt aus {MUSIC[Path(rel).stem]}"
        if r["family"] == "music" and r["status"] == "gleich?":
            src = orig.files[r["how"].split()[-1]][0]
            if abs(duration(src) - duration(game / rel)) < 0.1:
                r["status"], r["how"] = "gleichw.", r["how"] + " (Ogg Vorbis, gleiche Länge)"
                r["recipe"] = {"op": "wav", "file": src.name.upper()}   # im Spiel die WAV selbst
            continue
        if rel not in table or r["status"] == "ok":
            continue
        family, how, make = table[rel]
        target = Image.open(game / rel)
        best = 0.0
        big = isinstance(make, str) and orig.res.kind(make.split(":")[1]) == "big"
        once = big or family in ("flc", "palette") or getattr(make, "palette_free", False)  # ohne Palette
        for pal_name, pal in pals[:1] if once else pals:
            try:
                if make is None:                                    # Schutt-Schatten
                    frames = decode_shadows(orig.res.raw(how.split()[-1]))
                    img = shadow_sheet(frames, target.width // min(8, len(frames)))
                    make = with_spec(lambda o, q: None, sheet_spec(how.split()[-1], "shadow",
                                                                   target.width // min(8, len(frames))))
                elif isinstance(make, str):                         # "scale:NAME[:l,t,r,b]"
                    parts = make.split(":")
                    name = parts[1]
                    if orig.res.kind(name) == "big":
                        x, y, w, h, own, px = decode_big(orig.res.raw(name))
                        src = to_image(w, h, px, normalize_palette(own))
                    else:
                        x, y, w, h, px = decode_simple(orig.res.raw(name))
                        src = to_image(w, h, px, pal)
                    if len(parts) > 2:
                        left, top, right, bottom = (int(v) for v in parts[2].split(","))
                        src = src.crop((left, top, right if right > 0 else w + right, bottom if bottom > 0 else h + bottom))
                    img = src.resize(target.size, Image.NEAREST)
                else:
                    img = make(orig, pal)
                    if img is not None and img.size != target.size:       # dann auf Zielgröße, nearest
                        best = max(best, center_match(img, target))
                        img = img.resize(target.size, Image.NEAREST)
            except Exception as ex:                                 # noqa: BLE001
                r["status"], r["how"] = "anders", f"{how} (Fehler: {ex})"
                break
            if img is not None and same_image(img, game / rel):
                r["family"], r["status"], r["how"] = family, "ok", how
                spec = spec_of(make, target, None if big else pal_name, orig)
                if spec:
                    r["recipe"] = spec
                break
            if img is not None and isinstance(make, str):
                best = max(best, center_match(src, target))
            elif img is not None and not best:
                diff = np.abs(pixels(img).astype(int) - pixels(target).astype(int)).max(-1)
                best = max(best, float((diff <= 6).mean()))
        else:
            r["family"] = family
            spec = spec_of(make, target, None if big else pals[0][0], orig)
            if spec:
                r["recipe"] = spec
                if rel in ACCEPTED:
                    spec["accepted"] = ACCEPTED[rel]
            if rel in ACCEPTED:
                r["status"], r["how"] = "gleichw.", f"{how}; {ACCEPTED[rel]} ({best:.3f})"
            elif best >= CENTER_MATCH:
                r["status"], r["how"] = "gleichw.", f"{how} ({best:.3f})"
            elif best > 0.95:
                r["status"], r["how"] = "anders", f"{how}, teils übermalt ({best:.3f})"
            else:
                r["status"], r["how"] = "anders", f"{how} ({best:.3f})"


def duration(path: Path) -> float:
    import subprocess
    out = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0",
                          str(path)], capture_output=True, text=True).stdout
    return float(out.strip() or 0)


def classify(orig: Original, game: Path, path: Path, units: dict) -> tuple:
    rel = path.relative_to(game)
    stem = path.stem
    up = stem.upper()
    ext = path.suffix.lower()
    parts = rel.parts

    if ext in (".wav", ".ogg"):
        h = md5(path)
        if h in orig.by_md5:
            src = orig.by_md5[h].relative_to(orig.root).as_posix()
            return "audio", "ok", f"Kopie von {src}", {"op": "wav", "file": src}
        for cand in (up + ".WAV", up + ".SPW", up.replace("_", "") + ".MSC", up + "_MSC.MSC"):
            if cand in orig.files:
                return ("music" if ext == ".ogg" else "audio"), "gleich?", f"umgewandelt aus {cand}"
        return "audio", "eigen?", ""
    if ext == ".ogv":
        return "movie", "gleich?", "MVE"
    if parts[:2] == ("assets", "maps"):
        map_id = parts[2]
        wrl = map_id.upper() + ".WRL"
        if wrl in orig.files:
            return "wrl", "gleich?", f"wrl2godot {wrl}"
        return "wrl", "eigen?", ""
    if ext == ".json":
        return "", "", ""                                   # sonstige JSON: eigene Daten
    if parts[:3] == ("assets", "units", "sprites"):
        base = stem
        for suffix in ("_shadow", "_team", "_cycle", "_water"):
            base = base.removesuffix(suffix)
        if base in units and units[base].get("res_name", "").upper() in orig.res.entries:
            return "unit", "gleich?", f"unit-sheet {units[base]['res_name']}"
        return "unit", "eigen?", ""
    if parts[:3] == ("assets", "units", "animations"):
        anim = stem.upper() + ".FLC"
        res_name = units.get(stem, {}).get("res_name", "")
        for cand in (anim, res_name.upper() + ".FLC"):
            if cand in orig.files:
                return "flc", "gleich?", f"flc2strip {cand}"
        return "flc", "gleich?", "FLC (Name nicht zugeordnet)"
    if up in orig.res.entries:
        status, how, spec = try_maxres(orig, up, path)
        return "maxres", status, how, spec
    return "eigen?", "eigen?", ""


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("original", type=Path)
    ap.add_argument("game", type=Path)
    ap.add_argument("--json", type=Path, help="Liste je Datei hierhin schreiben")
    ap.add_argument("--manifest", type=Path,
                    help="Bauliste fürs Spiel schreiben (re-m.a.x/data/asset_recipes.json)")
    args = ap.parse_args()

    orig = Original(args.original)
    units = json.loads((args.game / "data" / "units.json").read_text())["units"]
    rows = []
    for path in sorted(args.game.rglob("*")):
        rel = path.relative_to(args.game)
        if not path.is_file() or path.suffix.lower() not in EXTS or SKIP_DIRS & set(rel.parts):
            continue
        family, status, how, *spec = classify(orig, args.game, path, units)
        if family:
            rows.append({"file": str(rel), "family": family, "status": status, "how": how,
                         "bytes": path.stat().st_size})
            if spec and spec[0]:
                rows[-1]["recipe"] = spec[0]

    verify_wrl(orig, args.game, rows)
    verify_flc(orig, args.game, rows)
    verify_units(orig, args.game, rows, units)
    apply_recipes(orig, args.game, rows)
    by = Counter((r["family"], r["status"]) for r in rows)
    print(f"{len(rows)} Dateien\n")
    print(f"{'Familie':<8} {'Status':<8} {'Anzahl':>6}")
    for (fam, st), n in sorted(by.items()):
        print(f"{fam:<8} {st:<8} {n:>6}")
    totals = Counter(r["status"] for r in rows)
    print("\nZusammen:", ", ".join(f"{k} {v}" for k, v in sorted(totals.items())))
    if args.json:
        args.json.write_text(json.dumps(rows, indent=1, ensure_ascii=False))
        print(f"Liste: {args.json}")
    if args.manifest:
        write_manifest(rows, args.manifest, args.game)


def import_uid(file: Path) -> str:
    """UID aus der .import-Datei (Szenen verweisen per uid://), sonst ""."""
    imp = file.with_name(file.name + ".import")
    if imp.exists():
        m = re.search(r'^uid="(uid://[^"]+)"', imp.read_text(), re.M)
        if m:
            return m.group(1)
    return ""


def write_manifest(rows: list[dict], path: Path, game: Path) -> None:
    """Bauliste: je Datei (relativ zu res://) die Anweisung, wie das Spiel sie aus der Original-
    Installation baut. Nur Namen und Zahlen, nichts aus dem Original selbst."""
    files = {}
    for r in rows:
        if "recipe" in r:
            files[r["file"]] = {**r["recipe"], "status": r["status"]}
            if r["file"] in ACCEPTED:
                files[r["file"]]["accepted"] = ACCEPTED[r["file"]]
            uid = import_uid(game / r["file"])
            if uid:
                files[r["file"]]["uid"] = uid
    out = {"_doc": "Erzeugt von tools/asset_inventory.py --manifest; Bauanweisungen fürs Spiel "
                   "(scripts/original/asset_builder.gd). Nicht von Hand ändern.",
           "files": dict(sorted(files.items()))}
    lines = [f" {json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}" for k, v in out["files"].items()]
    path.write_text("{\"_doc\": " + json.dumps(out["_doc"], ensure_ascii=False) + ",\n\"files\": {\n"
                    + ",\n".join(lines) + "\n}}\n")
    print(f"Bauliste: {path} ({len(files)} Dateien)")


if __name__ == "__main__":
    main()
