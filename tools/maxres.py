#!/usr/bin/env python3
"""
maxres.py – Lese- und Exportwerkzeug für M.A.X. (1996) Spieldaten.

Unterstützt:
  * MAX.RES  – Ressourcenarchiv (Bilder, Sprites, Texte, Dateiverweise)
  * *.WRL    – Kartendateien (Gelände-Tiles, Minimap, Palette, Geländetypen)

Benötigt: Python 3.9+, Pillow  (pip install pillow)

Beispiele:
  python maxres.py list MAX.RES
  python maxres.py list MAX.RES --type sprite
  python maxres.py info MAX.RES ENGINEER
  python maxres.py export MAX.RES out/ --only ENGINEER CONSTRCT MAINPIC
  python maxres.py export MAX.RES out/ --wrl GREEN_1.WRL
  python maxres.py export MAX.RES out/ --only 'FUELMK*' --key-corner --recolor 2=#00e300
  python maxres.py strip MAX.RES fuel_marks.png FUELMK{0..16} --recolor 2=#00e300
  python maxres.py unit-sheet MAX.RES SURVEYOR surveyor.png --wrl SNOW_1.WRL
  python maxres.py wrl-info GREEN_1.WRL
  python maxres.py wrl-render GREEN_1.WRL green1.png --scale 0.25

Hinweis: Die exportierten Dateien stammen aus deiner eigenen Originalkopie
und sind nur für den Eigengebrauch bzw. zur Entwicklung gedacht.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import struct
import sys
from dataclasses import dataclass
from pathlib import Path

try:
    from PIL import Image
except ImportError:
    sys.exit("Pillow fehlt:  pip install pillow")


# ---------------------------------------------------------------------------
# Paletten
# ---------------------------------------------------------------------------

def normalize_palette(raw: bytes) -> bytes:
    """768 Byte Palette -> 8-Bit RGB.

    VGA-Paletten speichern oft nur 6 Bit pro Kanal (0..63). Ist kein Wert
    größer als 63, wird automatisch auf 0..255 hochgerechnet.
    """
    if len(raw) != 768:
        raise ValueError(f"Palette muss 768 Byte haben, hat {len(raw)}")
    if max(raw) < 64:
        return bytes(min(255, (c << 2) | (c >> 4)) for c in raw)
    return bytes(raw)


# ---------------------------------------------------------------------------
# MAX.RES
# ---------------------------------------------------------------------------

@dataclass
class Entry:
    name: str
    offset: int
    size: int


@dataclass
class Frame:
    width: int
    height: int
    hotspot_x: int
    hotspot_y: int
    pixels: bytes   # Palettenindizes, width*height
    mask: bytes     # 255 = sichtbar, 0 = transparent


class ResFile:
    """Liest das RES0-Archiv.

    Aufbau:
      0  char[4]  "RES0"
      4  uint32   Offset des Inhaltsverzeichnisses
      8  uint32   Größe des Inhaltsverzeichnisses (n * 16)
      Inhaltsverzeichnis: n x { char[8] name, uint32 offset, uint32 size }
    """

    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.data = self.path.read_bytes()
        if self.data[:4] != b"RES0":
            raise ValueError(f"{path}: keine RES0-Datei")
        dir_off, dir_size = struct.unpack_from("<II", self.data, 4)
        self.entries: dict[str, Entry] = {}
        for i in range(dir_size // 16):
            raw_name, off, size = struct.unpack_from("<8sII", self.data, dir_off + i * 16)
            name = raw_name.split(b"\0", 1)[0].decode("latin1")
            if off + size > len(self.data):
                raise ValueError(f"Eintrag {name} zeigt über das Dateiende hinaus")
            self.entries[name] = Entry(name, off, size)

    def raw(self, name: str) -> bytes:
        e = self.entries[name]
        return self.data[e.offset:e.offset + e.size]

    # -- Klassifizierung ----------------------------------------------------

    def kind(self, name: str) -> str:
        v = self.raw(name)
        if len(v) < 4:
            return "data"
        # Dateiverweis: kurzer nullterminierter Dateiname
        if len(v) < 20 and v.endswith(b"\0") and all(32 <= c < 127 for c in v[:-1]) and b"." in v:
            return "fileref"
        # Text/INI
        if v[:1] == b";" or (v[:1] == b"[" and b"\r\n" in v[:40]) or name in ("HELP_ENG", "TIPS"):
            return "text"
        # Einfaches Bild: w, h, x, y, dann w*h Rohpixel
        w, h = struct.unpack_from("<HH", v, 0)
        if w * h > 0 and len(v) == 8 + w * h:
            return "simple"
        # Vollbild mit Palette
        if self._try(lambda: decode_big(v)):
            return "big"
        # Sprite-Set
        if struct.unpack_from("<H", v, 0)[0] > 0 and self._try(lambda: decode_sprites(v)):
            return "sprite"
        return "data"

    @staticmethod
    def _try(fn) -> bool:
        try:
            return bool(fn())
        except Exception:
            return False


def decode_big(v: bytes):
    """Vollbild: int16 x, y, w, h | 768 Byte Palette | RLE-Daten.

    RLE: int16 n. n < 0 -> nächstes Byte (-n)-mal wiederholen,
                  n > 0 -> n Bytes direkt kopieren.
    Gibt (x, y, w, h, palette, pixels) zurück, oder None bei Fehler.
    """
    x, y, w, h = struct.unpack_from("<4h", v, 0)
    if not (0 < w <= 4096 and 0 < h <= 4096):
        return None
    pal = v[8:776]
    p, total = 776, w * h
    out = bytearray()
    while len(out) < total:
        if p + 2 > len(v):
            return None
        n = struct.unpack_from("<h", v, p)[0]
        p += 2
        if n < 0:
            out += bytes([v[p]]) * (-n)
            p += 1
        elif n > 0:
            out += v[p:p + n]
            p += n
        else:
            return None
    if p != len(v) or len(out) != total:
        return None
    return x, y, w, h, pal, bytes(out)


def decode_simple(v: bytes):
    """Einfaches Bild: uint16 w, h, int16 x, y | w*h Rohpixel."""
    w, h, x, y = struct.unpack_from("<HHhh", v, 0)
    return x, y, w, h, v[8:8 + w * h]


def decode_sprites(v: bytes) -> list[Frame]:
    """Sprite-Set (Einheiten, Gebäude).

    uint16 anzahl | uint32 frame_offset[anzahl]
    Frame: int16 w, h, hotspot_x, hotspot_y | uint32 zeilen_offset[h]
    Zeile: wiederholt { uint8 überspringen, uint8 anzahl, anzahl Pixel }
           bis Byte 0xFF.
    """
    n = struct.unpack_from("<H", v, 0)[0]
    offsets = struct.unpack_from(f"<{n}I", v, 2)
    frames = []
    for o in offsets:
        w, h, hx, hy = struct.unpack_from("<4h", v, o)
        if not (0 < w <= 1024 and 0 < h <= 1024):
            raise ValueError("ungültige Framegröße")
        rows = struct.unpack_from(f"<{h}I", v, o + 8)
        px, mask = bytearray(w * h), bytearray(w * h)
        for yy, r in enumerate(rows):
            x, p = 0, r
            while v[p] != 0xFF:
                x += v[p]
                c = v[p + 1]
                p += 2
                if x + c > w:
                    raise ValueError("Zeile läuft über")
                i = yy * w + x
                px[i:i + c] = v[p:p + c]
                mask[i:i + c] = b"\xff" * c
                p += c
                x += c
        frames.append(Frame(w, h, hx, hy, bytes(px), bytes(mask)))
    return frames


# ---------------------------------------------------------------------------
# WRL-Karten
# ---------------------------------------------------------------------------

TERRAIN = {0: "Land", 1: "Wasser", 2: "Küste", 3: "Unpassierbar"}
TILE = 64


class WrlFile:
    """Liest eine M.A.X.-Kartendatei.

    Aufbau (nach bekannter Community-Dokumentation, bitte gegen echte
    Dateien prüfen – siehe check()):
      char[3]  "WRL"
      int16    Version / unbekannt
      int16    Breite, Höhe (in Feldern, typ. 112 x 112)
      uint8    minimap[Breite*Höhe]         Palettenindex je Feld
      int16    karte[Breite*Höhe]           Tile-Index je Feld
      int16    tile_anzahl
      uint8    tiles[tile_anzahl * 64*64]   Pixel je Tile
      uint8    palette[768]
      uint8    gelände[tile_anzahl]         0 Land, 1 Wasser, 2 Küste, 3 blockiert
    """

    def __init__(self, path: str | Path):
        self.path = Path(path)
        d = self.path.read_bytes()
        self.magic = d[:3]
        if self.magic not in (b"WRL", b"DMO"):
            raise ValueError(f"{path}: unbekannte Kartenkennung {self.magic!r}")
        p = 3
        self.version, self.width, self.height = struct.unpack_from("<hhh", d, p)
        p += 6
        cells = self.width * self.height
        self.minimap = d[p:p + cells]; p += cells
        self.map = struct.unpack_from(f"<{cells}h", d, p); p += cells * 2
        self.tile_count = struct.unpack_from("<h", d, p)[0]; p += 2
        tsize = self.tile_count * TILE * TILE
        self.tiles = d[p:p + tsize]; p += tsize
        self.palette_raw = d[p:p + 768]; p += 768
        self.terrain = d[p:p + self.tile_count]; p += self.tile_count
        self._consumed, self._filesize = p, len(d)

    @property
    def palette(self) -> bytes:
        return normalize_palette(self.palette_raw)

    def check(self) -> list[str]:
        """Plausibilitätsprüfung – leere Liste = alles stimmig."""
        problems = []
        if self._consumed != self._filesize:
            problems.append(f"Gelesen {self._consumed} Byte, Datei hat {self._filesize} Byte")
        if self.map and max(self.map) >= self.tile_count:
            problems.append(f"Karte verweist auf Tile {max(self.map)}, es gibt nur {self.tile_count}")
        if self.terrain and max(self.terrain) > 3:
            problems.append(f"Unbekannter Geländetyp {max(self.terrain)}")
        return problems

    def tile_image(self, idx: int) -> Image.Image:
        t = self.tiles[idx * TILE * TILE:(idx + 1) * TILE * TILE]
        im = Image.frombytes("P", (TILE, TILE), t)
        im.putpalette(self.palette)
        return im

    def render(self, scale: float = 1.0) -> Image.Image:
        size = max(1, round(TILE * scale))
        cache = {}
        out = Image.new("RGB", (self.width * size, self.height * size))
        for y in range(self.height):
            for x in range(self.width):
                t = self.map[y * self.width + x]
                if t not in cache:
                    im = self.tile_image(t).convert("RGB")
                    cache[t] = im if size == TILE else im.resize((size, size), Image.LANCZOS)
                out.paste(cache[t], (x * size, y * size))
        return out

    def render_minimap(self) -> Image.Image:
        im = Image.frombytes("P", (self.width, self.height), self.minimap)
        im.putpalette(self.palette)
        return im.convert("RGB")


# ---------------------------------------------------------------------------
# Export
# ---------------------------------------------------------------------------

def corner_mask(px: bytes) -> bytes:
    """Maske für "simple"-Bilder: Der Palettenindex des Pixels links oben gilt
    als transparent (so stellt das Original z. B. die Rohstoff-Markierungen frei)."""
    key = px[0]
    return bytes(0 if p == key else 255 for p in px)


def recolor_palette(pal: bytes, recolor: dict[int, tuple[int, int, int]] | None) -> bytes:
    """Ersetzt einzelne Paletteneinträge, z. B. {2: (0, 227, 0)} – für Indizes,
    die das Spiel erst zur Laufzeit setzt (Falschfarben im Export)."""
    if not recolor:
        return pal
    p = bytearray(pal)
    for idx, rgb in recolor.items():
        p[idx * 3:idx * 3 + 3] = bytes(rgb)
    return bytes(p)


def parse_recolor(items: list[str] | None) -> dict[int, tuple[int, int, int]]:
    """'2=#00e300' -> {2: (0, 227, 0)}"""
    out = {}
    for item in items or []:
        idx, color = item.split("=", 1)
        color = color.lstrip("#")
        out[int(idx)] = tuple(int(color[i:i + 2], 16) for i in (0, 2, 4))
    return out


def to_image(w, h, px, pal, mask=None) -> Image.Image:
    im = Image.frombytes("P", (w, h), px)
    im.putpalette(pal)
    if mask is None:
        return im.convert("RGB")
    im = im.convert("RGBA")
    im.putalpha(Image.frombytes("L", (w, h), mask))
    return im


def sprite_sheet(frames: list[Frame], pal: bytes, cols: int = 8) -> Image.Image:
    cell = max(max(f.width, f.height) for f in frames) * 2
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        im = to_image(f.width, f.height, f.pixels, pal, f.mask)
        sheet.alpha_composite(im, ((i % cols) * cell + cell // 2 - f.hotspot_x,
                                   (i // cols) * cell + cell // 2 - f.hotspot_y))
    return sheet


TEAM_COLORS = range(32, 40)   # Palettenplätze der Teamfarbe (hell -> dunkel)


def unit_sheet(frames: list[Frame], pal: bytes, cell: int = 64,
               cols: int = 8, shift: int = 0) -> tuple[Image.Image, Image.Image]:
    """Einheiten-Sprite als Raster gleich großer Zellen, Hotspot jeweils in der Zellmitte
    (+ shift; 2×2-Gebäude: -1, denn das Original setzt ihren Mittelpunkt auf Feld·64 + 63).

    Liefert (farbe, teammaske). Die Maske ist dort deckend, wo das Original die
    Teamfarbe (Index 32–39) nutzt; ihr Grauwert ist die Helligkeit dieser Abstufung.
    So kann ein Shader jede Einheit in ihrer Teamfarbe einfärben.
    """
    cols = min(cols, len(frames))
    rows = (len(frames) + cols - 1) // cols
    color = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    mask = Image.new("RGBA", color.size, (0, 0, 0, 0))
    # Helligkeit je Teamfarben-Index, relativ zum hellsten (aus dem Grünkanal)
    greens = {i: pal[i * 3 + 1] for i in TEAM_COLORS}
    brightest = max(greens.values()) or 1
    for n, f in enumerate(frames):
        if f.width > cell or f.height > cell:
            raise ValueError(f"Frame {n} ({f.width}x{f.height}) passt nicht in {cell}px")
        ox = (n % cols) * cell + cell // 2 + shift - f.hotspot_x
        oy = (n // cols) * cell + cell // 2 + shift - f.hotspot_y
        color.alpha_composite(to_image(f.width, f.height, f.pixels, pal, f.mask), (ox, oy))
        m = Image.new("RGBA", (f.width, f.height), (0, 0, 0, 0))
        for i, (p, vis) in enumerate(zip(f.pixels, f.mask)):
            if vis and p in greens:
                g = round(greens[p] * 255 / brightest)
                m.putpixel((i % f.width, i // f.width), (g, g, g, 255))
        mask.alpha_composite(m, (ox, oy))
    return color, mask


CYCLE_COLORS = range(9, 31)   # Palettenplätze, deren Farben im Spiel rotieren (Leuchten, Blinken)
WATER_COLORS = range(96, 128)  # Wasserfarben der Karte (je Welt anders, rotieren): U-Boot, Truppentransporter


def cycle_mask(frames: list[Frame], cell: int = 64, cols: int = 8, shift: int = 0,
               colors=CYCLE_COLORS) -> Image.Image | None:
    """Maske der rotierenden Farben: R = Paletten-Index/255, deckend nur dort.
    Ein Shader liest den Index und färbt ihn mit der gerade rotierten Palette ein.
    None, wenn keine solchen Pixel vorkommen. colors=WATER_COLORS: Wassermaske."""
    cols = min(cols, len(frames))
    rows = (len(frames) + cols - 1) // cols
    mask = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    found = False
    for n, f in enumerate(frames):
        ox = (n % cols) * cell + cell // 2 + shift - f.hotspot_x
        oy = (n // cols) * cell + cell // 2 + shift - f.hotspot_y
        for i, (p, vis) in enumerate(zip(f.pixels, f.mask)):
            if vis and p in colors:
                x, y = ox + i % f.width, oy + i // f.width
                if 0 <= x < mask.width and 0 <= y < mask.height:
                    mask.putpixel((x, y), (p, 0, 0, 255))
                    found = True
    return mask if found else None


def decode_shadows(v: bytes) -> list[Frame]:
    """Schatten-Daten (S_<name>): wie ein Sprite-Set, aber jede Zeile besteht nur aus
    Paaren (überspringen, Länge) bis 0xFF – ohne Farbwerte. Liefert Frames mit Maske."""
    n = struct.unpack_from("<H", v, 0)[0]
    offsets = struct.unpack_from(f"<{n}I", v, 2)
    frames = []
    for o in offsets:
        w, h, hx, hy = struct.unpack_from("<4h", v, o)
        rows = struct.unpack_from(f"<{h}I", v, o + 8)
        mask = bytearray(w * h)
        for yy, r in enumerate(rows):
            x, p = 0, r
            while v[p] != 0xFF:
                x += v[p]
                c = v[p + 1]
                p += 2
                mask[yy * w + x:yy * w + min(w, x + c)] = b"\xff" * (min(w, x + c) - x)
                x += c
        frames.append(Frame(w, h, hx, hy, bytes(w * h), bytes(mask)))
    return frames


def shadow_sheet(frames: list[Frame], cell: int, cols: int = 8, shift: int = 0) -> Image.Image:
    """Schatten als schwarze Silhouetten im Raster, Hotspot in der Zellmitte."""
    cols = min(cols, len(frames))
    rows = (len(frames) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell, rows * cell), (0, 0, 0, 0))
    for n, f in enumerate(frames):
        im = Image.new("RGBA", (f.width, f.height), (0, 0, 0, 0))
        im.putalpha(Image.frombytes("L", (f.width, f.height), f.mask))
        sheet.alpha_composite(im, ((n % cols) * cell + cell // 2 + shift - f.hotspot_x,
                                   (n // cols) * cell + cell // 2 + shift - f.hotspot_y))
    return sheet


def strip(res: ResFile, names: list[str], pal: bytes, cell: int = 64) -> Image.Image:
    """Setzt 'simple'-Bilder nebeneinander in gleich große Zellen, jeweils mit dem
    Hotspot (x, y des Bildes) in der Zellmitte. Transparent = Farbe links oben."""
    sheet = Image.new("RGBA", (len(names) * cell, cell), (0, 0, 0, 0))
    for i, name in enumerate(names):
        x, y, w, h, px = decode_simple(res.raw(name))
        im = to_image(w, h, px, pal, corner_mask(px))
        sheet.alpha_composite(im, (i * cell + cell // 2 - x, cell // 2 - y))
    return sheet


def scaled(img: Image.Image, scale: float) -> Image.Image:
    """Mit "nächster Nachbar" vergrößern (Pixelkanten bleiben scharf), 1.0 = unverändert."""
    if scale == 1.0:
        return img
    return img.resize((round(img.width * scale), round(img.height * scale)), Image.NEAREST)


def export(res: ResFile, outdir: Path, pal: bytes, patterns: list[str] | None,
           key_corner: bool = False, scale: float = 1.0):
    outdir.mkdir(parents=True, exist_ok=True)
    manifest = {}
    names = [n for n in res.entries
             if not patterns or any(fnmatch.fnmatch(n, p.upper()) for p in patterns)]
    for name in names:
        kind = res.kind(name)
        v = res.raw(name)
        info = {"type": kind, "size": len(v)}
        try:
            if kind == "big":
                x, y, w, h, own_pal, px = decode_big(v)
                scaled(to_image(w, h, px, normalize_palette(own_pal)), scale).save(outdir / f"{name}.png")
                info.update(x=x, y=y, width=w, height=h, palette="eigene")
            elif kind == "simple":
                x, y, w, h, px = decode_simple(v)
                mask = corner_mask(px) if key_corner else None
                scaled(to_image(w, h, px, pal, mask), scale).save(outdir / f"{name}.png")
                info.update(x=x, y=y, width=w, height=h)
            elif kind == "sprite":
                frames = decode_sprites(v)
                d = outdir / name
                d.mkdir(exist_ok=True)
                for i, f in enumerate(frames):
                    to_image(f.width, f.height, f.pixels, pal, f.mask).save(d / f"{name}_{i:02d}.png")
                sprite_sheet(frames, pal).save(outdir / f"{name}_sheet.png")
                info["frames"] = [{"width": f.width, "height": f.height,
                                   "hotspot_x": f.hotspot_x, "hotspot_y": f.hotspot_y}
                                  for f in frames]
            elif kind == "text":
                (outdir / f"{name}.txt").write_text(v.decode("cp437"), encoding="utf-8")
            elif kind == "fileref":
                info["file"] = v.rstrip(b"\0").decode("ascii")
            else:
                (outdir / f"{name}.bin").write_bytes(v)
        except Exception as ex:
            info["error"] = str(ex)
            (outdir / f"{name}.bin").write_bytes(v)
        manifest[name] = info
    (outdir / "manifest.json").write_text(json.dumps(manifest, indent=1, ensure_ascii=False),
                                          encoding="utf-8")
    counts = {}
    for i in manifest.values():
        counts[i["type"]] = counts.get(i["type"], 0) + 1
    print(f"{len(manifest)} Einträge exportiert nach {outdir}:",
          ", ".join(f"{k}={c}" for k, c in sorted(counts.items())))
    errors = [n for n, i in manifest.items() if "error" in i]
    if errors:
        print(f"Fehler bei {len(errors)} Einträgen (als .bin gespeichert):", ", ".join(errors[:20]))


# ---------------------------------------------------------------------------
# Kommandozeile
# ---------------------------------------------------------------------------

def pick_palette(res: ResFile, args) -> tuple[bytes, str]:
    if getattr(args, "wrl", None):
        return WrlFile(args.wrl).palette, f"Karte {args.wrl}"
    src = getattr(args, "palette_from", None) or "MAINPIC"
    big = decode_big(res.raw(src))
    if not big:
        sys.exit(f"{src} ist kein Vollbild mit Palette")
    return normalize_palette(big[4]), f"Ressource {src}"


def main():
    ap = argparse.ArgumentParser(description="M.A.X. MAX.RES / WRL Werkzeug")
    sub = ap.add_subparsers(dest="cmd", required=True)

    s = sub.add_parser("list", help="Alle Einträge auflisten")
    s.add_argument("res")
    s.add_argument("--type", choices=["big", "simple", "sprite", "text", "fileref", "data"])

    s = sub.add_parser("info", help="Details zu einem Eintrag")
    s.add_argument("res"); s.add_argument("name")

    s = sub.add_parser("export", help="Einträge exportieren")
    s.add_argument("res"); s.add_argument("outdir")
    s.add_argument("--only", nargs="+", help="Namen oder Muster, z.B. ENGINEER 'P_*'")
    s.add_argument("--wrl", help="Palette aus dieser Karte verwenden (empfohlen für Einheiten)")
    s.add_argument("--palette-from", help="Palette aus diesem Vollbild verwenden (Standard MAINPIC)")
    s.add_argument("--key-corner", action="store_true",
                   help="Bei 'simple'-Bildern die Farbe links oben transparent machen")
    s.add_argument("--recolor", nargs="+", metavar="INDEX=#RRGGBB",
                   help="Paletteneintrag ersetzen, z. B. 2=#00e300")
    s.add_argument("--scale", type=float, default=1.0,
                   help="Bilder vergrößern ('nächster Nachbar'), z. B. 4.5 für Menüs (480 × 4,5 = 2160)")

    s = sub.add_parser("strip", help="Mehrere 'simple'-Bilder als Streifen (z. B. Rohstoff-Markierungen)")
    s.add_argument("res"); s.add_argument("png")
    s.add_argument("names", nargs="+", help="Bildnamen in Reihenfolge, z. B. FUELMK0 FUELMK1 …")
    s.add_argument("--cell", type=int, default=64, help="Zellgröße in Pixeln (Standard 64 = ein Feld)")
    s.add_argument("--wrl", help="Palette aus dieser Karte verwenden")
    s.add_argument("--palette-from", help="Palette aus diesem Vollbild verwenden (Standard MAINPIC)")
    s.add_argument("--recolor", nargs="+", metavar="INDEX=#RRGGBB",
                   help="Paletteneintrag ersetzen, z. B. 2=#00e300")

    s = sub.add_parser("unit-sheet", help="Einheiten-Sprite als Raster + Teamfarben-Maske")
    s.add_argument("res"); s.add_argument("name"); s.add_argument("png")
    s.add_argument("--cell", type=int, default=64, help="Zellgröße (Standard 64 = ein Feld, 128 für 2×2-Gebäude)")
    s.add_argument("--frames", type=int, help="nur die ersten N Bilder (z. B. 16 = alle Clans der Mining-Station)")
    s.add_argument("--shadow", help="Schatten-Ressource (z. B. S_MINING) -> <png>_shadow.png")
    s.add_argument("--shadow-cell", type=int, help="Zellgröße der Schatten (Standard: cell + 64, Schatten ragen über)")
    s.add_argument("--large", action="store_true",
                   help="2×2-Gebäude (auch große Platte): Mittelpunkt 1 px links oben wie im Original (Feld·64 + 63)")
    s.add_argument("--wrl", help="Palette aus dieser Karte verwenden (empfohlen)")
    s.add_argument("--palette-from", help="Palette aus diesem Vollbild verwenden (Standard MAINPIC)")

    s = sub.add_parser("wrl-info", help="Karteninfo und Plausibilitätsprüfung")
    s.add_argument("wrl")

    s = sub.add_parser("wrl-render", help="Karte als PNG rendern")
    s.add_argument("wrl"); s.add_argument("png")
    s.add_argument("--scale", type=float, default=0.25, help="1.0 = Originalgröße (sehr groß)")
    s.add_argument("--minimap", action="store_true", help="Nur die Minimap rendern")
    s.add_argument("--tiles", help="Zusätzlich alle Tiles in diesen Ordner exportieren")

    args = ap.parse_args()

    if args.cmd in ("list", "info", "export", "strip", "unit-sheet"):
        res = ResFile(args.res)

    if args.cmd == "list":
        for n, e in res.entries.items():
            k = res.kind(n)
            if args.type and k != args.type:
                continue
            extra = ""
            if k == "fileref":
                extra = res.raw(n).rstrip(b"\0").decode()
            print(f"{n:<10} {k:<8} {e.size:>9}  {extra}")

    elif args.cmd == "info":
        name = args.name.upper()
        v, k = res.raw(name), res.kind(name)
        print(f"{name}: Typ {k}, {len(v)} Byte, Offset {res.entries[name].offset}")
        if k == "big":
            x, y, w, h, _, _ = decode_big(v); print(f"  {w}x{h} bei ({x},{y}), eigene Palette")
        elif k == "simple":
            x, y, w, h, _ = decode_simple(v); print(f"  {w}x{h} bei ({x},{y})")
        elif k == "sprite":
            for i, f in enumerate(decode_sprites(v)):
                print(f"  Frame {i:2}: {f.width}x{f.height}, Hotspot ({f.hotspot_x},{f.hotspot_y})")
        elif k in ("text", "fileref"):
            print(v[:500].decode("cp437"))
        else:
            print("  Hex:", v[:64].hex(" "))

    elif args.cmd == "export":
        pal, src = pick_palette(res, args)
        print(f"Palette: {src}")
        pal = recolor_palette(pal, parse_recolor(args.recolor))
        export(res, Path(args.outdir), pal, args.only, args.key_corner, args.scale)

    elif args.cmd == "strip":
        pal, src = pick_palette(res, args)
        print(f"Palette: {src}")
        pal = recolor_palette(pal, parse_recolor(args.recolor))
        strip(res, [n.upper() for n in args.names], pal, args.cell).save(args.png)
        print(f"Gespeichert: {args.png} ({len(args.names)} Zellen à {args.cell} px)")

    elif args.cmd == "unit-sheet":
        pal, src = pick_palette(res, args)
        print(f"Palette: {src}")
        frames = decode_sprites(res.raw(args.name.upper()))
        if args.frames:
            frames = frames[:args.frames]
        shift = -1 if args.large else 0
        color, mask = unit_sheet(frames, pal, args.cell, shift=shift)
        out = Path(args.png)
        mask_path = out.with_name(out.stem + "_team" + out.suffix)
        color.save(out)
        mask.save(mask_path)
        print(f"Gespeichert: {out} + {mask_path.name} ({len(frames)} Bilder à {args.cell} px)")
        cycle = cycle_mask(frames, args.cell, shift=shift)
        if cycle:
            cycle.save(out.with_name(out.stem + "_cycle" + out.suffix))
            print(f"  + {out.stem}_cycle{out.suffix} (rotierende Farben)")
        water = cycle_mask(frames, args.cell, shift=shift, colors=WATER_COLORS)
        if water:
            water.save(out.with_name(out.stem + "_water" + out.suffix))
            print(f"  + {out.stem}_water{out.suffix} (Wasserfarben der Karte)")
        if args.shadow:
            shadows = decode_shadows(res.raw(args.shadow.upper()))[:len(frames)]
            cell = args.shadow_cell or args.cell + 64
            shadow_sheet(shadows, cell, shift=shift).save(out.with_name(out.stem + "_shadow" + out.suffix))
            print(f"  + {out.stem}_shadow{out.suffix} ({len(shadows)} Schatten à {cell} px)")

    elif args.cmd == "wrl-info":
        w = WrlFile(args.wrl)
        print(f"{w.path.name}: Kennung {w.magic.decode()}, {w.width}x{w.height} Felder, "
              f"{w.tile_count} Tiles, Version {w.version}")
        counts = {}
        for t in w.terrain:
            counts[TERRAIN.get(t, t)] = counts.get(TERRAIN.get(t, t), 0) + 1
        print("Geländetypen der Tiles:", counts)
        problems = w.check()
        print("Prüfung: OK" if not problems else "Prüfung: PROBLEME\n  " + "\n  ".join(problems))

    elif args.cmd == "wrl-render":
        w = WrlFile(args.wrl)
        for p in w.check():
            print("Warnung:", p)
        (w.render_minimap() if args.minimap else w.render(args.scale)).save(args.png)
        print(f"Gespeichert: {args.png}")
        if args.tiles:
            d = Path(args.tiles); d.mkdir(parents=True, exist_ok=True)
            for i in range(w.tile_count):
                w.tile_image(i).save(d / f"tile_{i:04d}.png")
            print(f"{w.tile_count} Tiles nach {d}")


if __name__ == "__main__":
    main()
