"""Renders the Wildlife Crossing app icon and splash layers (C62).

Runs inside headless Blender:

    blender -b --factory-startup -P generate_icons.py -- --out DIR

`tools/make_icons.py` wraps that command and turns the renders into every
platform's files. One scene, no text: an elk on a vegetated overpass against
mountains. Layers written to DIR (PNG): full, dark, bg, fg, mono (all square)
and splash (16:9). Palette: art-direction section 2.
"""
import math
import os
import sys

import bpy
from mathutils import Vector

SQUARE_PX = 1024
SPLASH_W = 1680
SPLASH_H = 945
FRAME_UNITS = 10.0  # frame height in scene units for every render
SAMPLES = 64

SKY_TOP = "#A9CFD1"
SKY_HORIZON = "#F6DDB0"
SKY_TOP_DARK = "#1F2D44"
SKY_HORIZON_DARK = "#7A5C6B"
SUN = "#FFF1C8"
MOON = "#E8EEF2"
FOREST_DEEP = "#2E4A36"
FOREST_MID = "#4C7A4A"
GRASSLAND = "#A8B560"
ALPINE_ROCK = "#8A8E97"
ALPINE_FAR = "#A5ABB5"
SNOW = "#E8EEF2"
EARTH = "#7A5A3A"

DECK_TOP_Z = -1.0
GROUND_TOP_Z = -3.2
ELK_COLOUR = FOREST_DEEP

FG_TAG = "fg"
BG_TAG = "bg"


def lin(hexstr):
    """sRGB hex to a linear RGBA tuple."""
    h = hexstr.lstrip("#")
    out = []
    for i in (0, 2, 4):
        c = int(h[i:i + 2], 16) / 255.0
        out.append(c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], 1.0)


def material(name, hexstr, emit=False):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    nodes.clear()
    out = nodes.new("ShaderNodeOutputMaterial")
    if emit:
        n = nodes.new("ShaderNodeEmission")
        n.inputs["Color"].default_value = lin(hexstr)
        n.inputs["Strength"].default_value = 1.0
        mat.node_tree.links.new(n.outputs[0], out.inputs["Surface"])
    else:
        n = nodes.new("ShaderNodeBsdfPrincipled")
        n.inputs["Base Color"].default_value = lin(hexstr)
        n.inputs["Roughness"].default_value = 1.0
        if "Specular IOR Level" in n.inputs:
            n.inputs["Specular IOR Level"].default_value = 0.0
        mat.node_tree.links.new(n.outputs[0], out.inputs["Surface"])
    return mat


def tag(obj, which, mat):
    obj[which] = True
    obj.visible_shadow = False
    obj.data.materials.append(mat)
    for p in obj.data.polygons:
        p.use_smooth = False
    return obj


def box(name, which, mat, centre, size, rot_y=0.0):
    bpy.ops.mesh.primitive_cube_add(location=centre)
    o = bpy.context.object
    o.name = name
    o.scale = (size[0] / 2, size[1] / 2, size[2] / 2)
    o.rotation_euler[1] = math.radians(rot_y)
    return tag(o, which, mat)


def cone(name, which, mat, base, radius, height, verts=4, spin=45.0):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=radius, radius2=0.0, depth=height,
                                    location=(base[0], base[1], base[2] + height / 2))
    o = bpy.context.object
    o.name = name
    o.rotation_euler[2] = math.radians(spin)
    return tag(o, which, mat)


def limb(name, which, mat, a, b, r0, r1=None, verts=6):
    """A tapered rod from point a to point b (scene coordinates)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r0, radius2=r0 if r1 is None else r1,
                                    depth=d.length, location=(a + b) / 2)
    o = bpy.context.object
    o.name = name
    o.rotation_mode = "QUATERNION"
    o.rotation_quaternion = d.to_track_quat("Z", "Y")
    return tag(o, which, mat)


def blob(name, which, mat, centre, scale, rot_y=0.0):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=8, ring_count=5, location=centre)
    o = bpy.context.object
    o.name = name
    o.scale = scale
    o.rotation_euler[1] = math.radians(rot_y)
    return tag(o, which, mat)


def build_scene():
    m = {k: material(k, v) for k, v in {
        "elk": ELK_COLOUR, "moss": FOREST_MID, "earth": EARTH, "grass": GRASSLAND,
        "forest": FOREST_DEEP, "rock": ALPINE_ROCK, "rock_far": ALPINE_FAR, "snow": SNOW}.items()}
    m["sun"] = material("sun", SUN, emit=True)
    m["moon"] = material("moon", MOON, emit=True)

    # --- background layer: sky backdrop, sun, mountains, ground, trees
    sky = bpy.data.materials.new("sky")
    sky.use_nodes = True
    nt = sky.node_tree
    nt.nodes.clear()
    coord = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.name = "sky_ramp"
    emit = nt.nodes.new("ShaderNodeEmission")
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    nt.links.new(coord.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Y"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], emit.inputs["Color"])
    nt.links.new(emit.outputs[0], out.inputs["Surface"])
    set_sky(sky, SKY_TOP, SKY_HORIZON)
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 30, 0.2))
    bd = bpy.context.object
    bd.name = "sky"
    bd.scale = (60, 14, 1)
    bd.rotation_euler[0] = math.radians(90)
    tag(bd, BG_TAG, sky)
    bd["sky"] = True

    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.8, depth=0.1, location=(-2.6, 14, 2.9))
    sun = bpy.context.object
    sun.name = "sun"
    sun.rotation_euler[0] = math.radians(90)
    tag(sun, BG_TAG, m["sun"])
    sun["sun_disc"] = True

    far = [(-11, 5.6, 9.0), (-6.5, 4.4, 8.0), (-1.6, 6.8, 11.0), (4.5, 4.8, 9.5), (9.0, 4.2, 8.5),
           (13, 5.5, 9.0)]
    for i, (x, r, y) in enumerate(far):
        h = r * 1.15
        cone("far_%d" % i, BG_TAG, m["rock_far"], (x, y, GROUND_TOP_Z), r, h, spin=45 + i * 7)
        cone("far_cap_%d" % i, BG_TAG, m["snow"], (x, y - 0.01, GROUND_TOP_Z + h * 0.65), r * 0.35, h * 0.35,
             spin=45 + i * 7)
    near = [(-8, 4.6, 5.0), (-3.4, 3.6, 4.6), (3.2, 4.0, 4.8), (8.4, 4.8, 5.0)]
    for i, (x, r, y) in enumerate(near):
        h = r * 0.8
        cone("near_%d" % i, BG_TAG, m["rock"], (x, y, GROUND_TOP_Z), r, h, spin=45 + i * 11)

    box("ground", BG_TAG, m["grass"], (0, 0, GROUND_TOP_Z - 3.0), (40, 8, 6.0))
    for i, x in enumerate((-8.0, -6.2, -4.6, 4.6, 6.4, 8.2)):
        s = 1.0 + 0.25 * (i % 3)
        cone("tree_a_%d" % i, BG_TAG, m["forest"], (x, -1.5 - 0.2 * i, GROUND_TOP_Z), 0.7 * s, 1.5 * s, verts=6, spin=0)
        cone("tree_b_%d" % i, BG_TAG, m["forest"], (x, -1.5 - 0.2 * i, GROUND_TOP_Z + 0.9 * s), 0.5 * s, 1.3 * s, verts=6,
             spin=0)

    # --- foreground layer: overpass and elk
    z0 = DECK_TOP_Z
    box("deck", FG_TAG, m["earth"], (0, 0, z0 - 0.3), (4.8, 1.8, 0.6))
    box("deck_moss", FG_TAG, m["moss"], (0, 0, z0 + 0.04), (4.8, 1.9, 0.14))
    for sgn in (-1, 1):
        box("ramp_%d" % sgn, FG_TAG, m["earth"], (sgn * 3.47, 0, z0 - 0.56), (2.2, 1.8, 0.6), rot_y=sgn * 14)
        box("ramp_moss_%d" % sgn, FG_TAG, m["moss"], (sgn * 3.47, 0, z0 - 0.27), (2.2, 1.9, 0.14), rot_y=sgn * 14)
        box("pier_%d" % sgn, FG_TAG, m["earth"], (sgn * 1.9, 0, (z0 - 0.6 + GROUND_TOP_Z) / 2 - 0.1),
            (1.0, 1.6, z0 - 0.6 - GROUND_TOP_Z + 0.4))

    e = m["elk"]
    zb = z0 + 0.1
    blob("elk_body", FG_TAG, e, (-0.1, 0, zb + 1.35), (1.15, 0.5, 0.58))
    blob("elk_rump", FG_TAG, e, (-0.85, 0, zb + 1.3), (0.55, 0.46, 0.55))
    for i, (x, y) in enumerate(((-0.8, 0.18), (-0.45, -0.18), (0.55, 0.18), (0.85, -0.18))):
        limb("elk_leg_%d" % i, FG_TAG, e, (x, y, zb + 1.1), (x, y, zb), 0.13, 0.09)
    limb("elk_neck", FG_TAG, e, (0.8, 0, zb + 1.5), (1.4, 0, zb + 2.5), 0.3, 0.19)
    blob("elk_head", FG_TAG, e, (1.62, 0, zb + 2.62), (0.42, 0.2, 0.2), rot_y=25)
    # antlers: a beam sweeping back and up, with tines
    base = Vector((1.45, 0, zb + 2.8))
    beam = [(0, 0), (-0.35, 0.55), (-0.9, 1.0), (-1.6, 1.25)]
    pts = [base + Vector((x, 0, z)) for x, z in beam]
    for i in range(len(pts) - 1):
        limb("antler_%d" % i, FG_TAG, e, pts[i], pts[i + 1], 0.075, 0.055)
    for i in range(2):
        p = pts[i + 1]
        limb("tine_%d" % i, FG_TAG, e, p, p + Vector((0.2, 0, 0.75)), 0.06, 0.03)
    limb("tine_brow", FG_TAG, e, pts[1], pts[1] + Vector((0.55, 0, 0.35)), 0.055, 0.03)
    limb("tine_tip", FG_TAG, e, pts[3], pts[3] + Vector((-0.15, 0, 0.7)), 0.05, 0.025)

    # --- camera and light
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = FRAME_UNITS
    cam = bpy.data.objects.new("cam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = (0, -20, 0.2)
    cam.rotation_euler = (math.radians(90), 0, 0)
    bpy.context.scene.camera = cam

    sun_l = bpy.data.lights.new("key", "SUN")
    sun_l.energy = 2.4
    sun_l.color = (1.0, 0.93, 0.8)
    key = bpy.data.objects.new("key", sun_l)
    bpy.context.scene.collection.objects.link(key)
    key.rotation_euler = (math.radians(55), math.radians(15), math.radians(-35))
    return m


def set_sky(mat, top, horizon):
    ramp = mat.node_tree.nodes["sky_ramp"]
    ramp.color_ramp.elements[0].position = 0.28
    ramp.color_ramp.elements[0].color = lin(horizon)
    ramp.color_ramp.elements[1].position = 0.9
    ramp.color_ramp.elements[1].color = lin(top)


def set_world(colour, strength):
    world = bpy.data.worlds.get("icon_world") or bpy.data.worlds.new("icon_world")
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    bg = nt.nodes.new("ShaderNodeBackground")
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg.inputs["Color"].default_value = lin(colour)
    bg.inputs["Strength"].default_value = strength
    nt.links.new(bg.outputs[0], out.inputs["Surface"])
    bpy.context.scene.world = world


def configure_render(w, h, transparent):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_EEVEE"
    sc.eevee.taa_render_samples = SAMPLES
    sc.render.resolution_x = w
    sc.render.resolution_y = h
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = transparent
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA" if transparent else "RGB"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"


def render(path, w, h, transparent):
    configure_render(w, h, transparent)
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


def show(which_visible):
    for o in bpy.data.objects:
        if o.type == "MESH":
            o.hide_render = not which_visible(o)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out = argv[argv.index("--out") + 1] if "--out" in argv else os.getcwd()
    os.makedirs(out, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mats = build_scene()
    objs = [o for o in bpy.data.objects if o.type == "MESH"]
    everything = lambda o: True
    only_fg = lambda o: FG_TAG in o
    only_bg = lambda o: BG_TAG in o

    set_world("#FFF3E0", 0.7)
    show(everything)
    render(os.path.join(out, "full.png"), SQUARE_PX, SQUARE_PX, False)
    # Splash frame is as tall as the square one, so it is 1.68 times as wide: widen the ortho scale.
    cam = bpy.context.scene.camera.data
    cam.ortho_scale = FRAME_UNITS * SPLASH_W / SPLASH_H
    render(os.path.join(out, "splash.png"), SPLASH_W, SPLASH_H, False)
    cam.ortho_scale = FRAME_UNITS
    show(only_bg)
    render(os.path.join(out, "bg.png"), SQUARE_PX, SQUARE_PX, False)
    show(only_fg)
    render(os.path.join(out, "fg.png"), SQUARE_PX, SQUARE_PX, True)

    # monochrome: the foreground as pure white on transparent
    white = material("white", "#FFFFFF", emit=True)
    saved = {}
    for o in objs:
        if FG_TAG in o:
            saved[o.name] = list(o.data.materials)
            o.data.materials.clear()
            o.data.materials.append(white)
    render(os.path.join(out, "mono.png"), SQUARE_PX, SQUARE_PX, True)
    for o in objs:
        if o.name in saved:
            o.data.materials.clear()
            for mat in saved[o.name]:
                o.data.materials.append(mat)

    # dark variant: dusk sky and a moon instead of the sun
    set_world("#8FA0C8", 0.45)
    set_sky(bpy.data.materials["sky"], SKY_TOP_DARK, SKY_HORIZON_DARK)
    for o in objs:
        if o.get("sun_disc"):
            o.data.materials.clear()
            o.data.materials.append(mats["moon"])
    show(everything)
    render(os.path.join(out, "dark.png"), SQUARE_PX, SQUARE_PX, False)
    print("icon layers written to", out)


main()
