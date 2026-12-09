"""Generates the Wildlife Crossing species billboard sprite sheets (C60).

Runs inside headless Blender:

    blender -b --factory-startup -P generate_species.py -- --out game/assets/sprites/species \
        [--only elk] [--blend game/assets/source/blender/species.blend] [--contact FILE]

`tools/species_sprites.py` wraps that command. Each of the eight launch species is a
low-poly model built by script (tapered boxes and tubes, flat-shaded, per-face vertex
colour from the art-direction palette), posed by parameters for an idle and a walk
cycle, and rendered by an orthographic camera into pixel-art frames:

  * `<species>_idle.png` and `<species>_walk.png`: 6 columns of frames, 8 rows of
    directions, 64 px cells, transparent background, a 1 px dark outline.
  * `species_sprites.json`: the grid, the frame rates and each species' world width and
    anchor, which the game reads so a quad matches the render.

Direction convention (shared with `AgentBillboards.direction_row` in the game): the
camera looks along +Y with screen-right +X. Row k shows the animal heading
(cos(k*45 deg), sin(k*45 deg)) in (right, away): row 0 faces screen-right, row 2 faces
away from the camera, row 4 faces screen-left, row 6 faces the camera.

Light matches the renderer's sun (pitch -50, yaw -35, warm white) as seen from the
fixed camera frame. Everything is deterministic: no randomness, no timestamps.
"""
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Vector

CELL = 64
DIRECTIONS = 8
IDLE_FRAMES = 6
WALK_FRAMES = 6
IDLE_FPS = 3.0
WALK_FPS = 8.0
# The camera looks down at this angle. Billboards face the game camera at any tilt, so
# this is only the angle the animal's body is drawn from.
ELEVATION_DEG = 38.0
# Pixels kept clear round the animal for the outline, and the margin left in the fit.
FIT_MARGIN_PX = 3
OUTLINE = (0x2B / 255.0, 0x21 / 255.0, 0x18 / 255.0)
# The game's sun (WorldRenderer3D): pitch -50, yaw -35, as a Godot travel direction
# converted to this camera frame (X right, Y away, Z up). Colour is SUN_COLOR.
GODOT_SUN_PITCH = -50.0
GODOT_SUN_YAW = -35.0
SUN_COLOUR = (1.0, 0.95, 0.86)
SUN_STRENGTH = 2.6
AMBIENT_COLOUR = (0.92, 0.88, 0.80)
AMBIENT_STRENGTH = 0.55

# Chunkier bodies read better at 64 px than true proportions do.
WIDTH_BOOST = 1.3
HORN_SCALE = {"caribou": 1.35, "pronghorn": 1.6, "bighorn": 1.45, "elk": 1.1}

SPECIES_ORDER = ["grizzly_bear", "elk", "pronghorn", "mountain_caribou",
                 "wolverine", "gray_wolf", "canada_lynx", "bighorn_sheep"]


def srgb_to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def colour(hex_code):
    h = hex_code.lstrip("#")
    r, g, b = (int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4))
    return (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), 1.0)


# --- geometry -------------------------------------------------------------------

class Builder:
    """Collects coloured faces into one bmesh."""

    def __init__(self):
        self.bm = bmesh.new()
        self.layer = self.bm.loops.layers.float_color.new("Color")
        self.points = []

    def tbox(self, a, b, size_a, size_b, base, top=None, belly=None, up=(0, 0, 1)):
        """A box from point a to point b whose cross-section runs from size_a to size_b
        (width, height each). Faces facing up take `top`, facing down `belly`."""
        a, b = Vector(a), Vector(b)
        d = b - a
        if d.length < 1e-6:
            return
        d.normalize()
        upv = Vector(up)
        if abs(d.dot(upv)) > 0.98:
            upv = Vector((1, 0, 0))
        s = d.cross(upv).normalized()
        u = s.cross(d).normalized()
        ring_a = [a + s * (size_a[0] / 2) * sx + u * (size_a[1] / 2) * sy
                  for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        ring_b = [b + s * (size_b[0] / 2) * sx + u * (size_b[1] / 2) * sy
                  for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        verts_a = [self.bm.verts.new(p) for p in ring_a]
        verts_b = [self.bm.verts.new(p) for p in ring_b]
        self.points.extend(ring_a + ring_b)
        quads = [verts_a[::-1], verts_b]
        for k in range(4):
            quads.append([verts_a[k], verts_a[(k + 1) % 4], verts_b[(k + 1) % 4], verts_b[k]])
        centre = (a + b) / 2
        for quad in quads:
            f = self.bm.faces.new(quad)
            f.smooth = False
            # Face the normal away from the box centre, whatever the winding came out as.
            if (f.calc_center_median() - centre).dot(f.normal) < 0:
                f.normal_flip()
            n = f.normal
            code = base
            if n.z > 0.55 and top:
                code = top
            elif n.z < -0.55 and belly:
                code = belly
            c = colour(code)
            for loop in f.loops:
                loop[self.layer] = c

    def tube(self, pts, radius_a, radius_b, base, top=None):
        """A chain of square-section boxes along `pts`, tapering from radius_a to radius_b."""
        n = len(pts) - 1
        for k in range(n):
            ra = radius_a + (radius_b - radius_a) * k / n
            rb = radius_a + (radius_b - radius_a) * (k + 1) / n
            self.tbox(pts[k], pts[k + 1], (ra * 2, ra * 2), (rb * 2, rb * 2), base, top)

    def lowest_z(self, only_feet=None):
        return min(p.z for p in (only_feet if only_feet is not None else self.points))

    def translate(self, offset):
        bmesh.ops.translate(self.bm, vec=offset, verts=self.bm.verts)

    def rotate_z(self, angle):
        bmesh.ops.rotate(self.bm, cent=(0, 0, 0), matrix=__import__("mathutils").Matrix.Rotation(angle, 3, "Z"),
                         verts=self.bm.verts)

    def to_mesh(self, name):
        mesh = bpy.data.meshes.new(name)
        self.bm.to_mesh(mesh)
        return mesh


class Frame:
    """A local frame for a head: origin, pitch (nose down positive) in the XZ plane."""

    def __init__(self, origin, pitch_deg):
        self.o = Vector(origin)
        self.c = math.cos(math.radians(pitch_deg))
        self.s = math.sin(math.radians(pitch_deg))

    def p(self, x, y, z):
        return (self.o.x + x * self.c + z * self.s, self.o.y + y,
                self.o.z - x * self.s + z * self.c)


def swing_point(origin, length, angle_deg):
    """The point `length` below `origin`, turned forward (+X) by angle_deg."""
    a = math.radians(angle_deg)
    return (origin[0] + length * math.sin(a), origin[1], origin[2] - length * math.cos(a))


# --- species --------------------------------------------------------------------
# Lengths in metres, from published body measurements (shoulder height, body length),
# rounded to read at 64 px. x is forward, y is left, z is up.

SPECIES = {
    "grizzly_bear": dict(
        length=1.55, width=0.72, depth=0.62, rump_depth=0.55, belly=0.46,
        leg_w=0.24, leg_bend=-8, leg_swing=17, foot_len=0.12,
        hump=0.34, neck=(0.26, 4, 0.52), head=(0.56, 0.44, 0.40, 0.6), head_drop=16,
        ear=(0.15, 0.11, 0.13), ear_y=0.17, tail=(0.12, 0.10),
        body="#6B4A32", top="#8B6B4A", belly_c="#5A4030", leg="#4E3626", foot="#D9CDB0", muzzle="#A88A66", nose="#1E1612",
        neck_c="#6B4A32"),
    "elk": dict(
        length=1.9, width=0.62, depth=0.62, rump_depth=0.56, belly=0.82,
        leg_w=0.14, leg_bend=6, leg_swing=22, foot_len=0.10,
        hump=0.0, neck=(0.62, 38, 0.30), head=(0.50, 0.24, 0.26, 0.5), head_drop=14,
        ear=(0.16, 0.05, 0.10), ear_y=0.15, tail=(0.10, 0.12),
        body="#B58A56", top="#B58A56", belly_c="#D8C49A", leg="#6E5038", foot="#2A2018", muzzle="#8F6C46", nose="#1E1612",
        neck_c="#5A3E2A", rump="#E4D2A8", rump_box=(0.30, 0.64, 0.46),
        antlers="elk"),
    "pronghorn": dict(
        length=1.25, width=0.42, depth=0.44, rump_depth=0.42, belly=0.62,
        leg_w=0.09, leg_bend=8, leg_swing=26, foot_len=0.07,
        hump=0.0, neck=(0.38, 45, 0.22), head=(0.36, 0.17, 0.19, 0.5), head_drop=12,
        ear=(0.12, 0.04, 0.07), ear_y=0.10, tail=(0.06, 0.06),
        body="#C48A4E", top="#B5793F", belly_c="#F1E9D6", leg="#B98350", foot="#2A2018", muzzle="#B98350", nose="#1E1612",
        neck_c="#C48A4E", rump="#F6F0E2", rump_box=(0.30, 0.46, 0.34), throat="#F6F0E2", cheek="#F6F0E2",
        antlers="pronghorn"),
    "mountain_caribou": dict(
        length=1.75, width=0.58, depth=0.58, rump_depth=0.52, belly=0.70,
        leg_w=0.15, leg_bend=5, leg_swing=21, foot_len=0.14,
        hump=0.0, neck=(0.50, 30, 0.34), head=(0.48, 0.24, 0.26, 0.55), head_drop=14,
        ear=(0.13, 0.05, 0.09), ear_y=0.14, tail=(0.08, 0.10),
        body="#7C6A5A", top="#6F5E4F", belly_c="#CFC6B6", leg="#8A7A68", foot="#2A2018", muzzle="#5A4A3E", nose="#1E1612",
        neck_c="#E6DED0", rump="#EDE5D6", rump_box=(0.22, 0.60, 0.38), sock="#EDE5D6",
        antlers="caribou"),
    "wolverine": dict(
        length=0.92, width=0.34, depth=0.32, rump_depth=0.34, belly=0.15,
        leg_w=0.12, leg_bend=-10, leg_swing=22, foot_len=0.10,
        hump=0.0, neck=(0.12, 5, 0.26), head=(0.26, 0.24, 0.22, 0.6), head_drop=4,
        ear=(0.07, 0.06, 0.07), ear_y=0.10, tail=(0.34, 0.18),
        body="#3E2C22", top="#34251D", belly_c="#2E211A", leg="#2B1F18", foot="#2B1F18", muzzle="#4A3A30", nose="#120D0A",
        neck_c="#3E2C22", stripe="#C9A66B", face_c="#8C7358"),
    "gray_wolf": dict(
        length=1.3, width=0.34, depth=0.42, rump_depth=0.38, belly=0.48,
        leg_w=0.10, leg_bend=9, leg_swing=24, foot_len=0.12,
        hump=0.0, neck=(0.28, 22, 0.24), head=(0.40, 0.22, 0.24, 0.42), head_drop=10,
        ear=(0.12, 0.06, 0.12), ear_y=0.09, tail=(0.50, 0.14),
        body="#8E8E8A", top="#5E5E5C", belly_c="#CFC9BC", leg="#A39E92", foot="#3A3835", muzzle="#B5AFA2", nose="#141210",
        neck_c="#A39E92"),
    "canada_lynx": dict(
        length=0.88, width=0.30, depth=0.32, rump_depth=0.36, belly=0.30,
        leg_w=0.11, leg_bend=12, leg_swing=22, foot_len=0.14,
        hump=0.0, neck=(0.10, 12, 0.24), head=(0.24, 0.30, 0.26, 0.82), head_drop=4,
        ear=(0.11, 0.07, 0.10), ear_y=0.11, tail=(0.10, 0.10),
        body="#B3A58A", top="#9C8E74", belly_c="#E2D9C4", leg="#B3A58A", foot="#8F836B", muzzle="#E2D9C4", nose="#2A1F1A",
        neck_c="#D8CFB8", tuft="#1E1816", tail_tip="#1E1816", ruff="#D8CFB8"),
    "bighorn_sheep": dict(
        length=1.45, width=0.50, depth=0.54, rump_depth=0.50, belly=0.50,
        leg_w=0.13, leg_bend=3, leg_swing=19, foot_len=0.10,
        hump=0.0, neck=(0.26, 28, 0.34), head=(0.34, 0.20, 0.24, 0.55), head_drop=8,
        ear=(0.09, 0.04, 0.06), ear_y=0.12, tail=(0.06, 0.08),
        body="#8A6A48", top="#7A5C3C", belly_c="#C9B592", leg="#6E5236", foot="#2A2018", muzzle="#D8C8A8", nose="#1E1612",
        neck_c="#8A6A48", rump="#EDE2CC", rump_box=(0.24, 0.52, 0.30),
        antlers="bighorn"),
}


def antlers(b, kind, frame, p):
    """Horns and antlers, built in the head frame (x forward, z up). They are drawn
    oversize (HORN_SCALE) because thin tines vanish at 64 px."""
    k = HORN_SCALE.get(kind, 1.0)

    def fp(x, y, z):
        return frame.p(x * k, y * k, z * k)

    def tube(pts, ra, rb, c, t=None):
        b.tube(pts, ra * k, rb * k, c, t)

    def tbox(a, bb, sa, sb, c):
        b.tbox(a, bb, (sa[0] * k, sa[1] * k), (sb[0] * k, sb[1] * k), c)

    if kind == "elk":
        # Bull: a main beam sweeping back and up from each side, with tines forward.
        tone, tip = "#D8C8A0", "#EFE3C0"
        for side in (-1, 1):
            beam = [fp(-0.02, side * 0.07, 0.12), fp(-0.10, side * 0.14, 0.30),
                    fp(-0.30, side * 0.20, 0.50), fp(-0.55, side * 0.22, 0.66),
                    fp(-0.78, side * 0.20, 0.72)]
            tube(beam, 0.035, 0.018, tone)
            for t, (fx, fz) in zip((1, 2, 3), ((0.14, 0.20), (0.16, 0.22), (0.12, 0.20))):
                s = beam[t]
                tube([s, (s[0] + fx, s[1] + side * 0.02, s[2] + fz)], 0.022, 0.008, tip)
    elif kind == "caribou":
        # Broad palmate antlers: a beam with a flattened brow shovel and back points.
        tone, tip = "#C8B896", "#E2D5B4"
        for side in (-1, 1):
            beam = [fp(-0.03, side * 0.07, 0.12), fp(-0.08, side * 0.12, 0.30),
                    fp(-0.22, side * 0.16, 0.52), fp(-0.44, side * 0.17, 0.62)]
            tube(beam, 0.03, 0.016, tone)
            brow = fp(0.12, side * 0.10, 0.32)
            tbox(beam[1], brow, (0.03, 0.05), (0.03, 0.17), tip)
            for k, (fx, fz) in enumerate(((-0.10, 0.22), (-0.04, 0.24))):
                s = beam[2 + k]
                tube([s, (s[0] + fx, s[1], s[2] + fz)], 0.02, 0.008, tip)
    elif kind == "pronghorn":
        # Short black horns with a forward prong and a hooked tip.
        tone = "#1E1612"
        for side in (-1, 1):
            beam = [fp(0.0, side * 0.055, 0.10), fp(-0.02, side * 0.06, 0.22),
                    fp(-0.07, side * 0.055, 0.30)]
            tube(beam, 0.022, 0.012, tone)
            tube([beam[1], fp(0.05, side * 0.06, 0.27)], 0.016, 0.008, tone)
    elif kind == "bighorn":
        # A ram's curl: a heavy horn sweeping back, down and round past the cheek.
        tone, tip = "#B9A57A", "#D8C79C"
        for side in (-1, 1):
            curl = [fp(0.00, side * 0.09, 0.10), fp(-0.10, side * 0.15, 0.20),
                    fp(-0.22, side * 0.18, 0.18), fp(-0.28, side * 0.20, 0.04),
                    fp(-0.20, side * 0.21, -0.06), fp(-0.08, side * 0.20, -0.04)]
            tube(curl, 0.065, 0.02, tone)
            tube(curl[-2:], 0.022, 0.012, tip)


def build(spec_name, pose):
    """The posed animal as a Builder. `pose` has mode 'idle' or 'walk' and phase in 0..1."""
    p = SPECIES[spec_name]
    b = Builder()
    mode, phase = pose["mode"], pose["phase"]
    tau = math.tau * phase
    walking = mode == "walk"
    L, W = p["length"], p["width"] * WIDTH_BOOST
    belly = p["belly"]
    depth = p["depth"]
    x_rump, x_chest = -L / 2, L / 2
    z0 = belly  # underside of the body
    z_top_chest = z0 + depth
    z_top_rump = z0 + p["rump_depth"] * (1.0 if spec_name != "canada_lynx" else 1.0)

    # Gait: lateral-sequence walk (hind left, fore left, hind right, fore right).
    offsets = {"bl": 0.0, "fl": 0.25, "br": 0.5, "fr": 0.75}
    swing_a = p["leg_swing"]
    hip_x = {"f": x_chest - 0.14 * L, "b": x_rump + 0.14 * L}
    leg_len = belly + 0.06
    upper = leg_len * 0.52
    lower = leg_len - upper
    foot_points = []
    for key, off in offsets.items():
        fx = hip_x["f"] if key[0] == "f" else hip_x["b"]
        side = 1 if key[1] == "l" else -1
        hip = (fx, side * (W / 2 - p["leg_w"] / 2 - 0.01), z0 + depth * 0.25)
        if walking:
            ph = tau + math.tau * off
            swing = swing_a * math.sin(ph)
            lift = max(0.0, math.cos(ph)) * 26.0
        else:
            swing, lift = 0.0, 0.0
        bend = p["leg_bend"] * (1.0 if key[0] == "b" else -0.5)
        knee = swing_point(hip, upper + depth * 0.25, swing + bend)
        ankle = swing_point(knee, lower, swing - bend - lift)
        wv = p["leg_w"]
        b.tbox(hip, knee, (wv * 1.15, wv * 1.25), (wv * 0.85, wv * 0.85), p["leg"])
        sock = p.get("sock") if key[0] == "f" else None
        b.tbox(knee, ankle, (wv * 0.85, wv * 0.85), (wv * 0.7, wv * 0.7), sock or p["leg"])
        # The foot: a wide pad or hoof pointing forward, flat on the ground when standing.
        toe = (ankle[0] + p["foot_len"] * 0.9, ankle[1], ankle[2] - 0.03)
        b.tbox((ankle[0] - 0.02, ankle[1], ankle[2] + 0.02), toe, (wv * 0.8, 0.07), (wv * 0.95, 0.045), p["foot"])
        foot_points.append(Vector(toe))
        foot_points.append(Vector((ankle[0] - 0.02, ankle[1], ankle[2] - 0.01)))

    # Body: rump to chest, with the belly paler.
    body_a = (x_rump, 0, z0 + p["rump_depth"] / 2)
    body_b = (x_chest, 0, z0 + depth / 2)
    b.tbox(body_a, body_b, (W * 0.88, p["rump_depth"]), (W, depth), p["body"], p["top"], p["belly_c"])
    if p["hump"] > 0:
        b.tbox((x_chest - 0.55 * L, 0, z_top_chest - 0.02), (x_chest - 0.12 * L, 0, z_top_chest + p["hump"] * 0.5),
               (W * 0.55, 0.05), (W * 0.62, p["hump"]), p["top"], p["top"])
    if "rump" in p:
        ln, wd, ht = p["rump_box"]
        b.tbox((x_rump - 0.015, 0, z0 + p["rump_depth"] * 0.55), (x_rump + ln, 0, z0 + depth * 0.55),
               (wd * W * 0.9, ht * 0.9), (wd * W * 0.95, ht), p["rump"])
    if "stripe" in p:
        for side in (-1, 1):
            b.tube([(x_chest - 0.12 * L, side * W * 0.51, z0 + depth * 0.7),
                    (0.0, side * W * 0.53, z0 + depth * 0.85),
                    (x_rump + 0.05, side * W * 0.47, z0 + depth * 0.7)], 0.035, 0.035, p["stripe"])

    # Neck and head.
    nlen, nang, nth = p["neck"]
    neck_base = (x_chest - 0.12 * L, 0, z_top_chest - depth * 0.25)
    head_base_pitch = p["head_drop"] + (math.sin(tau) * 3.0 if not walking else math.sin(tau * 2) * 4.0)
    if mode == "idle":
        head_base_pitch += (1.0 - math.cos(tau)) * 6.0  # a slow dip, grazing
    na = math.radians(nang)
    neck_end = (neck_base[0] + nlen * math.cos(na), 0, neck_base[2] + nlen * math.sin(na))
    nw = W * 0.62
    b.tbox(neck_base, neck_end, (nw, nth * 1.1), (nw * 0.72, nth * 0.8), p["neck_c"], p.get("top") if p["neck_c"] == p["body"] else None)
    hlen, hw, hh, snout = p["head"]
    hf = Frame(neck_end, head_base_pitch)
    head_c = p["neck_c"] if spec_name in ("elk",) else p["body"]
    if spec_name in ("mountain_caribou", "wolverine", "bighorn_sheep", "gray_wolf", "canada_lynx"):
        head_c = p.get("face_c", p["body"])
    if spec_name == "mountain_caribou":
        head_c = "#7C6A5A"
    elif spec_name == "grizzly_bear":
        head_c = "#7E5D40"
    # Skull (back) and muzzle (front) as two boxes so the head reads as a head.
    skull_len = hlen * 0.5
    b.tbox(hf.p(-0.04, 0, 0), hf.p(skull_len, 0, 0), (hw, hh), (hw * 0.92, hh * 0.9), head_c)
    b.tbox(hf.p(skull_len - 0.02, 0, -hh * 0.08), hf.p(hlen, 0, -hh * 0.12),
           (hw * 0.82, hh * 0.78), (hw * snout, hh * snout * 0.9), p["muzzle"], None, p["muzzle"])
    b.tbox(hf.p(hlen - 0.01, 0, -hh * 0.12), hf.p(hlen + 0.035, 0, -hh * 0.12),
           (hw * snout * 0.9, hh * snout * 0.8), (hw * snout * 0.8, hh * snout * 0.7), p["nose"])
    if "throat" in p:
        b.tbox(hf.p(0.0, 0, -hh * 0.35), hf.p(skull_len, 0, -hh * 0.42), (hw * 1.05, 0.05), (hw * 0.9, 0.05), p["throat"])
    if "cheek" in p:
        for side in (-1, 1):
            b.tbox(hf.p(0.02, side * hw * 0.5, -hh * 0.05), hf.p(skull_len + 0.05, side * hw * 0.5, -hh * 0.05),
                   (0.03, hh * 0.5), (0.03, hh * 0.4), p["cheek"])
    el, ew, eh = p["ear"]
    for side in (-1, 1):
        ear_a = hf.p(0.0, side * p["ear_y"], hh * 0.45)
        ear_tilt = side * 0.03
        ear_b = hf.p(-0.02, side * (p["ear_y"] + 0.04 + ear_tilt), hh * 0.45 + eh)
        b.tbox(ear_a, ear_b, (ew, ew * 0.6), (ew * 0.6, ew * 0.4), head_c if spec_name != "canada_lynx" else p["body"])
        if "tuft" in p:
            b.tbox(ear_b, hf.p(-0.03, side * (p["ear_y"] + 0.05), hh * 0.45 + eh + 0.07), (ew * 0.6, ew * 0.4),
                   (ew * 0.2, ew * 0.2), p["tuft"])
    if "ruff" in p:
        for side in (-1, 1):
            b.tbox(hf.p(-0.02, side * hw * 0.55, -hh * 0.3), hf.p(0.10, side * hw * 0.8, -hh * 0.55),
                   (0.07, 0.10), (0.05, 0.12), p["ruff"])
    if "antlers" in p:
        antlers(b, p["antlers"], hf, p)

    # Tail.
    tlen, tth = p["tail"]
    sway = math.sin(tau * (2 if walking else 1)) * (6.0 if walking else 3.0)
    tail_a = (x_rump + 0.02, 0, z_top_rump - 0.06)
    if spec_name in ("gray_wolf", "wolverine"):
        droop = 55.0 if spec_name == "gray_wolf" else 30.0
        tail_b = (tail_a[0] - tlen * math.cos(math.radians(droop)), tlen * math.sin(math.radians(sway)),
                  tail_a[2] - tlen * math.sin(math.radians(droop)))
    else:
        tail_b = (tail_a[0] - tlen * 0.9, tlen * math.sin(math.radians(sway)), tail_a[2] - tlen * 0.3)
    tail_c = p["body"] if spec_name != "gray_wolf" else p["top"]
    b.tbox(tail_a, tail_b, (tth, tth), (tth * (1.2 if spec_name in ("gray_wolf", "wolverine") else 0.7), tth * 1.1),
           p.get("tail_tip") and p["body"] or tail_c, None, p["belly_c"] if spec_name in ("gray_wolf",) else None)
    if "tail_tip" in p:
        b.tbox(tail_b, (tail_b[0] - 0.04, tail_b[1], tail_b[2] - 0.01), (tth * 0.8, tth * 0.8), (tth * 0.7, tth * 0.7),
               p["tail_tip"])

    # Stand it on the ground: the lowest foot point sits at z = 0 every frame, which also
    # gives the walk its bob. Centre the body over the origin so rotation spins it in place.
    bmesh.ops.recalc_face_normals(b.bm, faces=b.bm.faces)
    low = min(v.co.z for v in b.bm.verts)
    b.translate((-(x_rump + x_chest) / 2 * 0.9, 0.0, -low))
    return b


# --- scene and render -----------------------------------------------------------

def godot_sun_direction():
    """The sun's travel direction in this camera frame (X right, Y away, Z up)."""
    pitch, yaw = math.radians(GODOT_SUN_PITCH), math.radians(GODOT_SUN_YAW)
    # Godot: rotate (0, 0, -1) by pitch about X, then yaw about Y.
    y1 = math.sin(-pitch) * -1.0 * -1.0 if False else None
    x0, y0, z0 = 0.0, 0.0, -1.0
    y1 = y0 * math.cos(pitch) - z0 * math.sin(pitch)
    z1 = y0 * math.sin(pitch) + z0 * math.cos(pitch)
    x2 = x0 * math.cos(yaw) + z1 * math.sin(yaw)
    z2 = -x0 * math.sin(yaw) + z1 * math.cos(yaw)
    # Godot's camera looks along -Z with +X right; here the camera looks along +Y.
    return Vector((x2, -z2, y1))


def setup_scene():
    scene = bpy.context.scene
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = CELL
    scene.render.resolution_y = CELL
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.filter_size = 0.0
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.look = "None"
    scene.display_settings.display_device = "sRGB"
    try:
        scene.eevee.taa_render_samples = 1
    except AttributeError:
        pass
    world = bpy.data.worlds.new("sprite_world")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (*(srgb_to_linear(c) for c in AMBIENT_COLOUR), 1.0)
    bg.inputs["Strength"].default_value = AMBIENT_STRENGTH
    scene.world = world

    sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
    sun.data.energy = SUN_STRENGTH
    sun.data.color = SUN_COLOUR
    sun.data.angle = math.radians(2)
    d = godot_sun_direction()
    sun.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
    scene.collection.objects.link(sun)

    cam_data = bpy.data.cameras.new("SpriteCam")
    cam_data.type = "ORTHO"
    cam = bpy.data.objects.new("SpriteCam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam

    mat = bpy.data.materials.new("species")
    mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = nodes["Principled BSDF"]
    attr = nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "Color"
    links.new(attr.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    for name in ("Specular IOR Level", "Specular"):
        if name in bsdf.inputs:
            bsdf.inputs[name].default_value = 0.0
    obj = bpy.data.objects.new("animal", bpy.data.meshes.new("empty"))
    obj.data.materials.append(mat)
    scene.collection.objects.link(obj)
    return scene, cam, obj, mat


def fit_camera(cam, extent):
    """Place the ortho camera (looking along +Y, tilted down by ELEVATION_DEG) so the
    model's largest silhouette over every pose and direction fits a cell. `extent` is
    (half width, lowest screen-up, highest screen-up). Returns (metres across the cell,
    anchor): anchor is how far the model's origin sits above the cell's bottom edge, as
    a fraction of the cell."""
    e = math.radians(ELEVATION_DEG)
    half, low, high = extent
    usable = (CELL - 2 * FIT_MARGIN_PX) / CELL
    scale = max(2 * half, high - low) / usable
    mid = (low + high) / 2
    cam.data.ortho_scale = scale
    dist = 30.0
    forward = Vector((0, math.cos(e), -math.sin(e)))
    up = Vector((0, math.sin(e), math.cos(e)))
    cam.location = up * mid - forward * dist
    cam.rotation_euler = forward.to_track_quat("-Z", "Y").to_euler()
    return scale, 0.5 - mid / scale


def render_frame(scene, path):
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    img = bpy.data.images.load(path)
    img.colorspace_settings.name = "Non-Color"
    w, h = img.size
    px = np.empty(w * h * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    bpy.data.images.remove(img)
    return px.reshape(h, w, 4)[::-1]  # top row first


def pixelate(frame):
    """Hard alpha, flat straight colour, and a 1 px dark outline on the silhouette."""
    solid = frame[..., 3] > 0.5
    out = np.zeros_like(frame)
    # Un-premultiply is not needed: Blender writes straight alpha, and edges are hard.
    out[solid, :3] = frame[solid, :3]
    out[solid, 3] = 1.0
    pad = np.pad(solid, 1)
    near = pad[:-2, 1:-1] | pad[2:, 1:-1] | pad[1:-1, :-2] | pad[1:-1, 2:]
    edge = near & ~solid
    out[edge, :3] = OUTLINE
    out[edge, 3] = 1.0
    return out


def write_png(path, rgba_top_first):
    h, w = rgba_top_first.shape[:2]
    img = bpy.data.images.new("out_" + os.path.basename(path), w, h, alpha=True)
    img.colorspace_settings.name = "Non-Color"
    img.alpha_mode = "STRAIGHT"
    img.pixels.foreach_set(np.ascontiguousarray(rgba_top_first[::-1]).ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    bpy.data.images.remove(img)


def species_extent():
    """Half width and screen-up range of the largest silhouette of each species, over
    every pose and all eight directions."""
    e = math.radians(ELEVATION_DEG)
    out = {}
    for name in SPECIES_ORDER:
        half, low, high = 0.0, 1e9, -1e9
        poses = [dict(mode="idle", phase=k / IDLE_FRAMES) for k in range(IDLE_FRAMES)]
        poses += [dict(mode="walk", phase=k / WALK_FRAMES) for k in range(WALK_FRAMES)]
        for pose in poses:
            b = build(name, pose)
            for v in b.bm.verts:
                for row in range(DIRECTIONS):
                    a = math.radians(45.0 * row)
                    x = v.co.x * math.cos(a) - v.co.y * math.sin(a)
                    y = v.co.x * math.sin(a) + v.co.y * math.cos(a)
                    up = v.co.z * math.cos(e) + y * math.sin(e)
                    half, low, high = max(half, abs(x)), min(low, up), max(high, up)
            b.bm.free()
        out[name] = (half, low, high)
    return out


def render_species(name, scene, cam, obj, out_dir, extent, tmp):
    scale, anchor = fit_camera(cam, extent[name])
    sheets = {}
    for mode, count in (("idle", IDLE_FRAMES), ("walk", WALK_FRAMES)):
        sheet = np.zeros((DIRECTIONS * CELL, count * CELL, 4), dtype=np.float32)
        for k in range(count):
            for row in range(DIRECTIONS):
                b = build(name, dict(mode=mode, phase=k / count))
                b.rotate_z(math.radians(45.0 * row))
                old = obj.data
                obj.data = b.to_mesh(name)
                obj.data.materials.append(old.materials[0] if old.materials else None)
                b.bm.free()
                bpy.data.meshes.remove(old)
                frame = pixelate(render_frame(scene, os.path.join(tmp, "f.png")))
                sheet[row * CELL:(row + 1) * CELL, k * CELL:(k + 1) * CELL] = frame
        write_png(os.path.join(out_dir, "%s_%s.png" % (name, mode)), sheet)
        sheets[mode] = sheet
    return dict(world_width=round(scale, 4), anchor=round(anchor, 4)), sheets


def contact_sheet(all_sheets, path):
    """Every species, the walk's second frame in all eight directions, at 2x."""
    zoom = 2
    rows = []
    for name in SPECIES_ORDER:
        sheet = all_sheets[name]["walk"]
        cells = [sheet[row * CELL:(row + 1) * CELL, 1 * CELL:2 * CELL] for row in range(DIRECTIONS)]
        rows.append(np.concatenate(cells, axis=1))
    img = np.concatenate(rows, axis=0)
    bg = np.empty_like(img)
    bg[...] = (0.953, 0.918, 0.847, 1.0)
    alpha = img[..., 3:4]
    comp = img * alpha + bg * (1 - alpha)
    comp[..., 3] = 1.0
    comp = np.repeat(np.repeat(comp, zoom, axis=0), zoom, axis=1)
    write_png(path, comp)


def lineup(path):
    """The eight species at rest in one scene, saved as the Blender source file."""
    scene = bpy.context.scene
    for obj in list(bpy.data.objects):
        if obj.name not in ("Sun", "SpriteCam"):
            bpy.data.objects.remove(obj, do_unlink=True)
    mat = bpy.data.materials.get("species")
    for i, name in enumerate(SPECIES_ORDER):
        b = build(name, dict(mode="idle", phase=0.0))
        b.translate((i * 2.6 - 2.6 * 3.5, 0.0, 0.0))
        mesh = b.to_mesh(name)
        mesh.materials.append(mat)
        b.bm.free()
        obj = bpy.data.objects.new(name, mesh)
        scene.collection.objects.link(obj)
    bpy.ops.wm.save_as_mainfile(filepath=path)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out_dir, only, blend, contact = None, [], None, None
    i = 0
    while i < len(argv):
        if argv[i] == "--out":
            out_dir = argv[i + 1]
        elif argv[i] == "--only":
            only.append(argv[i + 1])
        elif argv[i] == "--blend":
            blend = argv[i + 1]
        elif argv[i] == "--contact":
            contact = argv[i + 1]
        i += 2
    out_dir = out_dir or os.environ.get("WC_OUT_DIR")
    os.makedirs(out_dir, exist_ok=True)
    scene, cam, obj, _ = setup_scene()
    extent = species_extent()
    meta_path = os.path.join(out_dir, "species_sprites.json")
    meta = json.load(open(meta_path)) if only and os.path.exists(meta_path) else {}
    tmp = os.path.join(os.environ.get("TMPDIR", "/tmp"), "wc_species")
    os.makedirs(tmp, exist_ok=True)
    all_sheets = {}
    species_meta = meta.get("species", {})
    for name in (only or SPECIES_ORDER):
        info, sheets = render_species(name, scene, cam, obj, out_dir, extent, tmp)
        species_meta[name] = info
        all_sheets[name] = sheets
        print("rendered", name, info)
    data = dict(cell=CELL, directions=DIRECTIONS, idle_frames=IDLE_FRAMES, walk_frames=WALK_FRAMES,
                idle_fps=IDLE_FPS, walk_fps=WALK_FPS, elevation_deg=ELEVATION_DEG,
                species={k: species_meta[k] for k in SPECIES_ORDER if k in species_meta})
    with open(meta_path, "w") as fh:
        json.dump(data, fh, indent=2)
        fh.write("\n")
    if contact and len(all_sheets) == len(SPECIES_ORDER):
        contact_sheet(all_sheets, contact)
    if blend:
        lineup(blend)


main()
