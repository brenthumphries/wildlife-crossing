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

    def rod(self, p0, p1, width, z, height, hex_code, top_code=None, ends=True):
        """A box along the line p0 -> p1 (x, y), `width` across, standing on z. With
        height 0 it is a flat ribbon (the top face only). `ends=False` leaves the end
        faces off, for pieces that run on into the next tile (6 triangles, not 10)."""
        dx, dy = p1[0] - p0[0], p1[1] - p0[1]
        length = math.hypot(dx, dy)
        dx, dy = dx / length, dy / length
        nx, ny = -dy * width / 2, dx * width / 2
        z1 = z + height
        def pt(p, side, zz):
            return (p[0] + nx * side, p[1] + ny * side, zz)
        self.face([pt(p0, -1, z1), pt(p1, -1, z1), pt(p1, 1, z1), pt(p0, 1, z1)],
                  top_code or hex_code)
        if height <= 0:
            return
        self.face([pt(p1, 1, z), pt(p0, 1, z), pt(p0, 1, z1), pt(p1, 1, z1)], hex_code)
        self.face([pt(p0, -1, z), pt(p1, -1, z), pt(p1, -1, z1), pt(p0, -1, z1)], hex_code)
        if ends:
            self.face([pt(p1, -1, z), pt(p1, 1, z), pt(p1, 1, z1), pt(p1, -1, z1)], hex_code)
            self.face([pt(p0, 1, z), pt(p0, -1, z), pt(p0, -1, z1), pt(p0, 1, z1)], hex_code)

    def loft(self, sections, colours):
        """Skin a ribbon along x. `sections` is [(x, [(y, z), ...])] in ascending x, every
        profile running left to right over the top; `colours[i][j]` colours the face of
        profile segment j between section i and i + 1."""
        for i in range(len(sections) - 1):
            x0, prof0 = sections[i]
            x1, prof1 = sections[i + 1]
            for j in range(len(prof0) - 1):
                self.face([(x0, prof0[j][0], prof0[j][1]), (x1, prof1[j][0], prof1[j][1]),
                           (x1, prof1[j + 1][0], prof1[j + 1][1]),
                           (x0, prof0[j + 1][0], prof0[j + 1][1])], colours[i][j])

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


# --- C59: edge-joined pieces (road, railway, fence) --------------------------
# A piece has an "arm" to each hex edge named by a six-bit mask. Edge e is at 60*e degrees
# counter-clockwise from +x (edge 0 = east), so rotating a piece by k steps maps edge e to
# e + k. Only one model per rotation class is built (the canonical mask, the smallest of
# its six rotations); the renderer rotates it into place. This must match
# TileOrientation in the game.
EDGE_COUNT = 6


def rotate_mask(mask, steps):
    steps %= EDGE_COUNT
    return ((mask << steps) | (mask >> (EDGE_COUNT - steps))) & 0b111111


def canonical_mask(mask):
    return min(rotate_mask(mask, k) for k in range(EDGE_COUNT))


CANONICAL_MASKS = sorted({canonical_mask(m) for m in range(64)})
ARM_REACH = HEX_FLAT_TO_FLAT / 2.0


def arm_end(e, r):
    a = math.radians(60 * e)
    return (math.cos(a) * r, math.sin(a) * r)


def arms_of(mask):
    return [e for e in range(EDGE_COUNT) if mask >> e & 1]


ROAD_WIDTH = 0.7
ROAD_RISE = 0.03
ROAD_LINE_RISE = 0.045
ROAD_LINE_WIDTH = 0.07
RAIL_BED_WIDTH = 0.62
RAIL_GAUGE = 0.34
FENCE_POST = 0.07
FENCE_POST_HEIGHT = 0.42
FENCE_RAIL = 0.035
FENCE_RAIL_HEIGHTS = (0.14, 0.30)
FENCE_POST_REACHES = (0.4, 0.8)


def build_road_piece(mask):
    """Asphalt ribbons from the hub to each arm's edge midpoint over a gravel verge,
    with a yellow dash on every arm."""
    b = Builder()
    b.tile_base(GRAVEL)
    for e in arms_of(mask):
        b.rod((0, 0), arm_end(e, ARM_REACH), ROAD_WIDTH, ROAD_RISE, 0.0, ASPHALT)
        b.rod(arm_end(e, 0.35), arm_end(e, 0.65), ROAD_LINE_WIDTH, ROAD_LINE_RISE, 0.0, ROAD_LINE)
    return b


def build_rail_piece(mask):
    """A gravel bed with timber sleepers and two steel rails along each arm, over grass."""
    b = Builder()
    b.tile_base(GRASSLAND)
    for e in arms_of(mask):
        end = arm_end(e, ARM_REACH)
        b.rod((0, 0), end, RAIL_BED_WIDTH, ROAD_RISE, 0.0, GRAVEL)
        for reach in (0.25, 0.55, 0.85):
            c = arm_end(e, reach)
            a = math.radians(60 * e)
            half = 0.25
            b.rod((c[0] - math.cos(a + math.pi / 2) * half, c[1] - math.sin(a + math.pi / 2) * half),
                  (c[0] + math.cos(a + math.pi / 2) * half, c[1] + math.sin(a + math.pi / 2) * half),
                  0.09, ROAD_LINE_RISE, 0.0, TIMBER)
        for side in (-1, 1):
            a = math.radians(60 * e + 90)
            off = (math.cos(a) * RAIL_GAUGE / 2 * side, math.sin(a) * RAIL_GAUGE / 2 * side)
            b.rod(off, (end[0] + off[0], end[1] + off[1]), 0.04, ROAD_LINE_RISE, 0.04,
                  RAIL_STEEL, ends=False)
    return b


def build_fence_piece(mask):
    """Grass with a post at the hub and two rails and two posts along each arm."""
    b = Builder()
    b.tile_base(GRASSLAND)
    post_points = [(0.0, 0.0)] + [arm_end(e, r) for e in arms_of(mask) for r in FENCE_POST_REACHES]
    for e in arms_of(mask):
        end = arm_end(e, ARM_REACH)
        for z in FENCE_RAIL_HEIGHTS:
            b.rod((0, 0), end, FENCE_RAIL, z, FENCE_RAIL, TIMBER, ends=False)
    for x, y in post_points:
        b.box(x, y, 0.0, FENCE_POST, FENCE_POST, FENCE_POST_HEIGHT, TIMBER)
    return b


# --- C59: crossings -----------------------------------------------------------
# One model per type x biome x shape. The piece's axis is x: "" is a mid-span tile joined
# to both x neighbours, "_end" is joined on -x and ramps or opens on +x, "_single" is a
# whole structure on one tile. The renderer rotates the piece so its axis follows the span
# (ADR 0016), so a span of n tiles reads as one structure.
CROSSING_TYPES = ("overpass", "underpass", "corridor")
CROSSING_BIOMES = ("forest", "grassland", "alpine")
CROSSING_SHAPES = {"": "mid", "_end": "end", "_single": "single"}

BIOME_LOOK = {
    "forest": {"ground": FOREST_MID, "slope": EARTH, "deck": MOSS},
    "grassland": {"ground": GRASSLAND, "slope": EARTH, "deck": GRASS_TAN},
    "alpine": {"ground": ALPINE_GROUND, "slope": ALPINE_DARK, "deck": MOSS},
}

OVERPASS_HEIGHT = 0.5
OVERPASS_FOOT = 0.52
OVERPASS_TOP = 0.32
OVERPASS_RAMP_START = 0.3
OVERPASS_RAMP_TOP = 0.45
UNDERPASS_HEIGHT = 0.3
UNDERPASS_TOP_SCALE = 0.8
UNDERPASS_FOOT_SCALE = 0.96
CORRIDOR_HEIGHT = 0.12
CORRIDOR_FOOT = 0.5
CORRIDOR_TOP = 0.34
CORRIDOR_TIP = 0.1


def ribbon_profile(foot, top, height):
    return [(-foot, 0.0), (-top, height), (top, height), (foot, 0.0)]


def ribbon_sections(shape, flat_profile, end_profile, ramp_from):
    """Sections of a ribbon along x and the x range of its flat top."""
    if shape == "mid":
        return [(-1.0, flat_profile), (1.0, flat_profile)], (-0.7, 0.7)
    if shape == "end":
        return [(-1.0, flat_profile), (ramp_from, flat_profile), (1.0, end_profile)], (-0.7, ramp_from - 0.1)
    return [(-1.0, end_profile), (-ramp_from, flat_profile), (ramp_from, flat_profile),
            (1.0, end_profile)], (-ramp_from + 0.1, ramp_from - 0.1)


def decorate(b, rng, biome, span, z, half_width, count, gap):
    """Plantings for a biome along the flat top of a structure."""
    points = []
    tries = 0
    while len(points) < count and tries < 400:
        tries += 1
        x = rng.uniform(*span)
        y = rng.uniform(-half_width, half_width)
        if all(math.hypot(x - px, y - py) >= gap for px, py in points):
            points.append((x, y))
    for x, y in points:
        if biome == "forest":
            if rng.random() < 0.6:
                b.conifer(x, y, z, rng.uniform(0.42, 0.55), FOREST_DEEP, FOREST_MID)
            else:
                b.cone(x, y, z, 0.1, 0.12, 5, FOREST_MID, twist=rng.uniform(0, 1))
        elif biome == "grassland":
            pick = rng.random()
            if pick < 0.5:
                b.cone(x, y, z, 0.1, rng.uniform(0.12, 0.2), 5, GRASSLAND, twist=rng.uniform(0, 1))
            elif pick < 0.8:
                b.cone(x, y, z, 0.12, 0.12, 5, SAGE_DARK, twist=rng.uniform(0, 1))
            else:
                b.cone(x, y, z, 0.05, 0.1, 4, FLOWER, twist=rng.uniform(0, 1))
        else:
            if rng.random() < 0.5:
                b.rock(rng, x, y, z, 0.07, 0.07, ALPINE_ROCK, ALPINE_ROCK)
            else:
                b.cone(x, y, z, 0.06, 0.1, 4, FLOWER, twist=rng.uniform(0, 1))


def build_overpass_crossing(biome, shape):
    """An earthen vegetated deck 0.5 high on a ramped footing, planted for its biome
    (art-direction section 4)."""
    look = BIOME_LOOK[biome]
    rng = random.Random("overpass_%s_%s" % (biome, shape))
    b = Builder()
    b.tile_base(look["ground"])
    flat = ribbon_profile(OVERPASS_FOOT, OVERPASS_TOP, OVERPASS_HEIGHT)
    ramp = [(-OVERPASS_FOOT, 0.0), (-OVERPASS_RAMP_TOP, 0.0), (OVERPASS_RAMP_TOP, 0.0),
            (OVERPASS_FOOT, 0.0)]
    sections, span = ribbon_sections(shape, flat, ramp, OVERPASS_RAMP_START)
    slope, deck = look["slope"], look["deck"]
    colours = []
    for k in range(len(sections) - 1):
        ramping = sections[k][1] is ramp or sections[k + 1][1] is ramp
        colours.append([slope, EARTH if ramping else deck, slope])
    b.loft(sections, colours)
    decorate(b, rng, biome, span, OVERPASS_HEIGHT, 0.14,
             {"mid": 4, "end": 3, "single": 2}[shape], 0.34)
    return b


BRIDGE_HALF_WIDTH = 0.3     # half the deck's width along the road (x)
BRIDGE_ABUTMENT = 0.42      # |y| of each abutment face: just clear of the road's half-width 0.35
BRIDGE_FOOT = 0.92          # |y| where each ramp meets the ground, inside DECOR_INSET of the hex
BRIDGE_FOOT_RISE = 0.02     # the ramp's lip at its foot, so no face is degenerate
BRIDGE_SLAB = 0.1           # deck thickness over the road
BRIDGE_PLANT_X = 0.22       # plantings stay this far from the deck's centre line along x
BRIDGE_PLANT_Y = 0.36       # and this far across it, on the flat deck over the road


def build_overpass_bridge(biome):
    """A wildlife bridge across a road (art-direction section 11, 2026-12-09): no tile base,
    so the road model underneath stays visible. The road runs along x; the planted deck
    runs across it along y at OVERPASS_HEIGHT, carried on earthen ramps that land on the
    shoulders. The renderer turns it to cross the road on every covered road tile."""
    look = BIOME_LOOK[biome]
    rng = random.Random("overpass_bridge_%s" % biome)
    b = Builder()
    w, a, f, h, lip = BRIDGE_HALF_WIDTH, BRIDGE_ABUTMENT, BRIDGE_FOOT, OVERPASS_HEIGHT, BRIDGE_FOOT_RISE
    under = h - BRIDGE_SLAB
    deck, slope = look["deck"], look["slope"]
    for s in (1.0, -1.0):
        # Ramp top, from the deck edge down to the shoulder (counter-clockwise from above).
        top = [(-w, s * a, h), (w, s * a, h), (w, s * f, lip), (-w, s * f, lip)]
        b.face(top if s > 0 else top[::-1], deck)
        # Ramp sides, facing +x and -x.
        side = [(w, s * a, 0.0), (w, s * f, 0.0), (w, s * f, lip), (w, s * a, h)]
        b.face(side if s > 0 else side[::-1], slope)
        side = [(-w, s * f, 0.0), (-w, s * a, 0.0), (-w, s * a, h), (-w, s * f, lip)]
        b.face(side if s > 0 else side[::-1], slope)
        # Abutment face toward the road, under the slab.
        wall = [(-w, s * a, 0.0), (w, s * a, 0.0), (w, s * a, under), (-w, s * a, under)]
        b.face(wall if s > 0 else wall[::-1], ALPINE_ROCK)
    # The deck slab over the road, planted on top, open underneath.
    b.box(0.0, 0.0, under, 2 * w, 2 * a, BRIDGE_SLAB, ALPINE_DARK, top_code=deck)
    b.face([(-w, -a, under), (-w, a, under), (w, a, under), (w, -a, under)], EARTH_DARK)
    decorate_bridge(b, rng, biome, h)
    return b


def decorate_bridge(b, rng, biome, z):
    """Plantings for a biome on the bridge deck: the same palette as `decorate`, laid
    across the road rather than along it."""
    points = []
    tries = 0
    while len(points) < 3 and tries < 400:
        tries += 1
        x = rng.uniform(-BRIDGE_PLANT_X, BRIDGE_PLANT_X)
        y = rng.uniform(-BRIDGE_PLANT_Y, BRIDGE_PLANT_Y)
        if all(math.hypot(x - px, y - py) >= 0.26 for px, py in points):
            points.append((x, y))
    for x, y in points:
        if biome == "forest":
            b.conifer(x, y, z, rng.uniform(0.42, 0.55), FOREST_DEEP, FOREST_MID)
        elif biome == "grassland":
            b.cone(x, y, z, 0.1, rng.uniform(0.12, 0.2), 5, GRASSLAND, twist=rng.uniform(0, 1))
        else:
            b.rock(rng, x, y, z, 0.07, 0.07, ALPINE_ROCK, ALPINE_ROCK)


def portal(b, side, foot_x, top_x, height):
    """A dark tunnel mouth with a stone rim on the +x (side = 1) or -x slope of a mound."""
    def surface_x(z, inset):
        return side * (foot_x - (foot_x - top_x) * z / height + inset)
    for half, shoulder, peak, inset, colour in (
            (0.29, 0.17, 0.27, 0.004, ALPINE_ROCK), (0.22, 0.13, 0.21, 0.008, EARTH_DARK)):
        outline = [(-half, 0.0), (half, 0.0), (half, shoulder), (0.0, peak), (-half, shoulder)]
        if side < 0:
            outline.reverse()
        b.face([(surface_x(z, inset), y, z) for y, z in outline], colour)


def build_underpass_crossing(biome, shape):
    """A road embankment over a culvert: a low mound with an asphalt strip across its
    top and, at an open end, a stone-rimmed tunnel mouth."""
    look = BIOME_LOOK[biome]
    rng = random.Random("underpass_%s_%s" % (biome, shape))
    b = Builder()
    b.tile_base(look["ground"])
    foot = hex_corners(HEX_RADIUS * UNDERPASS_FOOT_SCALE, 0.0)
    top = hex_corners(HEX_RADIUS * UNDERPASS_TOP_SCALE, UNDERPASS_HEIGHT)
    b.ring_wall(foot, top, look["slope"] if biome != "forest" else MOSS)
    b.cap(top, look["deck"] if biome != "forest" else MOSS)
    b.rod((0.0, -0.75), (0.0, 0.75), 0.4, UNDERPASS_HEIGHT + 0.015, 0.0, ASPHALT)
    b.rod((0.0, -0.6), (0.0, -0.3), ROAD_LINE_WIDTH, UNDERPASS_HEIGHT + 0.03, 0.0, ROAD_LINE)
    b.rod((0.0, 0.3), (0.0, 0.6), ROAD_LINE_WIDTH, UNDERPASS_HEIGHT + 0.03, 0.0, ROAD_LINE)
    foot_x = HEX_FLAT_TO_FLAT / 2.0 * UNDERPASS_FOOT_SCALE
    top_x = HEX_FLAT_TO_FLAT / 2.0 * UNDERPASS_TOP_SCALE
    if shape in ("end", "single"):
        portal(b, 1, foot_x, top_x, UNDERPASS_HEIGHT)
    if shape == "single":
        portal(b, -1, foot_x, top_x, UNDERPASS_HEIGHT)
    for sx in (-1, 1):
        for sy in (-1, 1):
            x, y = 0.55 * sx, 0.3 * sy
            if biome == "forest":
                b.conifer(x, y, UNDERPASS_HEIGHT, rng.uniform(0.4, 0.5), FOREST_DEEP, FOREST_MID)
            elif biome == "grassland":
                b.cone(x, y, UNDERPASS_HEIGHT, 0.11, rng.uniform(0.12, 0.2), 5, GRASS_TAN,
                       twist=rng.uniform(0, 1))
            else:
                b.rock(rng, x, y, UNDERPASS_HEIGHT, 0.08, 0.08, ALPINE_ROCK, ALPINE_ROCK)
    return b


def build_corridor_crossing(biome, shape):
    """A hedgerow of native cover along the span: a low planted bank with biome trees,
    shrubs or rocks on it, tapering away at an open end."""
    look = BIOME_LOOK[biome]
    rng = random.Random("corridor_%s_%s" % (biome, shape))
    b = Builder()
    b.tile_base(look["ground"])
    flat = ribbon_profile(CORRIDOR_FOOT, CORRIDOR_TOP, CORRIDOR_HEIGHT)
    tip = [(-CORRIDOR_TIP, 0.0), (-CORRIDOR_TIP / 2, CORRIDOR_HEIGHT), (CORRIDOR_TIP / 2, CORRIDOR_HEIGHT),
           (CORRIDOR_TIP, 0.0)]
    sections, span = ribbon_sections(shape, flat, tip, 0.2)
    sections = [(min(max(x, -0.78), 0.78), prof) if prof is tip else (x, prof)
                for x, prof in sections]
    bank = MOSS
    b.loft(sections, [[bank, bank, bank] for _ in range(len(sections) - 1)])
    decorate(b, rng, biome, span, CORRIDOR_HEIGHT, 0.12,
             {"mid": 4, "end": 3, "single": 2}[shape], 0.32)
    return b


CROSSING_BUILDERS = {"overpass": build_overpass_crossing, "underpass": build_underpass_crossing,
                     "corridor": build_corridor_crossing}


# --- C59: props ---------------------------------------------------------------
# Few and small (60 triangles each). They sit on a straight road or rail tile, along x, and
# the renderer rotates them to the tile's axis.
CAR_COLOURS = {"car": ROOF_RED, "truck": WATER_DEEP}
TYRE = EARTH_DARK


def build_prop_car():
    b = Builder()
    z = ROAD_RISE
    b.box(0.0, -0.17, z, 0.4, 0.2, 0.05, TYRE)
    b.box(0.0, -0.17, z + 0.05, 0.48, 0.22, 0.08, ROOF_RED)
    b.box(-0.03, -0.17, z + 0.13, 0.26, 0.19, 0.08, WALL_LIGHT, SNOW)
    return b


def build_prop_truck():
    b = Builder()
    z = ROAD_RISE
    b.box(0.0, -0.17, z, 0.8, 0.22, 0.05, TYRE)
    b.box(0.2, -0.17, z + 0.05, 0.28, 0.24, 0.2, WATER_DEEP, WATER_DEEP)
    b.box(-0.18, -0.17, z + 0.05, 0.52, 0.26, 0.26, WALL_LIGHT, SNOW)
    return b


def build_prop_train():
    """A locomotive, pointing +x, on the rails."""
    b = Builder()
    z = ROAD_LINE_RISE + 0.04
    b.box(0.0, 0.0, z, 0.84, 0.26, 0.04, TYRE)
    b.box(0.08, 0.0, z + 0.04, 0.84, 0.3, 0.2, WATER_DEEP, WATER_DEEP)
    b.box(-0.2, 0.0, z + 0.24, 0.3, 0.32, 0.14, ROOF_RED, ROOF_RED)
    b.column(0.32, 0.0, z + 0.24, 0.07, 0.16, 4, RAIL_STEEL)
    return b


def build_prop_wagon():
    b = Builder()
    z = ROAD_LINE_RISE + 0.04
    b.box(0.0, 0.0, z, 1.5, 0.26, 0.04, TYRE)
    b.box(0.0, 0.0, z + 0.04, 1.6, 0.3, 0.24, TIMBER, ROOF_RED)
    return b


def build_urban_cluster(v):
    """The town: a tall hall with a steeple at the centre and a ring of houses round it."""
    b = Builder()
    b.tile_base(URBAN_GROUND)
    b.house(0.0, 0.0, 0.0, 0.34, 0.34, 0.42, 0.3, WALL_LIGHT, ROOF_RED)
    b.cone(0.0, 0.0, 0.72, 0.1, 0.34, 4, ROOF_RED, twist=math.pi / 4)
    for k in range(5):
        a = math.radians(30 + 72 * k)
        b.house(math.cos(a) * 0.62, math.sin(a) * 0.62, 0.0, 0.28, 0.26,
                0.16 + 0.04 * (k % 3), 0.12, WALL_LIGHT, ROOF_RED)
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
def _crossing_asset(name, kind, biome, shape):
    def make():
        return CROSSING_BUILDERS[kind](biome, shape).to_object(name)
    return make


for _kind in CROSSING_TYPES:
    for _biome in CROSSING_BIOMES:
        for _suffix, _shape in CROSSING_SHAPES.items():
            _name = "crossing_%s_%s%s" % (_kind, _biome, _suffix)
            ASSETS[_name] = _crossing_asset(_name, _kind, _biome, _shape)

# The overpass bridge drawn across each covered road tile (no tile base; see build_overpass_bridge).
for _biome in CROSSING_BIOMES:
    _name = "crossing_overpass_%s_bridge" % _biome
    ASSETS[_name] = (lambda n, bm: (lambda: build_overpass_bridge(bm).to_object(n)))(_name, _biome)


def _piece_asset(name, builder, mask):
    def make():
        return builder(mask).to_object(name)
    return make


# Road and railway pieces join at two or more arms (the renderer extends a lone arm to a
# straight piece); a fence can also end, so it has every rotation class.
for _mask in CANONICAL_MASKS:
    if bin(_mask).count("1") >= 2:
        for _cls, _builder in (("road", build_road_piece), ("railway", build_rail_piece)):
            _name = "tile_%s_m%02d" % (_cls, _mask)
            ASSETS[_name] = _piece_asset(_name, _builder, _mask)
    _name = "tile_fence_m%02d" % _mask
    ASSETS[_name] = _piece_asset(_name, build_fence_piece, _mask)

ASSETS["tile_urban_v2"] = _asset("tile_urban_v2", build_urban_cluster, 0)
for _prop, _fn in (("prop_car", build_prop_car), ("prop_truck", build_prop_truck),
                   ("prop_train", build_prop_train), ("prop_wagon", build_prop_wagon)):
    ASSETS[_prop] = (lambda n, f: (lambda: f().to_object(n)))(_prop, _fn)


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
