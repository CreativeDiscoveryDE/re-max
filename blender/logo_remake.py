"""
logo_remake.py – erzeugt einen eigenen 3D-Schriftzug "re-M.A.X" im Blender.

Angelehnt an den M.A.X.-Look (blockige Metall-Buchstaben), aber ein eigener
Nachbau: Russo One, extrudiert mit Kantenrundung, Messing-Verlauf
(dunkel unten -> hell oben) aus der Palette in max_look.py; "re-" in weinrotem
Metallic-Lack. Genau von vorn, ohne Hintergrund (PNG mit Alpha).

Benutzung in Blender:  Tab "Scripting" -> Datei öffnen -> "Run Script" (▶)
Oder ohne Oberfläche:
  blender -b --python blender/logo_remake.py -- --text "re-M.A.X"

Ergebnis (neben dem Script):
  LogoRemake.blend          – fertige Szene, Text-Objekt "Logo" bleibt editierbar
  logo_remake_preview.png   – gerendertes Vorschau-Bild (Cycles, CPU)

Blender 4.0 oder neuer. Schriftart: RussoOne-Regular.ttf neben dem Script
(wird in die .blend gepackt; Russo One steht unter der SIL Open Font License, OFL-RussoOne.txt).
"""

import argparse
import math
import os
import sys

import bpy
from mathutils import Vector

# --- Einstellungen -------------------------------------------------------------------

TEXT = "re-M.A.X"                 # Standard-Schriftzug, per --text änderbar
FONT_FILE = "RussoOne-Regular.ttf" # liegt neben diesem Script (SIL Open Font License)
TARGET_WIDTH = 8.0                # Breite des Schriftzugs in Blender-Einheiten
PREVIEW_SIZE = (2138, 587)        # Platz des Logos oben im Startmenü (4K)
# Menü-Hintergrund (Renes eigenes Bild): spiegelt sich in der Schrift und fängt den Schatten
MENU_BACKGROUND = "../re-m.a.x/assets/ui/background.png"
MENU_SIZE = (3840, 2160)          # Menü in 4K; das Logo sitzt oben mittig, 10 px vom Rand
MENU_LOGO_TOP = 10
OUTPUT_PNG = "../re-m.a.x/scenes/main_menu/logo_remake.png"
PREFIX = "re-"                    # dieser Anfang wird weinrot lackiert
PREVIEW_SAMPLES = 48

# Messing-Palette wie in max_look.py (sRGB-Hex)
BRASS_DARK, BRASS, BRASS_LIGHT = "#6e5328", "#a8844a", "#d6b67c"
BRASS_TOP = "#e8cd8f"             # extra heller Verlauf oben
WORLD_COLOR = "#7a6e5c"           # mittlerer Farbton des Menü-Hintergrunds           # dunkle Umgebung: satte Spiegelungen (Hintergrund ist durchsichtig)
GROUND_COLOR = "#cfc9bd"
# Weinrot wie ein lackierter Metallpanzer: dunkler Grund, heller Verlauf oben, Klarlack
RED_DARK, RED, RED_LIGHT = "#3e060d", "#7a0e1a", "#a8222f"
STEEL = "#9a958c"                 # blankes Metall unter abgeschabtem Lack
DIRT_COLOR = "#2c2418"            # Staub und Ruß in den Ecken


def linear(hex_color: str) -> tuple:
    """sRGB-Hex -> lineare RGBA-Werte, wie Blender sie in Farbfeldern erwartet."""
    h = hex_color.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--text", default=TEXT)
    p.add_argument("--out", default=os.path.dirname(os.path.abspath(__file__)))
    p.add_argument("--menu", action="store_true", help="Bild im Menüformat rendern (Wand, Schatten)")
    p.add_argument("--font", default=FONT_FILE, help="Schriftdatei (absolut oder neben dem Script)")
    p.add_argument("--png", default=None, help="Zieldatei statt OUTPUT_PNG (nur mit --menu)")
    return p.parse_args(argv)


# --- Szene ----------------------------------------------------------------------------

def make_logo_text(text: str, font_path: str) -> bpy.types.Object:
    cu = bpy.data.curves.new("LogoText", "FONT")
    cu.body = text
    if font_path and os.path.exists(font_path):
        cu.font = bpy.data.fonts.load(font_path)
    cu.align_x = "CENTER"
    cu.align_y = "CENTER"
    cu.size = 1.0
    cu.extrude = 0.16
    cu.bevel_depth = 0.03
    cu.bevel_resolution = 4
    cu.resolution_u = 12
    cu.space_character = 1.02
    obj = bpy.data.objects.new("Logo", cu)
    bpy.context.scene.collection.objects.link(obj)
    obj.rotation_euler = (math.radians(90), 0, 0)   # Front auf -Y (Kamera)
    return obj


def make_brass_material() -> bpy.types.Material:
    """Messing: vertikaler Verlauf dunkel->hell + feine Körnung, metallisch."""
    mat = make_metal_material("MAX_Messing_Logo", (BRASS_DARK, BRASS, BRASS_LIGHT, BRASS_TOP),
                              rough=(0.30, 0.52), coat=0.05, aniso=0.45, bump=0.05)
    return add_wear_and_dirt(mat, wear=0.0, dirt=0.85)


def make_red_material() -> bpy.types.Material:
    """Weinroter Lack auf einer Panzerplatte: satt, halbmatt, an den Kanten abgeschabt."""
    mat = make_metal_material("MAX_Weinrot_Logo", (RED_DARK, RED, RED_LIGHT, RED_LIGHT),
                              rough=(0.40, 0.55), coat=0.15, aniso=0.0, bump=0.02)
    return add_wear_and_dirt(mat, wear=1.0, dirt=0.6)


def add_wear_and_dirt(mat, wear, dirt):
    """Gebrauchsspuren: Schmutz in Ecken und Vertiefungen (Ambient Occlusion), abgeschabte Kanten
    mit blankem Stahl darunter (Bevel-Normale weicht von der Flächennormale ab), beides fleckig."""
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    base_link = bsdf.inputs["Base Color"].links[0]
    color = base_link.from_socket
    nt.links.remove(base_link)

    blotch = nt.nodes.new("ShaderNodeTexNoise")               # Flecken, damit es nicht gleichmäßig ist
    blotch.inputs["Scale"].default_value = 14.0
    blotch.inputs["Detail"].default_value = 6.0

    ao = nt.nodes.new("ShaderNodeAmbientOcclusion")
    ao.inputs["Distance"].default_value = 0.25
    ao.only_local = True
    inv = nt.nodes.new("ShaderNodeMath")
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    nt.links.new(ao.outputs["AO"], inv.inputs[1])
    dirt_amt = nt.nodes.new("ShaderNodeMath")
    dirt_amt.operation = "MULTIPLY"
    dirt_amt.use_clamp = True
    nt.links.new(inv.outputs[0], dirt_amt.inputs[0])
    dirt_amt.inputs[1].default_value = dirt * 2.2
    dirty = nt.nodes.new("ShaderNodeMix")
    dirty.data_type = "RGBA"
    nt.links.new(dirt_amt.outputs[0], dirty.inputs["Factor"])
    nt.links.new(color, dirty.inputs["A"])
    dirty.inputs["B"].default_value = linear(DIRT_COLOR)
    color = dirty.outputs["Result"]

    if wear > 0:
        # Kanten sind rund modelliert: abgeschabt wird, was nicht nach vorn zeigt (Rundung, Seiten).
        # Front = lokale Z-Achse des Textes (Extrusion).
        geo = nt.nodes.new("ShaderNodeNewGeometry")
        to_obj = nt.nodes.new("ShaderNodeVectorTransform")
        to_obj.vector_type = "NORMAL"
        to_obj.convert_from, to_obj.convert_to = "WORLD", "OBJECT"
        nt.links.new(geo.outputs["Normal"], to_obj.inputs["Vector"])
        sep_n = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(to_obj.outputs["Vector"], sep_n.inputs[0])
        absz = nt.nodes.new("ShaderNodeMath")
        absz.operation = "ABSOLUTE"
        nt.links.new(sep_n.outputs["Z"], absz.inputs[0])
        edge = nt.nodes.new("ShaderNodeMapRange")             # 1 an Kanten, 0 auf der Front
        edge.inputs["From Min"].default_value = 0.97
        edge.inputs["From Max"].default_value = 0.80
        nt.links.new(absz.outputs[0], edge.inputs["Value"])
        not_side = nt.nodes.new("ShaderNodeMapRange")         # glatte Seiten bleiben lackiert
        not_side.inputs["From Min"].default_value = 0.08
        not_side.inputs["From Max"].default_value = 0.35
        nt.links.new(absz.outputs[0], not_side.inputs["Value"])
        band = nt.nodes.new("ShaderNodeMath")
        band.operation = "MULTIPLY"
        nt.links.new(edge.outputs["Result"], band.inputs[0])
        nt.links.new(not_side.outputs["Result"], band.inputs[1])
        rough_edge = nt.nodes.new("ShaderNodeMath")           # Kante mal Flecken -> ausgefranst
        rough_edge.operation = "MULTIPLY"
        nt.links.new(band.outputs[0], rough_edge.inputs[0])
        nt.links.new(blotch.outputs["Fac"], rough_edge.inputs[1])
        mask = nt.nodes.new("ShaderNodeMapRange")
        mask.inputs["From Min"].default_value = 0.47
        mask.inputs["From Max"].default_value = 0.55
        mask.inputs["To Max"].default_value = wear
        nt.links.new(rough_edge.outputs[0], mask.inputs["Value"])
        worn = nt.nodes.new("ShaderNodeMix")
        worn.data_type = "RGBA"
        nt.links.new(mask.outputs["Result"], worn.inputs["Factor"])
        nt.links.new(color, worn.inputs["A"])
        worn.inputs["B"].default_value = linear(STEEL)
        color = worn.outputs["Result"]
        if "Coat Weight" in bsdf.inputs:                      # blankes Metall hat keinen Lack
            coat = nt.nodes.new("ShaderNodeMapRange")
            coat.inputs["To Min"].default_value = bsdf.inputs["Coat Weight"].default_value
            coat.inputs["To Max"].default_value = 0.0
            nt.links.new(mask.outputs["Result"], coat.inputs["Value"])
            nt.links.new(coat.outputs["Result"], bsdf.inputs["Coat Weight"])
    nt.links.new(color, bsdf.inputs["Base Color"])
    return mat


def make_metal_material(name, colors, rough, coat, aniso, bump) -> bpy.types.Material:
    """Metall mit vertikalem Verlauf (dunkel unten -> hell oben) und feiner Körnung."""
    dark, base, light, top = colors
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    coords = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.0, linear(dark)
    els[1].position, els[1].color = 1.0, linear(top)
    mid = els.new(0.45)
    mid.color = linear(base)
    hi = els.new(0.8)
    hi.color = linear(light)
    noise = nt.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 6.0
    noise.inputs["Detail"].default_value = 3.0
    mapr = nt.nodes.new("ShaderNodeMapRange")
    mapr.inputs["To Min"].default_value = rough[0]
    mapr.inputs["To Max"].default_value = rough[1]
    fine = nt.nodes.new("ShaderNodeTexNoise")
    fine.inputs["Scale"].default_value = 90.0
    fine.inputs["Detail"].default_value = 2.0
    bump_strength = bump
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = bump_strength
    bump.inputs["Distance"].default_value = 0.05
    bsdf.inputs["Metallic"].default_value = 1.0
    for name in ("Anisotropic IOR Level", "Anisotropic"):
        if name in bsdf.inputs:
            bsdf.inputs[name].default_value = aniso
            break
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = coat
    nt.links.new(coords.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Y"], ramp.inputs["Fac"])   # Text liegt gedreht: lokal Y = oben
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    nt.links.new(noise.outputs["Fac"], mapr.inputs["Value"])
    nt.links.new(mapr.outputs["Result"], bsdf.inputs["Roughness"])
    nt.links.new(fine.outputs["Fac"], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


def add_area_light(name, loc, energy, size, color, target):
    data = bpy.data.lights.new(name, "AREA")
    data.energy = energy
    data.shape = "DISK"
    data.size = size
    data.color = color
    obj = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(obj)
    obj.location = loc
    obj.rotation_euler = (target - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


def world_bbox(obj):
    ev = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    pts = [ev.matrix_world @ Vector(c) for c in ev.bound_box]
    mins = [min(p[i] for p in pts) for i in range(3)]
    maxs = [max(p[i] for p in pts) for i in range(3)]
    return mins, maxs


def add_menu_wall(scene, cam, dist, mins, maxs, center):
    """Wand hinter dem Schriftzug mit dem Menü-Hintergrund, so groß und so verschoben, dass sie zum
    Menü passt. Schattenfänger: Die Kamera sieht nur den Schatten (PNG bleibt durchsichtig),
    Spiegelungen und indirektes Licht sehen das Bild."""
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), MENU_BACKGROUND)
    if not os.path.exists(path):
        print("Menü-Hintergrund fehlt, ohne Wand:", path)
        return
    gap = (maxs[1] - mins[1]) * 0.35                    # Abstand Schrift -> Wand: kurzer, satter Schatten
    wall_y = maxs[1] + gap
    # sichtbare Breite in Höhe der Wand -> Pixelmaß des Menüs
    view_w = cam.data.sensor_width / cam.data.lens * (wall_y - cam.location.y)
    px = view_w / PREVIEW_SIZE[0]
    w, h = MENU_SIZE[0] * px, MENU_SIZE[1] * px
    logo_mid = MENU_LOGO_TOP + PREVIEW_SIZE[1] / 2      # Logo-Mitte, von oben im Menü
    z = center[2] - (MENU_SIZE[1] / 2 - logo_mid) * px
    bpy.ops.mesh.primitive_plane_add(size=1, location=(center[0], wall_y, z), rotation=(math.radians(90), 0, 0))
    wall = bpy.context.active_object
    wall.name = "MenuWall"
    wall.scale = (w, h, 1)
    wall.is_shadow_catcher = True
    mat = bpy.data.materials.new("MenuWall")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = bpy.data.images.load(path)
    nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9
    wall.data.materials.append(mat)


def fade_shadow_edges(path, border=70):
    """Schatten (schwarze, halbdurchsichtige Punkte) zum Bildrand hin auslaufen lassen, damit im
    Menü keine Kante des Bildes zu sehen ist. Die Schrift selbst bleibt unverändert."""
    import numpy as np
    img = bpy.data.images.load(path)
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    ys, xs = np.mgrid[0:h, 0:w]
    edge = np.minimum(np.minimum(xs, w - 1 - xs), np.minimum(ys, h - 1 - ys))
    fade = np.clip(edge / border, 0.0, 1.0) ** 2
    shadow = px[..., :3].max(-1) < 0.03
    px[..., 3] = np.where(shadow, px[..., 3] * fade, px[..., 3])
    img.pixels[:] = px.ravel()
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def build_scene(text: str, font_path: str) -> bpy.types.Object:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene

    logo = make_logo_text(text, font_path)
    logo.data.materials.append(make_brass_material())
    logo.data.materials.append(make_red_material())
    if text.startswith(PREFIX):                       # "re-" in Weinrot (Material 1)
        for i in range(len(PREFIX)):
            logo.data.body_format[i].material_index = 1
    bpy.context.view_layer.update()
    s = TARGET_WIDTH / max(logo.dimensions.x, 0.001)
    logo.scale = (s, s, s)
    bpy.context.view_layer.update()

    mins, maxs = world_bbox(logo)
    center = tuple((mins[i] + maxs[i]) / 2 for i in range(3))
    logo.location = Vector((0, 0, 0)) - Vector(center)
    bpy.context.view_layer.update()
    mins, maxs = world_bbox(logo)
    center = tuple((mins[i] + maxs[i]) / 2 for i in range(3))
    width = maxs[0] - mins[0]
    height = maxs[2] - mins[2]
    c = Vector(center)

    world = bpy.data.worlds.new("World")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = linear(WORLD_COLOR)
    scene.world = world

    add_area_light("Key", (-7, -9, 10), 1100, 5.0, (1.0, 0.94, 0.85), c)
    add_area_light("Fill", (8, -5, 5), 450, 4.0, (0.85, 0.90, 1.0), c)
    add_area_light("Rim", (2, maxs[1] + 0.3, 6), 700, 3.0, (1.0, 0.9, 0.75), c)   # vor der Wand

    # Kamera genau von vorn, lange Brennweite (kaum Verzerrung), 5 % Rand links und rechts
    cam_data = bpy.data.cameras.new("LogoCam")
    cam_data.lens = 100
    cam_data.sensor_fit = "HORIZONTAL"
    dist = width * 1.06 * cam_data.lens / cam_data.sensor_width
    cam = bpy.data.objects.new("LogoCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = Vector((center[0], mins[1] - dist, center[2]))
    cam.rotation_euler = (math.radians(90), 0, 0)
    # Softbox hinter und über der Kamera: spiegelt sich in den Frontflächen
    soft = (center[0], cam.location.y - 2.0, center[2] + height * 2.5)
    add_area_light("Softbox", soft, 900, width * 1.2, (1.0, 0.97, 0.92), c)
    add_menu_wall(scene, cam, dist, mins, maxs, center)
    scene.camera = cam

    # Render-Einstellungen wie im Projekt-Pipeline: Cycles, "Standard" (retro.py erwartet das)
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = PREVIEW_SAMPLES
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = PREVIEW_SIZE
    scene.render.resolution_percentage = 100
    scene.view_settings.view_transform = "Standard"
    scene.render.film_transparent = True              # kein Hintergrund, PNG mit Alpha
    scene.render.image_settings.color_mode = "RGBA"
    return logo


def main():
    args = parse_args()
    here = os.path.dirname(os.path.abspath(__file__))
    font_path = os.path.join(here, args.font)
    build_scene(args.text, font_path)

    scene = bpy.context.scene
    os.makedirs(args.out, exist_ok=True)
    scene.render.filepath = (args.png or os.path.join(here, OUTPUT_PNG)) if args.menu else \
        os.path.join(args.out, "logo_remake_preview.png")
    try:
        bpy.ops.render.render(write_still=True)
    except RuntimeError as ex:                        # Blender ohne OpenImageDenoise (z. B. Distro-Paket)
        if "Denois" not in str(ex):
            raise
        scene.cycles.use_denoising = False
        scene.cycles.samples = PREVIEW_SAMPLES * 6
        bpy.ops.render.render(write_still=True)

    if args.menu:
        fade_shadow_edges(bpy.path.abspath(scene.render.filepath))
    try:
        bpy.ops.file.pack_all()
    except Exception:
        pass
    blend_path = os.path.join(args.out, "LogoRemake.blend")
    bpy.ops.wm.save_as_mainfile(filepath=blend_path)
    print("DONE:", blend_path)


if __name__ == "__main__":
    main()
