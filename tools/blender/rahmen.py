"""Spielrahmen (Game World) für re-m.a.x in Blender bauen und rendern.

Nachbau des Original-Rahmens: außen flache Platte mit Sandtarnung, innen ein abgerundeter Rand,
der zum Kartenfenster hin abfällt. Licht von oben links, darum liegt der Rand oben/links im
Schatten und ist unten/rechts hell – wie im Original. Dellen, Kerben und Schrammen werden von Hand
gesculptet (feines Netz, etwa ein Punkt je STEP px); in Vertiefungen sammelt sich Schmutz (AO).

Zwei Schritte (ohne Fenster):
    blender -b -P tools/blender/rahmen.py -- --mode build  --blend rahmen.blend [--force]
        baut die Datei zum Sculpten (überschreibt eine vorhandene nur mit --force)
    blender -b -P tools/blender/rahmen.py -- --mode render --blend rahmen.blend --out rahmen_4k.png
        rendert die (gesculptete) Datei, ohne sie zu ändern
Alle Maße in Pixeln des fertigen Bildes; 1 Blender-Einheit = 100 px.
"""
import bpy, bmesh, math, sys, os, argparse

W, H = 3840, 2160          # Bildgröße
BORDER = 70                 # Rahmenbreite, alle vier Seiten gleich
PLATE = 35                  # flache Platte außen, danach der abfallende Rand
DEPTH = 35                  # wie tief der Rand zum Fenster abfällt
RIM_RADIUS = 40             # Eckenradius am Beginn des Randes
WINDOW_RADIUS = 8           # Eckenradius am Fenster
BRIGHT_LEFT, BRIGHT_RIGHT = 0.92, 1.08   # Helligkeit links/rechts: rechts deutlich heller wie im Original
STEP = 2                    # Netzdichte zum Sculpten: Abstand der Punkte in px
DIRT = 0.55                 # Helligkeit ganz unten in Vertiefungen (1 = kein Schmutz)
DIRT_DISTANCE = 12          # wie weit (px) der Schmutz in Vertiefungen reicht
SUN_ANGLE = (30, 0, 225)    # Grad: Höhe über dem Rahmen, -, Richtung (225 = Licht von oben links)
U = 0.01                    # px -> Blender-Einheiten


def args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    p = argparse.ArgumentParser()
    p.add_argument("--mode", choices=["build", "render"], required=True)
    p.add_argument("--blend", required=True)
    p.add_argument("--force", action="store_true", help="vorhandene Datei beim Bauen überschreiben")
    p.add_argument("--out", default="rahmen_4k.png")
    p.add_argument("--samples", type=int, default=64)
    p.add_argument("--scale", type=float, default=1.0, help="Probe kleiner rendern, z. B. 0.5")
    return p.parse_args(argv)


def rounded_rect(inset, radius, per_corner=24):
    """Punkte eines Rechtecks mit runden Ecken, inset px vom Bildrand, im Uhrzeigersinn.
    Immer gleich viele Punkte, damit sich die Ringe zu Vierecken verbinden lassen."""
    x0, y0, x1, y1 = inset, inset, W - inset, H - inset
    r = max(radius, 0.01)
    corners = [((x1 - r, y1 - r), 0), ((x1 - r, y0 + r), -90), ((x0 + r, y0 + r), -180), ((x0 + r, y1 - r), -270)]
    pts = []
    for (cx, cy), start in corners:
        for i in range(per_corner + 1):
            a = math.radians(start + 90 - 90 * i / per_corner)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
        nxt = corners[(corners.index(((cx, cy), start)) + 1) % 4]
        # gerade Strecke zum nächsten Eckbogen
        a_end = math.radians(start)
        px, py = cx + r * math.cos(a_end), cy + r * math.sin(a_end)
        na = math.radians(nxt[1] + 90)
        qx, qy = nxt[0][0] + r * math.cos(na), nxt[0][1] + r * math.sin(na)
        per_side = round((H if start in (0, -180) else W) / STEP)   # rechte/linke Seite senkrecht
        for i in range(1, per_side):
            t = i / per_side
            pts.append((px + (qx - px) * t, py + (qy - py) * t))
    return pts


def profile():
    """(Abstand vom Bildrand, Höhe) von außen nach innen."""
    rings = [(d, 0.0) for d in range(0, PLATE + 1, STEP)]
    if rings[-1][0] != PLATE:
        rings.append((PLATE, 0.0))
    steps = max(14, round((BORDER - PLATE) * 1.5 / STEP))
    for i in range(1, steps + 1):          # Viertelkreis: erst flach, dann steil ins Fenster
        x = (BORDER - PLATE) * i / steps
        r = BORDER - PLATE
        z = math.sqrt(max(r * r - x * x, 0)) - r
        rings.append((PLATE + x, z * DEPTH / r))
    rings.append((BORDER + 0.5, -DEPTH - 40))   # senkrecht hinunter (Schatten am Fensterrand)
    return rings


def build_frame():
    mesh = bpy.data.meshes.new("Rahmen")
    bm = bmesh.new()
    rings = []
    for inset, z in profile():
        if inset <= PLATE:
            radius = RIM_RADIUS * inset / PLATE if inset > 0 else 0
        else:
            t = min((inset - PLATE) / (BORDER - PLATE), 1)
            radius = RIM_RADIUS + (WINDOW_RADIUS - RIM_RADIUS) * t
        ring = [bm.verts.new(((x) * U, (H - y) * U, z * U)) for x, y in rounded_rect(min(inset, BORDER), radius)]
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        n = len(a)
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    obj = bpy.data.objects.new("Rahmen", mesh)
    bpy.context.collection.objects.link(obj)
    for f in mesh.polygons:
        f.use_smooth = True
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    mesh.use_auto_smooth = True                 # glatt nur über flache Winkel, sonst Streifen auf der Platte
    mesh.auto_smooth_angle = math.radians(35)
    # Normalen nach oben (zur Kamera)
    if sum(p.normal.z for p in mesh.polygons) < 0:
        mesh.flip_normals()
    return obj




def material():
    mat = bpy.data.materials.new("Rahmen")
    mat.use_nodes = True
    nt = mat.node_tree
    n, l = nt.nodes, nt.links
    bsdf = n["Principled BSDF"]
    coord = n.new("ShaderNodeTexCoord")
    mapping = n.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (1, 1, 1)
    l.new(coord.outputs["Object"], mapping.inputs["Vector"])
    # grobe Tarnflecken
    blot = n.new("ShaderNodeTexNoise")
    blot.inputs["Scale"].default_value = 1.6
    blot.inputs["Detail"].default_value = 6
    blot.inputs["Roughness"].default_value = 0.65
    l.new(mapping.outputs["Vector"], blot.inputs["Vector"])
    ramp = n.new("ShaderNodeValToRGB")
    cr = ramp.color_ramp
    cr.interpolation = "LINEAR"
    # Töne der Platte im alten Rahmen (sRGB), ruhig und hell
    cols = [(0.36, (128 / 255, 109 / 255, 82 / 255)), (0.46, (152 / 255, 132 / 255, 99 / 255)),
            (0.54, (166 / 255, 145 / 255, 109 / 255)), (0.64, (186 / 255, 163 / 255, 122 / 255))]
    cr.elements[0].position, cr.elements[0].color = cols[0][0], (*cols[0][1], 1)
    cr.elements[1].position, cr.elements[1].color = cols[1][0], (*cols[1][1], 1)
    for pos, c in cols[2:]:
        e = cr.elements.new(pos)
        e.color = (*c, 1)
    l.new(blot.outputs["Fac"], ramp.inputs["Fac"])
    # feines Korn
    grain = n.new("ShaderNodeTexNoise")
    grain.inputs["Scale"].default_value = 40
    grain.inputs["Detail"].default_value = 2
    l.new(mapping.outputs["Vector"], grain.inputs["Vector"])
    mix = n.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "OVERLAY"
    mix.inputs["Factor"].default_value = 0.12
    l.new(ramp.outputs["Color"], mix.inputs[6])
    l.new(grain.outputs["Color"], mix.inputs[7])
    to_lin = n.new("ShaderNodeGamma")             # Farben oben sind sRGB-Werte
    to_lin.inputs["Gamma"].default_value = 2.2
    l.new(mix.outputs[2], to_lin.inputs["Color"])
    # von links nach rechts heller werden
    xyz = n.new("ShaderNodeSeparateXYZ")
    l.new(coord.outputs["Object"], xyz.inputs["Vector"])
    ramp_x = n.new("ShaderNodeMapRange")
    ramp_x.inputs["From Min"].default_value = 0
    ramp_x.inputs["From Max"].default_value = W * U
    ramp_x.inputs["To Min"].default_value = BRIGHT_LEFT
    ramp_x.inputs["To Max"].default_value = BRIGHT_RIGHT
    l.new(xyz.outputs["X"], ramp_x.inputs["Value"])
    bright = n.new("ShaderNodeVectorMath")
    bright.operation = "SCALE"
    l.new(to_lin.outputs["Color"], bright.inputs[0])
    l.new(ramp_x.outputs["Result"], bright.inputs["Scale"])
    # Schmutz in Vertiefungen (gesculptete Dellen, Kerben): Umgebungsverdeckung dunkelt dort ab
    ao = n.new("ShaderNodeAmbientOcclusion")
    ao.only_local = True
    ao.samples = 16
    ao.inputs["Distance"].default_value = DIRT_DISTANCE * U
    dirt = n.new("ShaderNodeMapRange")
    dirt.inputs["From Min"].default_value = 0.5
    dirt.inputs["From Max"].default_value = 1.0
    dirt.inputs["To Min"].default_value = DIRT
    dirt.inputs["To Max"].default_value = 1.0
    l.new(ao.outputs["AO"], dirt.inputs["Value"])
    dirty = n.new("ShaderNodeVectorMath")
    dirty.operation = "SCALE"
    l.new(bright.outputs["Vector"], dirty.inputs[0])
    l.new(dirt.outputs["Result"], dirty.inputs["Scale"])
    l.new(dirty.outputs["Vector"], bsdf.inputs["Base Color"])
    bsdf.inputs["Metallic"].default_value = 0.35
    bsdf.inputs["Roughness"].default_value = 0.55
    bump = n.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.06
    bump.inputs["Distance"].default_value = 0.02
    l.new(grain.outputs["Fac"], bump.inputs["Height"])
    l.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def scene(a):
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.samples = a.samples
    s.cycles.use_denoising = False         # (Blender aus der Distribution: ohne OpenImageDenoise)
    s.cycles.filter_width = 1.0
    s.render.resolution_x, s.render.resolution_y = W, H
    s.render.resolution_percentage = int(a.scale * 100)
    s.render.film_transparent = True
    s.render.image_settings.file_format = "PNG"
    s.render.image_settings.color_mode = "RGBA"
    s.view_settings.view_transform = "Standard"
    cam_data = bpy.data.cameras.new("Kamera")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = W * U
    cam = bpy.data.objects.new("Kamera", cam_data)
    cam.location = (W * U / 2, H * U / 2, 20)
    s.collection.objects.link(cam)
    s.camera = cam
    sun_data = bpy.data.lights.new("Sonne", "SUN")
    sun_data.energy = 6.0
    sun_data.angle = math.radians(8)
    sun = bpy.data.objects.new("Sonne", sun_data)
    el, _, az = SUN_ANGLE
    sun.rotation_euler = (math.radians(90 - el), 0, math.radians(az))
    s.collection.objects.link(sun)
    world = bpy.data.worlds.new("Welt")
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.2
    s.world = world


def extend_edge(frame, by=4):
    """Außenkante ein paar px über das Bild hinaus ziehen, sonst ist die äußerste Pixelreihe
    leicht durchsichtig. Nur fürs Rendern – die Datei wird nicht gespeichert."""
    for v in frame.data.vertices:
        x, y = v.co.x / U, v.co.y / U
        if x <= 0.01:
            v.co.x -= by * U
        elif x >= W - 0.01:
            v.co.x += by * U
        if y <= 0.01:
            v.co.y -= by * U
        elif y >= H - 0.01:
            v.co.y += by * U


def camera_view():
    """3D-Ansicht der Datei gleich durch die Kamera und mit Material zeigen (Ziffernblock 0)."""
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                for space in area.spaces:
                    if space.type == "VIEW_3D":
                        space.region_3d.view_perspective = "CAMERA"
                        space.shading.type = "MATERIAL"
                        space.clip_end = 1000


def main():
    a = args()
    if a.mode == "build":
        if os.path.exists(a.blend) and not a.force:
            sys.exit(f"{a.blend} gibt es schon (vielleicht gesculptet) – mit --force überschreiben")
        bpy.ops.wm.read_homefile(use_empty=False)
        for obj in list(bpy.data.objects):
            bpy.data.objects.remove(obj)
        frame = build_frame()
        frame.data.materials.append(material())
        scene(a)
        bpy.context.view_layer.objects.active = frame
        frame.select_set(True)
        camera_view()
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(a.blend))
        print("Gebaut:", len(frame.data.vertices), "Punkte")
        return
    bpy.ops.wm.open_mainfile(filepath=os.path.abspath(a.blend))
    extend_edge(bpy.data.objects["Rahmen"])
    s = bpy.context.scene
    s.cycles.samples = a.samples
    s.render.resolution_percentage = int(a.scale * 100)
    s.render.filepath = os.path.abspath(a.out)
    bpy.ops.render.render(write_still=True)


main()
