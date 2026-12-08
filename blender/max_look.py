"""
max_look.py – richtet eine Blender-Szene für Grafiken im M.A.X.-Look ein.

Benutzung in Blender:  Tab "Scripting" -> Datei öffnen -> "Run Script" (▶)
Oder ohne Oberfläche:  blender datei.blend --python blender/max_look.py

Was das Script macht (jeder Schritt lässt sich unten abschalten):
  1. Render: Cycles, Color Management "Standard" (nicht AgX!), Film transparent
  2. World warm grau-beige, Sonne von oben links mit kleinem Winkel (harte Schatten)
  3. Kamera: orthografisch von oben, Ausschnitt passend auf alle sichtbaren Objekte,
     Auflösung im Seitenverhältnis der Zielgrafik
  4. Drei prozedurale Materialien (keine Bilddateien nötig):
       MAX_Sandstein – helle, matte Flächen mit Körnung
       MAX_Messing   – Ränder, Rohre, Sockel: dunkler, gelblich, deutlicher Glanz
       MAX_Anzeige   – dunkle Anzeigefelder mit feinem Rauschen
  5. Materialien den Objekten zuweisen (Liste ASSIGN unten)

Danach: rendern (F12) und mit tools/retro.py auf Palette und Pixelgröße bringen.
Blender 4.0 oder neuer.
"""

import bpy
from mathutils import Vector

# --- Einstellungen -------------------------------------------------------------------

SETUP_RENDER = True
SETUP_LIGHT = True
SETUP_CAMERA = True
ASSIGN_MATERIALS = True

# Zielgröße der fertigen Grafik im 4K-HUD und Faktor für die Render-Auflösung
TARGET_SIZE = (1024, 96)
RENDER_FACTOR = 2                 # 2 = doppelt so groß rendern, retro.py verkleinert ohnehin
CAMERA_MARGIN = 0.02              # 2 % Rand um die Objekte
# Kamera passt auf die Breite; höhere Teile (z. B. ein Rohr nach oben) werden abgeschnitten
# wie im Original. Diese Objekte zählen für den Ausschnitt nicht mit:
CAMERA_IGNORE = ["Cylinder"]

# Objektname -> Material (Objekte, die es nicht gibt, werden übersprungen)
ASSIGN = {
    "Cube.006": "MAX_Sandstein",      # helle Platte
    "Cube.007": "MAX_Messing",        # Sockel unter der Platte
    "Cube": "MAX_Messing",            # Rahmen Anzeigefeld 1
    "Cube.003": "MAX_Messing",        # Rahmen Anzeigefeld 2
    "Cube.002": "MAX_Anzeige",        # Anzeigefeld 1
    "Cube.005": "MAX_Anzeige",        # Anzeigefeld 2
    "Cylinder": "MAX_Messing",        # Rohr senkrecht
    "Cylinder.001": "MAX_Messing",    # Rohr waagerecht
    "Sphere": "MAX_Messing",          # Kugelgelenk
}

# Farben als sRGB-Hex wie in DESIGN.md (werden für Blender in linear umgerechnet)
SAND_DARK, SAND, SAND_LIGHT = "#b8956a", "#d3b38c", "#e8d2a8"
BRASS_DARK, BRASS, BRASS_LIGHT = "#6e5328", "#a8844a", "#d6b67c"
DISPLAY_DARK, DISPLAY, DISPLAY_LIGHT = "#0e0c0a", "#1c1814", "#2c251c"
WORLD_COLOR = "#8a7a64"           # warmes Grau-Beige -> bräunliche statt schwarze Schatten


# --- Hilfsfunktionen -------------------------------------------------------------------

def linear(hex_color: str) -> tuple:
    """sRGB-Hex -> lineare RGBA-Werte, wie Blender sie in Farbfeldern erwartet."""
    h = hex_color.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (*out, 1.0)


def new_material(name: str):
    """Legt das Material neu an (ein vorhandenes gleichen Namens wird ersetzt)."""
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.node_tree.nodes.clear()
    return mat, mat.node_tree.nodes, mat.node_tree.links


def grain_color(nodes, links, coords, dark, mid, light, scale, fine_scale, x=-900):
    """Zwei Rausch-Ebenen (grob + fein) über einen Farbverlauf -> körnige Farbe.
    Liefert den Ausgang mit der Farbe und den Rauschwert (für Bump)."""
    coarse = nodes.new("ShaderNodeTexNoise")
    coarse.location = (x, 200)
    coarse.inputs["Scale"].default_value = scale
    coarse.inputs["Detail"].default_value = 6
    links.new(coords, coarse.inputs["Vector"])

    fine = nodes.new("ShaderNodeTexNoise")
    fine.location = (x, -100)
    fine.inputs["Scale"].default_value = fine_scale
    fine.inputs["Detail"].default_value = 2
    links.new(coords, fine.inputs["Vector"])

    mix = nodes.new("ShaderNodeMix")              # grob und fein mischen
    mix.location = (x + 250, 100)
    mix.data_type = "FLOAT"
    mix.inputs["Factor"].default_value = 0.45
    links.new(coarse.outputs["Fac"], mix.inputs["A"])
    links.new(fine.outputs["Fac"], mix.inputs["B"])

    ramp = nodes.new("ShaderNodeValToRGB")
    ramp.location = (x + 450, 100)
    els = ramp.color_ramp.elements
    els[0].position, els[0].color = 0.35, linear(dark)
    els[1].position, els[1].color = 0.65, linear(light)
    middle = els.new(0.5)
    middle.color = linear(mid)
    links.new(mix.outputs["Result"], ramp.inputs["Fac"])
    return ramp.outputs["Color"], mix.outputs["Result"]


def build_material(name, colors, scale, fine_scale, roughness, specular, metallic, bump):
    mat, nodes, links = new_material(name)
    coords = nodes.new("ShaderNodeTexCoord")
    coords.location = (-1200, 0)

    color, height = grain_color(nodes, links, coords.outputs["Object"], *colors, scale, fine_scale)

    bsdf = nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (0, 0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Specular IOR Level"].default_value = specular
    bsdf.inputs["Metallic"].default_value = metallic
    links.new(color, bsdf.inputs["Base Color"])

    bump_node = nodes.new("ShaderNodeBump")       # Körnung auch als leichte Unebenheit
    bump_node.location = (-250, -300)
    bump_node.inputs["Strength"].default_value = bump
    bump_node.inputs["Distance"].default_value = 0.05
    links.new(height, bump_node.inputs["Height"])
    links.new(bump_node.outputs["Normal"], bsdf.inputs["Normal"])

    out = nodes.new("ShaderNodeOutputMaterial")
    out.location = (300, 0)
    links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return mat


# --- Schritte --------------------------------------------------------------------------

def setup_render():
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 128
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"


def setup_light():
    world = bpy.context.scene.world or bpy.data.worlds.new("World")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = linear(WORLD_COLOR)
    bg.inputs["Strength"].default_value = 0.3

    sun = next((o for o in bpy.context.scene.objects if o.type == "LIGHT" and o.data.type == "SUN"), None)
    if sun is None:
        sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
        bpy.context.scene.collection.objects.link(sun)
    sun.rotation_euler = (-0.785398, -0.785398, 0)   # −45° / −45°: Licht von oben links
    sun.data.energy = 4.5
    sun.data.angle = 0.14                            # 8° -> harte, klare Schatten


def setup_camera():
    scene = bpy.context.scene
    scene.render.resolution_x = TARGET_SIZE[0] * RENDER_FACTOR
    scene.render.resolution_y = TARGET_SIZE[1] * RENDER_FACTOR
    scene.render.resolution_percentage = 100

    cam = scene.camera
    if cam is None:
        cam = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
        scene.collection.objects.link(cam)
        scene.camera = cam
    cam.data.type = "ORTHO"
    cam.rotation_euler = (0, 0, 0)                    # senkrecht von oben

    # Umriss aller sichtbaren Objekte in der Draufsicht (x/y)
    corners = [o.matrix_world @ Vector(c) for o in scene.objects
               if o.type == "MESH" and not o.hide_render and o.name not in CAMERA_IGNORE
               for c in o.bound_box]
    if not corners:
        return
    lo = Vector((min(c.x for c in corners), min(c.y for c in corners)))
    hi = Vector((max(c.x for c in corners), max(c.y for c in corners)))
    size = hi - lo
    top = max(c.z for c in corners)
    cam.location = ((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, top + 50)
    aspect = TARGET_SIZE[0] / TARGET_SIZE[1]
    # Ortho Scale gilt für die längere Bildseite: so wählen, dass alles hineinpasst
    cam.data.ortho_scale = max(size.x, size.y * aspect) * (1 + CAMERA_MARGIN)


def create_materials():
    return {
        "MAX_Sandstein": build_material("MAX_Sandstein", (SAND_DARK, SAND, SAND_LIGHT),
                                        scale=8, fine_scale=80, roughness=0.5,
                                        specular=0.3, metallic=0.0, bump=0.25),
        "MAX_Messing": build_material("MAX_Messing", (BRASS_DARK, BRASS, BRASS_LIGHT),
                                      scale=4, fine_scale=50, roughness=0.3,
                                      specular=0.6, metallic=0.5, bump=0.15),
        "MAX_Anzeige": build_material("MAX_Anzeige", (DISPLAY_DARK, DISPLAY, DISPLAY_LIGHT),
                                      scale=6, fine_scale=80, roughness=0.55,
                                      specular=0.2, metallic=0.0, bump=0.1),
    }


def assign_materials(materials):
    for obj_name, mat_name in ASSIGN.items():
        obj = bpy.data.objects.get(obj_name)
        if obj is None or obj.type != "MESH":
            print(f"  übersprungen: {obj_name} (nicht gefunden)")
            continue
        obj.data.materials.clear()
        obj.data.materials.append(materials[mat_name])
        print(f"  {obj_name} -> {mat_name}")


def main():
    if SETUP_RENDER:
        setup_render()
    if SETUP_LIGHT:
        setup_light()
    if SETUP_CAMERA:
        setup_camera()
    materials = create_materials()
    print("M.A.X.-Look: Materialien angelegt:", ", ".join(materials))
    if ASSIGN_MATERIALS:
        assign_materials(materials)


main()
