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
WATER_DEEP = "#2B5A72"
WATER_SHALLOW = "#6FB3B8"
WETLAND = "#9CA84E"
# Derived tones, listed in art-direction section 2 (3D derived tones).
SAGE = "#9BA37E"
SAGE_DARK = "#7C8663"
BOREAL_GROUND = "#3C5E40"
ASPHALT = "#6B6C74"
ROAD_LINE = "#E3B94F"
GRAVEL = "#A39A88"
TIMBER = "#8A6A44"
RAIL_STEEL = "#8D8F96"
URBAN_GROUND = "#9A968C"
WALL_LIGHT = "#CDBFA3"
ROOF_RED = "#A9553A"
SAND = "#CFC596"
OLD_GROWTH_GROUND = "#3E6244"
ALPINE_GROUND = "#7D818A"
RIVER_WATER = "#4F96A6"
LAKE_WATER = "#3F7D98"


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
        # No bottom cap: the renderer's earth prism closes the underside and it is never seen.

    def cone(self, cx, cy, z, radius, height, sides, hex_code, twist=0.0):
        ring = [(cx + math.cos(twist + math.tau * k / sides) * radius,
                 cy + math.sin(twist + math.tau * k / sides) * radius, z) for k in range(sides)]
        apex = (cx, cy, z + height)
        for k in range(sides):
            self.face([ring[k], ring[(k + 1) % sides], apex], hex_code)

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

    def box(self, cx, cy, z, sx, sy, sz, hex_code, top_code=None):
        """An axis-aligned box standing on z, with no bottom face (10 triangles)."""
        x0, x1, y0, y1 = cx - sx / 2, cx + sx / 2, cy - sy / 2, cy + sy / 2
        z1 = z + sz
        self.face([(x0, y0, z), (x1, y0, z), (x1, y0, z1), (x0, y0, z1)], hex_code)
        self.face([(x1, y0, z), (x1, y1, z), (x1, y1, z1), (x1, y0, z1)], hex_code)
        self.face([(x1, y1, z), (x0, y1, z), (x0, y1, z1), (x1, y1, z1)], hex_code)
        self.face([(x0, y1, z), (x0, y0, z), (x0, y0, z1), (x0, y1, z1)], hex_code)
        self.face([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], top_code or hex_code)

    def house(self, cx, cy, z, sx, sy, wall_h, roof_h, wall_code, roof_code):
        """A box with a pyramid roof (12 triangles)."""
        x0, x1, y0, y1 = cx - sx / 2, cx + sx / 2, cy - sy / 2, cy + sy / 2
        z1 = z + wall_h
        self.face([(x0, y0, z), (x1, y0, z), (x1, y0, z1), (x0, y0, z1)], wall_code)
        self.face([(x1, y0, z), (x1, y1, z), (x1, y1, z1), (x1, y0, z1)], wall_code)
        self.face([(x1, y1, z), (x0, y1, z), (x0, y1, z1), (x1, y1, z1)], wall_code)
        self.face([(x0, y1, z), (x0, y0, z), (x0, y0, z1), (x0, y1, z1)], wall_code)
        apex = (cx, cy, z1 + roof_h)
        corners = [(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)]
        for k in range(4):
            self.face([corners[k], corners[(k + 1) % 4], apex], roof_code)

    def check_inside_hex(self, name):
        """Fail the build if any vertex leaves the hex (a decoration would cross a neighbour)."""
        axes = [(math.cos(math.radians(a)), math.sin(math.radians(a))) for a in (0, 60, 120)]
        for v in self.bm.verts:
            reach = max(abs(v.co.x * ax + v.co.y * ay) for ax, ay in axes)
            if reach > HEX_FLAT_TO_FLAT / 2.0 + 1e-4:
                raise ValueError("%s leaves its hex at (%.2f, %.2f): %.3f" % (
                    name, v.co.x, v.co.y, reach))

    def to_object(self, name):
        self.check_inside_hex(name)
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
# Natural tiles come in two seeded variants ("" and "_v2") that the renderer picks
# between per cell, so a stretch of one biome does not repeat visibly.

def seeded(name, variant):
    """A per-asset, per-variant rng; the seed is fixed text so reruns are identical."""
    return random.Random("%s:%d" % (name, variant))


def trees(b, rng, count, gap, scale, dark, mid, fraction=DECOR_INSET):
    # Keep the widest crown (0.30 * scale) inside the hex.
    fraction = min(fraction, 0.97 - 0.30 * scale[1])
    for x, y in scatter(rng, count, gap, fraction):
        b.conifer(x, y, 0.0, rng.uniform(*scale), dark, mid)


def tufts(b, rng, count, gap, colour, height=(0.14, 0.30), radius=(0.10, 0.17), sides=5):
    for x, y in scatter(rng, count, gap):
        b.cone(x, y, 0.0, rng.uniform(*radius), rng.uniform(*height), sides, colour,
               twist=rng.uniform(0, 1))


def build_forest(v):
    rng = seeded("forest", v)
    b = Builder()
    b.tile_base(FOREST_MID)
    trees(b, rng, 5 - v, 0.5, (1.0, 1.25), FOREST_DEEP, FOREST_MID)
    if v:
        for x, y in scatter(rng, 2, 0.6, 0.6):
            b.rock(rng, x, y, 0.0, 0.12, 0.08, ALPINE_ROCK, MOSS)
    return b


def build_forest_edge(v):
    rng = seeded("forest_edge", v)
    b = Builder()
    b.tile_base(MOSS)
    # Trees on the -x side thinning into grass tufts on the +x side.
    for x, y in scatter(rng, 3, 0.55, 0.78):
        x = max(-0.5, -abs(x) - 0.1 if v == 0 else -abs(x) * 0.8 - 0.15)
        y *= 0.8
        b.conifer(x, y, 0.0, rng.uniform(0.95, 1.3), FOREST_DEEP, FOREST_MID)
    for x, y in scatter(rng, 6, 0.4, 0.78):
        if x > 0.1:
            b.cone(x, y, 0.0, rng.uniform(0.09, 0.14), rng.uniform(0.12, 0.24), 5, GRASS_TAN,
                   twist=rng.uniform(0, 1))
    return b


def build_old_growth(v):
    rng = seeded("old_growth", v)
    b = Builder()
    b.tile_base(OLD_GROWTH_GROUND)
    trees(b, rng, 3, 0.7, (1.4, 1.6), FOREST_DEEP, FOREST_MID)
    for x, y in scatter(rng, 3, 0.5, 0.7):
        b.rock(rng, x, y, 0.0, 0.14, 0.07, MOSS, MOSS)
    return b


def build_grassland(v):
    rng = seeded("grassland", v)
    b = Builder()
    b.tile_base(GRASSLAND)
    tufts(b, rng, 8, 0.4, GRASS_TAN, (0.12, 0.26))
    for x, y in scatter(rng, 3 + v, 0.5, 0.65):
        b.rock(rng, x, y, 0.0, 0.10, 0.06, GRASS_TAN, FLOWER)
    return b


def build_sagebrush(v):
    rng = seeded("sagebrush", v)
    b = Builder()
    b.tile_base(SAND)
    for x, y in scatter(rng, 8, 0.42):
        b.cone(x, y, 0.0, rng.uniform(0.15, 0.24), rng.uniform(0.14, 0.24), 5,
               SAGE if rng.random() < 0.6 else SAGE_DARK, twist=rng.uniform(0, 1))
    return b


def build_alpine(v):
    rng = seeded("alpine", v)
    b = Builder()
    b.tile_base(ALPINE_GROUND)
    big = (-0.15, 0.05) if v == 0 else (0.18, -0.08)
    b.rock(rng, big[0], big[1], 0.0, 0.45, 0.55 if v == 0 else 0.7, ALPINE_ROCK, SNOW)
    for k in range(6):
        a = math.tau * k / 6 + 0.4 + 0.5 * v
        r = rng.uniform(0.62, 0.78)
        b.rock(rng, math.cos(a) * r + big[0], math.sin(a) * r * 0.85 + big[1], 0.0,
               rng.uniform(0.12, 0.2), rng.uniform(0.12, 0.3), ALPINE_ROCK, ALPINE_ROCK)
    return b


def build_alpine_meadow(v):
    rng = seeded("alpine_meadow", v)
    b = Builder()
    b.tile_base(MOSS)
    tufts(b, rng, 6, 0.42, GRASSLAND, (0.10, 0.18), (0.09, 0.14))
    for x, y in scatter(rng, 7, 0.3, 0.7):
        b.cone(x, y, 0.0, 0.05, 0.10, 4, FLOWER, twist=rng.uniform(0, 1))
    for x, y in scatter(rng, 2, 0.6, 0.65):
        b.rock(rng, x, y, 0.0, 0.12, 0.10, ALPINE_ROCK, ALPINE_ROCK)
    return b


def build_subalpine(v):
    rng = seeded("subalpine", v)
    b = Builder()
    b.tile_base(FOREST_MID)
    trees(b, rng, 5, 0.5, (0.6, 0.85), FOREST_DEEP, FOREST_MID)
    for x, y in scatter(rng, 2, 0.6, 0.65):
        b.rock(rng, x, y, 0.0, 0.14, 0.14, ALPINE_ROCK, ALPINE_ROCK)
    return b


def build_alpine_grassland(v):
    rng = seeded("alpine_grassland", v)
    b = Builder()
    b.tile_base(GRASS_TAN)
    tufts(b, rng, 7, 0.4, GRASSLAND, (0.10, 0.22))
    for x, y in scatter(rng, 3, 0.55, 0.68):
        b.rock(rng, x, y, 0.0, 0.15, 0.16, ALPINE_ROCK, SNOW if v else ALPINE_ROCK)
    return b


def build_boreal(v):
    rng = seeded("boreal", v)
    b = Builder()
    b.tile_base(BOREAL_GROUND)
    for x, y in scatter(rng, 6, 0.4, 0.66):
        s = rng.uniform(1.0, 1.4)
        # Spruce: one tall narrow cone on a short trunk.
        b.column(x, y, 0.0, 0.04 * s, 0.15 * s, 4, EARTH_DARK)
        b.cone(x, y, 0.12 * s, 0.22 * s, 0.85 * s, 5, FOREST_DEEP, twist=rng.uniform(0, 1))
    return b


def build_wetland(v):
    rng = seeded("wetland", v)
    b = Builder()
    b.tile_base(WETLAND)
    cx, cy = (0.1, -0.1) if v == 0 else (-0.15, 0.12)
    pool = [(cx + math.cos(math.tau * k / 6 + 0.3) * rng.uniform(0.4, 0.55),
             cy + math.sin(math.tau * k / 6 + 0.3) * rng.uniform(0.3, 0.42), 0.015)
            for k in range(6)]
    b.cap(pool, WATER_SHALLOW)
    for x, y in scatter(rng, 14, 0.26, 0.8):
        if math.hypot(x - cx, y - cy) > 0.55:
            b.cone(x, y, 0.0, 0.05, rng.uniform(0.28, 0.5), 4, MOSS, twist=rng.uniform(0, 1))
    return b


def build_cliff(v):
    rng = seeded("cliff", v)
    b = Builder()
    b.tile_base(ALPINE_GROUND)
    # Terraced ledges stepping up across the tile.
    x0 = -0.4 if v == 0 else 0.4
    step = 0.4 if v == 0 else -0.4
    for k, h in enumerate((0.45, 0.85, 1.25)):
        b.rock(rng, x0 + step * k, 0.15 * (k - 1), 0.0, 0.42 - 0.04 * k, h, ALPINE_ROCK,
               SNOW if k == 2 else ALPINE_DARK)
    return b


def build_road(v):
    b = Builder()
    b.tile_base(ASPHALT)
    # A gravel verge ring edge and a dashed yellow centre line along x.
    b.face(hex_corners(HEX_RADIUS * 0.97, 0.01), ASPHALT)
    for x in (-0.55, 0.0, 0.55):
        b.face([(x - 0.18, -0.045, 0.02), (x + 0.18, -0.045, 0.02),
                (x + 0.18, 0.045, 0.02), (x - 0.18, 0.045, 0.02)], ROAD_LINE)
    return b


def build_river(v):
    rng = seeded("river", v)
    b = Builder()
    b.tile_base(WATER_SHALLOW)
    b.face(hex_corners(HEX_RADIUS * 0.72, 0.012), RIVER_WATER)
    for x, y in scatter(rng, 3, 0.55, 0.6):
        b.face([(x - 0.16, y, 0.03), (x, y - 0.03, 0.03), (x + 0.16, y, 0.03),
                (x, y + 0.03, 0.03)], SNOW)
    return b


def build_lake(v):
    rng = seeded("lake", v)
    b = Builder()
    b.tile_base(WATER_SHALLOW)
    b.face(hex_corners(HEX_RADIUS * 0.9, 0.0), WATER_SHALLOW)
    b.face(hex_corners(HEX_RADIUS * 0.7, 0.012), LAKE_WATER)
    for x, y in scatter(rng, 2, 0.8, 0.5):
        b.face([(x - 0.2, y, 0.03), (x, y - 0.035, 0.03), (x + 0.2, y, 0.03),
                (x, y + 0.035, 0.03)], SNOW)
    return b


def build_fence(v):
    """A structure on grassland: a post-and-rail line crossing the hex along x.
    C59 owns orienting it to its neighbours; this piece is the east-west line."""
    b = Builder()
    b.tile_base(GRASSLAND)
    for k in range(5):
        b.box(-0.72 + 0.36 * k, 0.0, 0.0, 0.07, 0.07, 0.42, TIMBER)
    for z in (0.16, 0.32):
        b.box(0.0, 0.0, z, 1.58, 0.035, 0.035, TIMBER)
    return b


def build_railway(v):
    b = Builder()
    b.tile_base(GRAVEL)
    b.box(0.0, 0.0, 0.0, 2.0 * 0.96, 0.62, 0.05, GRAVEL, ASPHALT)
    for k in range(7):
        b.face([(-0.84 + 0.28 * k - 0.05, -0.36, 0.06), (-0.84 + 0.28 * k + 0.05, -0.36, 0.06),
                (-0.84 + 0.28 * k + 0.05, 0.36, 0.06), (-0.84 + 0.28 * k - 0.05, 0.36, 0.06)],
               TIMBER)
    for y in (-0.2, 0.2):
        b.box(0.0, y, 0.06, 1.8, 0.05, 0.05, RAIL_STEEL)
    return b


def build_urban(v):
    rng = seeded("urban", v)
    b = Builder()
    b.tile_base(URBAN_GROUND)
    for x, y in scatter(rng, 4, 0.6, 0.62):
        w = rng.uniform(0.3, 0.42)
        b.house(x, y, 0.0, w, rng.uniform(0.3, 0.42), rng.uniform(0.18, 0.34),
                rng.uniform(0.12, 0.2), WALL_LIGHT, ROOF_RED)
    return b


def build_overpass(v):
    """The generic overpass tile: a mossy earthen deck over grassland. Overpass is a
    structure placed on a tile, so the renderer prefers a biome-specific crossing model
    where one exists (crossing_overpass_forest) and this is the fallback."""
    rng = seeded("overpass", v)
    b = Builder()
    b.tile_base(GRASSLAND)
    foot = hex_corners(OVERPASS_DECK_RADIUS, 0.0)
    deck = hex_corners(OVERPASS_DECK_RADIUS * 0.84, OVERPASS_DECK_HEIGHT)
    b.ring_wall(foot, deck, EARTH)
    b.cap(deck, MOSS)
    for x, y in scatter(rng, 5, 0.34, 0.55):
        b.cone(x, y, OVERPASS_DECK_HEIGHT, 0.1, 0.12, 5, GRASS_TAN, twist=rng.uniform(0, 1))
    return b


OVERPASS_DECK_HEIGHT = 0.5
OVERPASS_DECK_RADIUS = HEX_RADIUS * 0.96


def build_crossing_overpass_forest(v):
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
    return b


# Every id in game/data/tiles.json, with how many seeded variants it has. A tile with
# two variants writes tile_<id>.glb and tile_<id>_v2.glb.
TILES = {
    "forest": (build_forest, 2),
    "forest_edge": (build_forest_edge, 2),
    "old_growth": (build_old_growth, 2),
    "grassland": (build_grassland, 2),
    "sagebrush": (build_sagebrush, 2),
    "alpine": (build_alpine, 2),
    "alpine_meadow": (build_alpine_meadow, 2),
    "subalpine": (build_subalpine, 2),
    "alpine_grassland": (build_alpine_grassland, 2),
    "boreal": (build_boreal, 2),
    "wetland": (build_wetland, 2),
    "cliff": (build_cliff, 2),
    "road": (build_road, 1),
    "river": (build_river, 1),
    "lake": (build_lake, 1),
    "fence": (build_fence, 1),
    "railway": (build_railway, 1),
    "urban": (build_urban, 1),
    "overpass": (build_overpass, 1),
}


def _asset(name, builder, variant):
    def make():
        return builder(variant).to_object(name)
    return make


ASSETS = {}
for _id, (_builder, _count) in TILES.items():
    for _v in range(_count):
        _name = "tile_" + _id + ("_v%d" % (_v + 1) if _v else "")
        ASSETS[_name] = _asset(_name, _builder, _v)
ASSETS["crossing_overpass_forest"] = _asset("crossing_overpass_forest",
                                             build_crossing_overpass_forest, 0)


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
