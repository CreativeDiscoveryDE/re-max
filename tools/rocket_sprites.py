#!/usr/bin/env python3
"""Grafiken für Raketenstartplatz und Satelliten-Rakete aus Renes Bildern in grafiken/.

Erzeugt (in re-m.a.x/assets/units/):
  sprites/launch_pad.png          Blatt 8×2 Zellen à 128 px: 0 leer, 1 mit Rakete, 2–9 Verbindungsstücke
  sprites/launch_pad_team.png     leere Teamfarben-Maske (noch keine Teamfarbe)
  sprites/launch_pad_shadow.png   Schatten, Zellen à 192 px
  sprites/satellite_rocket.png    Symbol der Rakete (64 px) fürs Fabrikmenü, dazu _team
  portraits/P_LAUNCH.png          Infobild Startplatz (schräge Ansicht, 1200×960)
  portraits/P_SATROC.png          Infobild Rakete (dasselbe ganze Bild)
  ../effects/rocket_launch.png    freigestellte Rakete (Draufsicht) für die Start-Animation
  sprites/launch_pad_lights.png   gelbe Lichter des leeren Startplatzes (128er-Zelle), blinken beim Bauen
  sprites/launch_pad_beacons.png  Signallampen als runde Punkte (weiß, im Spiel rot bzw. grün eingefärbt)
  Im Blatt (Bild 0) sind die Lichter abgedunkelt – leuchten tun sie über die beiden Ebenen.

Die Verbindungsstücke und ihre Schatten kommen aus dem Blatt der Ausbildungshalle (gleiche Größe).

    python3 tools/rocket_sprites.py
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "grafiken"
UNITS = ROOT / "re-m.a.x" / "assets" / "units"
EMPTY = SRC / "Leerer industrieller Raketenstartplatz.png"
FULL = SRC / "Symmetrischer Raketenstartplatz in der Wüste.png"
SIDE = SRC / "Monumentale Raketenstartrampe im Nebel.png"
CELL = 128
SHADOW_CELL = 192
COLS, ROWS = 8, 2
PAD_PX = 124                       # so groß wird der Startplatz in der 128er-Zelle (wie die Original-Gebäude)
SHADOW_SHIFT = (10, 14)            # Schatten nach rechts unten (wie bei den Original-Gebäuden)
SHADOW_ALPHA_CUT = 128

# Umriss des Startplatzes (Draufsicht 1254 px), linke obere Ecke von oben nach unten – wird gespiegelt
LEFT = [(65, 148), (65, 330), (100, 330), (100, 627)]
CENTER = (626, 620)


def outline() -> list:
    """Umriss als Polygon: Viertel oben links, gespiegelt auf alle vier Ecken."""
    cx, cy = CENTER
    tl = list(reversed(LEFT)) + [(155, 57), (cx, 57)]          # von der Mitte links nach oben zur Mitte oben
    tr = [(2 * cx - x, y) for x, y in reversed(tl)]
    br = [(2 * cx - x, 2 * cy - y) for x, y in tl]
    bl = [(x, 2 * cy - y) for x, y in reversed(tl)]
    return tl + tr + br + bl


def pad_mask(size) -> Image.Image:
    mask = Image.new("L", size, 0)
    ImageDraw.Draw(mask).polygon(outline(), fill=255)
    return mask


def cut_pad(path: Path) -> Image.Image:
    """Startplatz freistellen, auf PAD_PX verkleinern, mittig in eine 128er-Zelle."""
    img = Image.open(path).convert("RGBA")
    img.putalpha(pad_mask(img.size))
    box = img.getbbox()
    img = img.crop(box)
    side = max(img.size)
    square = Image.new("RGBA", (side, side))
    square.paste(img, ((side - img.width) // 2, (side - img.height) // 2))
    small = square.resize((PAD_PX, PAD_PX), Image.LANCZOS)
    a = np.asarray(small).copy()
    a[..., 3] = np.where(a[..., 3] >= 128, 255, 0)     # harte Kante wie die Original-Sprites
    cell = Image.new("RGBA", (CELL, CELL))
    off = (CELL - PAD_PX) // 2
    cell.paste(Image.fromarray(a), (off, off))
    return cell


# Lichter im leeren Startplatz (1254 px): gelb = sehr hell und warm, dünne Kanten fallen durch Öffnen weg;
# rot = Signallampen. Spiegelungen auf den Kugeltanks (Mitte, Radius) sind keine Lichter.
SPECULAR = [((996, 415), 30), ((996, 502), 30), ((270, 745), 30)]
LIGHT_MIN_ALPHA = 40                 # so viel Licht muss in einem 124er-Pixel landen, damit es leuchtet
LIGHT_DIM = 0.35                     # so dunkel sind die Lichter im Blatt (aus)
BEACONS = [(334, 126), (955, 329)]   # Mitte der roten Lampen im leeren Bild (1254 px)
BEACON_RADIUS = 2.4                  # in der 128er-Zelle: rund und so groß wie die Eckleuchten der Fabrik


def light_masks() -> tuple:
    """Masken (L, volle Größe) der gelben Lichter und der roten Lampen."""
    a = np.asarray(Image.open(EMPTY).convert("RGB")).astype(int)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    yellow = Image.fromarray((((r > 225) & (g > 205) & (b > 100)) * 255).astype(np.uint8))
    yellow = np.asarray(yellow.filter(ImageFilter.MinFilter(5)).filter(ImageFilter.MaxFilter(7))) > 0
    yellow &= (r > 180) & (g > 160)
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    for (cx, cy), rad in SPECULAR:
        yellow &= (xx - cx) ** 2 + (yy - cy) ** 2 > rad * rad
    red = Image.fromarray((((r > 190) & (g < 110) & (b < 110)) * 255).astype(np.uint8))
    red = np.asarray(red.filter(ImageFilter.MaxFilter(9))) > 0   # Lampen sind winzig: etwas größer
    return Image.fromarray((yellow * 255).astype(np.uint8)), Image.fromarray((red * 255).astype(np.uint8))


def cut_like_pad(img: Image.Image, resample) -> Image.Image:
    """Wie cut_pad freistellen und verkleinern, aber ohne harte Kante (für Masken)."""
    img = img.convert("RGBA")
    img.putalpha(pad_mask(img.size))
    box = Image.open(EMPTY).convert("RGBA")
    box.putalpha(pad_mask(box.size))
    img = img.crop(box.getbbox())
    side = max(img.size)
    square = Image.new("RGBA", (side, side))
    square.paste(img, ((side - img.width) // 2, (side - img.height) // 2))
    cell = Image.new("RGBA", (CELL, CELL))
    off = (CELL - PAD_PX) // 2
    cell.paste(square.resize((PAD_PX, PAD_PX), resample), (off, off))
    return cell


def light_layer(mask: Image.Image, color: tuple) -> np.ndarray:
    """Maske auf 128er-Zelle: jedes Pixel mit genug Licht leuchtet voll in der Farbe."""
    small = np.asarray(cut_like_pad(Image.merge("RGB", [mask] * 3), Image.BOX))[..., 0]
    on = small >= LIGHT_MIN_ALPHA
    out = np.zeros((CELL, CELL, 4), np.uint8)
    out[on] = color + (255,)
    return out


def to_cell(x: float, y: float) -> tuple:
    """Punkt im Ausgangsbild (1254 px) -> Pixel in der 128er-Zelle (wie cut_pad)."""
    box = Image.new("L", Image.open(EMPTY).size)
    box.paste(pad_mask(box.size))
    left, top, right, bottom = box.getbbox()
    side = max(right - left, bottom - top)
    pad_x = (side - (right - left)) // 2
    pad_y = (side - (bottom - top)) // 2
    k = PAD_PX / side
    off = (CELL - PAD_PX) // 2
    return off + (x - left + pad_x) * k, off + (y - top + pad_y) * k


def beacon_layer() -> np.ndarray:
    """Runde Lampen, weiß mit etwas dunklerem Rand – der Shader-lose Sprite färbt sie per modulate."""
    out = np.zeros((CELL, CELL, 4), np.uint8)
    yy, xx = np.mgrid[0:CELL, 0:CELL]
    for bx, by in BEACONS:
        cx, cy = to_cell(bx, by)
        d = np.hypot(xx + 0.5 - cx, yy + 0.5 - cy)
        disc = d <= BEACON_RADIUS
        shade = np.clip(255 - (d / BEACON_RADIUS) * 70, 185, 255).astype(np.uint8)
        out[disc, 0] = out[disc, 1] = out[disc, 2] = shade[disc]
        out[disc, 3] = 255
    return out


def shadow_of(cell: Image.Image) -> Image.Image:
    alpha = np.asarray(cell)[..., 3] >= SHADOW_ALPHA_CUT
    out = np.zeros((SHADOW_CELL, SHADOW_CELL), bool)
    off = (SHADOW_CELL - CELL) // 2
    for dx in range(0, SHADOW_SHIFT[0] + 1):           # Silhouette, nach rechts unten verschmiert
        dy = round(dx * SHADOW_SHIFT[1] / SHADOW_SHIFT[0])
        out[off + dy:off + dy + CELL, off + dx:off + dx + CELL] |= alpha
    rgba = np.zeros((SHADOW_CELL, SHADOW_CELL, 4), np.uint8)
    rgba[..., 3] = np.where(out, 255, 0)
    return Image.fromarray(rgba)


def frame(sheet: Image.Image, index: int, cell: int) -> Image.Image:
    x, y = index % COLS, index // COLS
    return sheet.crop((x * cell, y * cell, (x + 1) * cell, (y + 1) * cell))


def put(sheet: Image.Image, index: int, cell: int, img: Image.Image) -> None:
    sheet.paste(img, ((index % COLS) * cell, (index // COLS) * cell))


# Rakete in der Draufsicht mit Rakete (1254 px): Umriss von Hand (Spitze, Körper, Booster, Flossen)
ROCKET_POLY = [(627, 414), (649, 430), (665, 465), (666, 570), (685, 572), (687, 640), (685, 680), (665, 685),
               (652, 680), (640, 688), (617, 688), (600, 685), (572, 680), (570, 640), (572, 575), (592, 570),
               (591, 465), (607, 430)]


def cut_rocket() -> Image.Image:
    img = Image.open(FULL).convert("RGBA")
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).polygon(ROCKET_POLY, fill=255)
    img.putalpha(mask.filter(ImageFilter.GaussianBlur(0.8)))
    return img.crop(mask.getbbox())


def main() -> None:
    sprites = UNITS / "sprites"
    hall = Image.open(sprites / "training_hall.png").convert("RGBA")
    hall_shadow = Image.open(sprites / "training_hall_shadow.png").convert("RGBA")

    empty, full = cut_pad(EMPTY), cut_pad(FULL)
    yellow, red = light_masks()
    lights = light_layer(yellow, (255, 236, 150))
    beacons = beacon_layer()
    Image.fromarray(lights).save(sprites / "launch_pad_lights.png")
    Image.fromarray(beacons).save(sprites / "launch_pad_beacons.png")
    e = np.asarray(empty).copy()                         # im Blatt: Lichter aus
    lit = (lights[..., 3] > 0) | (beacons[..., 3] > 0)
    e[lit, :3] = (e[lit, :3] * LIGHT_DIM).astype(np.uint8)
    empty = Image.fromarray(e)
    f = np.asarray(full).copy()                          # mit Rakete: nur unter den Lampen dunkel
    under = beacons[..., 3] > 0
    f[under, :3] = (f[under, :3] * LIGHT_DIM).astype(np.uint8)
    full = Image.fromarray(f)
    sheet = Image.new("RGBA", (COLS * CELL, ROWS * CELL))
    shadows = Image.new("RGBA", (COLS * SHADOW_CELL, ROWS * SHADOW_CELL))
    put(sheet, 0, CELL, empty)
    put(sheet, 1, CELL, full)
    put(shadows, 0, SHADOW_CELL, shadow_of(empty))
    put(shadows, 1, SHADOW_CELL, shadow_of(full))
    for i in range(2, 10):                               # Verbindungsstücke wie bei der Ausbildungshalle
        put(sheet, i, CELL, frame(hall, i, CELL))
        put(shadows, i, SHADOW_CELL, frame(hall_shadow, i, SHADOW_CELL))
    sheet.save(sprites / "launch_pad.png")
    shadows.save(sprites / "launch_pad_shadow.png")
    Image.new("RGBA", sheet.size).save(sprites / "launch_pad_team.png")

    rocket = cut_rocket()
    (UNITS.parent / "effects").mkdir(exist_ok=True)
    big = rocket.resize((rocket.width // 2, rocket.height // 2), Image.LANCZOS)
    big.save(UNITS.parent / "effects" / "rocket_launch.png")
    icon = Image.new("RGBA", (64, 64))
    h = 60
    small = rocket.resize((max(1, round(rocket.width * h / rocket.height)), h), Image.LANCZOS)
    icon.paste(small, ((64 - small.width) // 2, 2), small)
    icon.save(sprites / "satellite_rocket.png")
    Image.new("RGBA", (64, 64)).save(sprites / "satellite_rocket_team.png")

    side = Image.open(SIDE).convert("RGBA")
    portrait = side.resize((1200, 960), Image.LANCZOS)  # Rakete und Startplatz: das ganze Bild
    portrait.save(UNITS / "portraits" / "P_LAUNCH.png")
    portrait.save(UNITS / "portraits" / "P_SATROC.png")
    print("ok")


if __name__ == "__main__":
    main()
