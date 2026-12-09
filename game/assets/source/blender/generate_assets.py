"""Generates the Wildlife Crossing 3D environment assets (C57) as .glb files.

Runs inside Blender, headless or through the connector:

    blender -b -P generate_assets.py -- --out game/assets/models [--only tile_forest]

`tools/blender_export.py` wraps that command. Through the connector, set
`WC_OUT_DIR` (and optionally `WC_ONLY`) in the code before exec'ing this file's text.

Rules are in obsidian-vault/design/art-direction.md section 11. Geometry follows
ADR 0023 decision 5: pointy-top hexes, 2.0 flat-to-flat, origin at the centre of
the top surface, 1.0 skirt below. Blender is Z-up; the glTF exporter turns that
into Godot's Y-up, so "top surface" is z = 0 here and the skirt runs to z = -1.

Everything is seeded and uses no textures: colour lives in a per-corner colour
attribute ("Color") read by one flat material, so a rerun is byte-identical.
"""
import math
import os
import random
import sys

import bmesh
import bpy

HEX_FLAT_TO_FLAT = 2.0
HEX_RADIUS = HEX_FLAT_TO_FLAT / math.sqrt(3.0)
HEX_SKIRT = 1.0
# Decoration stays inside this fraction of the hex so it never crosses into a neighbour.
DECOR_INSET = 0.78

# Palette from art-direction section 2 (sRGB hex).
FOREST_DEEP = "#2E4A36"
FOREST_MID = "#4C7A4A"
GRASSLAND = "#A8B560"
GRASS_TAN = "#C9B872"
ALPINE_ROCK = "#8A8E97"
ALPINE_DARK = "#6E727B"
SNOW = "#E8EEF2"
EARTH = "#7A5A3A"
EARTH_DARK = "#5A4430"
MOSS = "#7E9A52"
FLOWER = "#E3B94F"


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def colour(hex_code):
    h = hex_code.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), 1.0)


def hex_corners(radius, z=0.0):
    return [(math.cos(math.radians(30 + 60 * k)) * radius,
             math.sin(math.radians(30 + 60 * k)) * radius, z) for k in range(6)]


class Builder:
    """Collects coloured faces into one bmesh."""

    def __init__(self):
        self.bm = bmesh.new()
        self.layer = self.bm.loops.layers.float_color.new("Color")

    def face(self, points, hex_code):
        verts = [self.bm.verts.new(p) for p in points]
        f = self.bm.faces.new(verts)
        f.smooth = False
        c = colour(hex_code)
        for loop in f.loops:
            loop[self.layer] = c
        return f

    def ring_wall(self, lower, upper, hex_code):
        n = len(lower)
        for k in range(n):
            a, b = lower[k], lower[(k + 1) % n]
            c, d = upper[(k + 1) % n], upper[k]
            self.face([a, b, c, d], hex_code)

    def cap(self, ring, hex_code, up=True):
        self.face(ring if up else list(reversed(ring)), hex_code)

    def tile_base(self, top_colour, top_z=0.0):
        """The hex slab: coloured top at top_z, earth skirt down to -HEX_SKIRT."""
        top = hex_corners(HEX_RADIUS, top_z)
        bottom = hex_corners(HEX_RADIUS, -HEX_SKIRT)
        self.cap(top, top_colour)
        self.ring_wall(bottom, top, EARTH)
        self.cap(bottom, EARTH_DARK, up=False)

    def cone(self, cx, cy, z, radius, height, sides, hex_code, twist=0.0):
        ring = [(cx + math.cos(twist + math.tau * k / sides) * radius,
                 cy + math.sin(twist + math.tau * k / sides) * radius, z) for k in range(sides)]
        apex = (cx, cy, z + height)
        for k in range(sides):
            self.face([ring[k], ring[(k + 1) % sides], apex], hex_code)
        self.cap(ring, hex_code, up=False)

    def column(self, cx, cy, z, radius, height, sides, hex_code):
        lower = [(cx + math.cos(math.tau * k / sides) * radius,
                  cy + math.sin(math.tau * k / sides) * radius, z) for k in range(sides)]
        upper = [(x, y, z + height) for x, y, _ in lower]
        self.ring_wall(lower, upper, hex_code)
        self.cap(upper, hex_code)

    def conifer(self, cx, cy, z, scale, dark_code, mid_code):
        """A trunk and two stacked cones: 4 + 2*6 + 6 + 6 = about 30 triangles."""
        self.column(cx, cy, z, 0.05 * scale, 0.18 * scale, 4, EARTH_DARK)
        self.cone(cx, cy, z + 0.14 * scale, 0.30 * scale, 0.42 * scale, 6, dark_code)
        self.cone(cx, cy, z + 0.40 * scale, 0.22 * scale, 0.40 * scale, 6, mid_code, twist=0.5)

    def rock(self, rng, cx, cy, z, radius, height, hex_code, cap_code=None):
        """A faceted boulder: a jittered 6-gon base ring, a smaller top ring, a flat cap."""
        base = []
        top = []
        for k in range(6):
            a = math.tau * k / 6 + rng.uniform(-0.2, 0.2)
            r = radius * rng.uniform(0.8, 1.15)
            base.append((cx + math.cos(a) * r, cy + math.sin(a) * r, z))
            r2 = r * rng.uniform(0.45, 0.65)
            top.append((cx + math.cos(a) * r2, cy + math.sin(a) * r2,
                        z + height * rng.uniform(0.85, 1.1)))
        self.ring_wall(base, top, hex_code)
        self.cap(top, cap_code or hex_code)

    def to_object(self, name):
        mesh = bpy.data.meshes.new(name)
        self.bm.normal_update()
        self.bm.to_mesh(mesh)
        self.bm.free()
        mesh.color_attributes.active_color = mesh.color_attributes["Color"]
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        obj.data.materials.append(flat_material())
        return obj


def flat_material():
    mat = bpy.data.materials.get("wc_flat")
    if mat is not None:
        return mat
    mat = bpy.data.materials.new("wc_flat")
    mat.use_nodes = True
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    attr = nodes.new("ShaderNodeVertexColor")
    attr.layer_name = "Color"
    links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def scatter(rng, count, min_gap, radius_fraction=DECOR_INSET):
    """Seeded points inside the hex's inscribed circle, at least min_gap apart."""
    limit = HEX_FLAT_TO_FLAT / 2.0 * radius_fraction
    points = []
    tries = 0
    while len(points) < count and tries < 2000:
        tries += 1
        x, y = rng.uniform(-limit, limit), rng.uniform(-limit, limit)
        if math.hypot(x, y) > limit:
            continue
        if all(math.hypot(x - px, y - py) >= min_gap for px, py in points):
            points.append((x, y))
    return points


# --- assets -----------------------------------------------------------------

def build_tile_forest():
    rng = random.Random(5701)
    b = Builder()
    b.tile_base(FOREST_MID)
    for x, y in scatter(rng, 7, 0.46):
        b.conifer(x, y, 0.0, rng.uniform(0.85, 1.25), FOREST_DEEP, FOREST_MID)
    return b.to_object("tile_forest")


def build_tile_grassland():
    rng = random.Random(5702)
    b = Builder()
    b.tile_base(GRASSLAND)
    for x, y in scatter(rng, 9, 0.38):
        b.cone(x, y, 0.0, rng.uniform(0.10, 0.17), rng.uniform(0.14, 0.30), 5, GRASS_TAN,
               twist=rng.uniform(0, 1))
    for x, y in scatter(rng, 4, 0.5, 0.65):
        b.rock(rng, x, y, 0.0, 0.10, 0.06, GRASS_TAN, FLOWER)
    return b.to_object("tile_grassland")


def build_tile_alpine():
    rng = random.Random(5703)
    b = Builder()
    b.tile_base(ALPINE_DARK)
    b.rock(rng, -0.15, 0.05, 0.0, 0.45, 0.55, ALPINE_ROCK, SNOW)
    # Smaller rocks ring the main boulder at fixed angles so none overlap it or each other.
    for k in range(6):
        a = math.tau * k / 6 + 0.4
        r = rng.uniform(0.62, 0.78)
        b.rock(rng, math.cos(a) * r - 0.15, math.sin(a) * r * 0.85 + 0.05, 0.0,
               rng.uniform(0.12, 0.2), rng.uniform(0.12, 0.3), ALPINE_ROCK, ALPINE_ROCK)
    return b.to_object("tile_alpine")


OVERPASS_DECK_HEIGHT = 0.5
OVERPASS_DECK_RADIUS = HEX_RADIUS * 0.96


def build_crossing_overpass_forest():
    """A mid-span overpass tile for forest: forest ground, an earthen deck with a
    mossy top, ramp-sloped sides, and saplings and ferns along the deck."""
    rng = random.Random(5704)
    b = Builder()
    b.tile_base(FOREST_MID)
    foot = hex_corners(OVERPASS_DECK_RADIUS, 0.0)
    deck = hex_corners(OVERPASS_DECK_RADIUS * 0.84, OVERPASS_DECK_HEIGHT)
    b.ring_wall(foot, deck, EARTH)
    b.cap(deck, MOSS)
    for x, y in scatter(rng, 4, 0.5, 0.5):
        b.conifer(x, y, OVERPASS_DECK_HEIGHT, rng.uniform(0.5, 0.7), FOREST_DEEP, FOREST_MID)
    for x, y in scatter(rng, 5, 0.34, 0.55):
        b.cone(x, y, OVERPASS_DECK_HEIGHT, 0.1, 0.12, 5, FOREST_MID, twist=rng.uniform(0, 1))
    return b.to_object("crossing_overpass_forest")


ASSETS = {
    "tile_forest": build_tile_forest,
    "tile_grassland": build_tile_grassland,
    "tile_alpine": build_tile_alpine,
    "crossing_overpass_forest": build_crossing_overpass_forest,
}


def clear_scene():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for datablocks in (bpy.data.meshes, bpy.data.materials):
        for block in list(datablocks):
            datablocks.remove(block)


def export(obj, path):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", use_selection=True, export_yup=True,
        export_apply=True, export_texcoords=False, export_normals=True,
        export_materials="EXPORT", export_cameras=False, export_lights=False,
        export_animations=False, export_extras=False)


def triangle_count(obj):
    return sum(len(p.vertices) - 2 for p in obj.data.polygons)


def build_all(out_dir, only=None):
    """Build and export every asset (or the named ones). Returns {name: triangles}."""
    os.makedirs(out_dir, exist_ok=True)
    report = {}
    for name, builder in ASSETS.items():
        if only and name not in only:
            continue
        clear_scene()
        obj = builder()
        export(obj, os.path.join(out_dir, name + ".glb"))
        report[name] = triangle_count(obj)
    return report


def _args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out, only = None, []
    for i, a in enumerate(argv):
        if a == "--out":
            out = argv[i + 1]
        elif a == "--only":
            only.append(argv[i + 1])
    return out, only


if __name__ == "__main__" or "WC_OUT_DIR" in globals():
    _out, _only = _args()
    _out = globals().get("WC_OUT_DIR", _out)
    _only = globals().get("WC_ONLY", _only)
    if _out:
        for _name, _tris in build_all(_out, _only).items():
            print("%s: %d triangles" % (_name, _tris))
