#!/usr/bin/env python3
"""
retro.py – gibt eigenen Grafiken (z. B. Blender-Renders) den Look von M.A.X.:
  1. auf Original-Pixelgröße verkleinern (÷ --scale, Standard 4,5)
  2. etwas Rauschen dazu (bricht Muster auf, wirkt wie Materialkörnung)
  3. auf die echte M.A.X.-Palette reduzieren, mit Dithering (Körnung wie damals)
  4. optional eine dunkle Kontur um alles, was nicht transparent ist
  5. mit "Nearest" wieder auf die Ausgangsgröße vergrößern (Pixel bleiben scharf)

Transparenz bleibt erhalten, wird aber hart (ganz oder gar nicht), wie im Original.

Beispiele:
  python3 tools/retro.py render.png -o panel.png
  python3 tools/retro.py render.png -o panel.png --outline
  python3 tools/retro.py render.png -o panel.png --scale 1        # "Remaster": scharf, nur Palette
  python3 tools/retro.py render.png -o panel.png --size 1024x96   # Endgröße festlegen
  python3 tools/retro.py *.png --out-dir retro/                   # mehrere auf einmal

Benötigt maxres.py im selben Ordner und original/MAX.RES (oder --res).
"""

from __future__ import annotations

import argparse
import random
import sys
from pathlib import Path

from PIL import Image, ImageChops

sys.path.insert(0, str(Path(__file__).parent))
from maxres import ResFile, WrlFile, decode_big, normalize_palette  # noqa: E402

DEFAULT_RES = Path(__file__).parent.parent / "original" / "MAX.RES"
# Palettenplätze, die gemischt werden dürfen. Ausgelassen: Systemfarben und Platzhalter
# (1–31), Teamfarben und Spezialfarben (32–63), Farbrotation für Wasser (96–127).
DEFAULT_COLORS = "0,64-95,128-255"


def parse_ranges(text: str) -> list[int]:
    """'0,64-95' -> [0, 64, 65, …, 95]"""
    result = []
    for part in text.split(","):
        if "-" in part:
            a, b = part.split("-")
            result.extend(range(int(a), int(b) + 1))
        else:
            result.append(int(part))
    return result


def palette_image(pal: bytes, indices: list[int]) -> Image.Image:
    """Palettenbild nur mit den erlaubten Farben (für Image.quantize)."""
    colors = []
    for i in indices:
        rgb = tuple(pal[i * 3:i * 3 + 3])
        if rgb not in colors:          # doppelte Einträge der Original-Palette weglassen
            colors.append(rgb)
    flat = [c for rgb in colors for c in rgb]
    img = Image.new("P", (1, 1))
    img.putpalette(flat + flat[:3] * (256 - len(colors)))
    return img


def noise_image(size: tuple[int, int], strength: float, seed: int) -> Image.Image:
    """Graues Rauschen um 128 (fester Startwert -> jedes Mal dasselbe Ergebnis)."""
    rng = random.Random(seed)
    data = bytes(max(0, min(255, round(128 + rng.gauss(0, strength)))) for _ in range(size[0] * size[1]))
    return Image.frombytes("L", size, data).convert("RGB")


def retro(img: Image.Image, pal_img: Image.Image, scale: float, size: tuple[int, int] | None,
          dither: bool, outline: tuple[int, int, int] | None, alpha_cut: int,
          noise: float = 0, seed: int = 1) -> Image.Image:
    img = img.convert("RGBA")
    target = size or img.size
    small_size = (max(1, round(target[0] / scale)), max(1, round(target[1] / scale)))
    small = img.resize(small_size, Image.LANCZOS)

    # Transparenz hart machen
    alpha = small.getchannel("A").point(lambda a: 255 if a >= alpha_cut else 0)

    # Farben reduzieren (transparente Pixel stören das Dithering nicht, sie werden danach ausgeblendet)
    mode = Image.Dither.FLOYDSTEINBERG if dither else Image.Dither.NONE
    rgb = small.convert("RGB")
    if noise > 0:
        rgb = ImageChops.add(rgb, noise_image(rgb.size, noise, seed), offset=-128)
    rgb = rgb.quantize(palette=pal_img, dither=mode).convert("RGB")

    out = rgb.convert("RGBA")
    out.putalpha(alpha)

    if outline:
        # Randpixel: deckend, aber mit mindestens einem transparenten Nachbarn
        w, h = out.size
        a = alpha.load()
        px = out.load()
        for y in range(h):
            for x in range(w):
                if a[x, y] == 0:
                    continue
                for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                    nx, ny = x + dx, y + dy
                    if not (0 <= nx < w and 0 <= ny < h) or a[nx, ny] == 0:
                        px[x, y] = (*outline, 255)
                        break

    return out.resize(target, Image.NEAREST)


def main():
    ap = argparse.ArgumentParser(description="Eigene Grafiken im M.A.X.-Look")
    ap.add_argument("inputs", nargs="+", help="PNG-Dateien (z. B. Blender-Renders)")
    ap.add_argument("-o", "--output", help="Ausgabedatei (nur bei einer Eingabe)")
    ap.add_argument("--out-dir", help="Ausgabeordner (bei mehreren Eingaben)")
    ap.add_argument("--scale", type=float, default=4.5,
                    help="Verkleinerung vor der Palette (4.5 = Original-Pixel, 1 = scharf)")
    ap.add_argument("--size", help="Endgröße BREITExHÖHE, z. B. 1024x96 (Standard: wie Eingabe)")
    ap.add_argument("--no-dither", action="store_true", help="ohne Körnung (harte Farbflächen)")
    ap.add_argument("--noise", type=float, default=10, help="Stärke des Rauschens vor dem Reduzieren (0 = aus)")
    ap.add_argument("--seed", type=int, default=1, help="Startwert fürs Rauschen (gleich = gleiches Ergebnis)")
    ap.add_argument("--outline", nargs="?", const="1c1814", metavar="RRGGBB",
                    help="dunkle Kontur um deckende Bereiche (Standard 1c1814)")
    ap.add_argument("--alpha-cut", type=int, default=128, help="ab diesem Alpha gilt ein Pixel als deckend")
    ap.add_argument("--colors", default=DEFAULT_COLORS, help=f"erlaubte Palettenplätze (Standard {DEFAULT_COLORS})")
    ap.add_argument("--res", default=str(DEFAULT_RES), help="Pfad zu MAX.RES")
    ap.add_argument("--wrl", help="Palette aus dieser Karte statt MAINPIC")
    args = ap.parse_args()

    if args.output and len(args.inputs) > 1:
        sys.exit("-o geht nur bei einer Eingabe – sonst --out-dir verwenden")

    if args.wrl:
        pal = WrlFile(args.wrl).palette
    else:
        pal = normalize_palette(decode_big(ResFile(args.res).raw("MAINPIC"))[4])
    pal_img = palette_image(pal, parse_ranges(args.colors))
    size = tuple(int(v) for v in args.size.lower().split("x")) if args.size else None
    outline = tuple(int(args.outline[i:i + 2], 16) for i in (0, 2, 4)) if args.outline else None

    for src in args.inputs:
        src = Path(src)
        if args.output:
            dst = Path(args.output)
        else:
            out_dir = Path(args.out_dir) if args.out_dir else src.parent
            out_dir.mkdir(parents=True, exist_ok=True)
            dst = out_dir / (src.stem + "_retro.png")
        result = retro(Image.open(src), pal_img, args.scale, size, not args.no_dither, outline,
                       args.alpha_cut, args.noise, args.seed)
        result.save(dst)
        print(f"{src.name} -> {dst} ({result.size[0]}x{result.size[1]})")


if __name__ == "__main__":
    main()
