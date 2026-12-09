#!/usr/bin/env python3
"""Derive every sub-area's hex map and elevation from the real data (ADR 0025, C49).

Reads the cache that tools/geo_fetch.py filled (elevation, land cover, rivers,
roads), lays a pointy-top axial hex grid over a window of each sub-area, and
writes game/data/world/sub_area_<n>.json plus a preview PNG per sub-area.

Run with the geo venv:
    ~/wildlife-sprint/venv/bin/python tools/geo_build.py [--only 7] [--preview-dir DIR] [--stats]

Deterministic: the same cache gives the same output. No network. Place names in
the source attributes are never read or written (cultural-advisor gate).
"""
import argparse
import json
import math
import struct
import sys
import tempfile
import warnings
import zipfile
from pathlib import Path

try:
    import numpy as np
    import rasterio
    from pyproj import CRS, Transformer
    from rasterio.merge import merge
    from rasterio.windows import from_bounds
except ImportError:  # pragma: no cover - the geo venv has these; the pure helpers
    np = rasterio = None   # (reference checks, segment derivation) still import for tests

REPO = Path(__file__).resolve().parent.parent
WORLD_DIR = REPO / "game" / "data" / "world"
MANIFEST = REPO / "tools" / "geo_sources.json"
# Per-sub-area overrides (window, towns, reference points, crossing sites): C51.
OVERRIDES_DIR = REPO / "tools" / "geo_overrides"
CACHE = Path.home() / "wildlife-sprint" / "cache" / "geo"

# --- Hex geometry (ADR 0023): pointy-top, 1 km flat-to-flat -------------------
HEX_KM = 1.0                      # flat-to-flat, metres below
HEX_M = HEX_KM * 1000.0
ROW_STEP = math.sqrt(3) / 2       # row spacing as a fraction of HEX_M
GRID_COLS = 80                    # 80 x 50 = 4000 = playable_tile_count
GRID_ROWS = 50
ELEVATION_STEP_M = 125            # one `elevation` unit; ADR 0023: 0.25 world
                                  # units, 2.0 units per km, so true vertical scale
DATA_VERSION = 2                  # world files: v2 adds elevation

# --- Where each window sits ----------------------------------------------------
# One 80 x 50 hex window (about 80 x 43 km at 1 km per hex) centred on each
# sub-area's anchor geography from sub_areas.json. A whole sub-area is hundreds
# of km across; 4000 hexes at 1 km shows a recognisable slice of it, not all of it.
# (lat, lon, what the window is centred on)
WINDOWS = {
    1: (44.05, -110.55, "Yellowstone Lake and the Teton edge"),
    2: (44.70, -112.35, "Centennial Mountains and the Interstate 15 pass"),
    3: (45.90, -114.35, "Bitterroot Range crest and the Bitterroot valley"),
    4: (48.45, -116.00, "Cabinet Mountains and the Purcell Trench"),
    5: (49.70, -117.05, "Kootenay Lake and the Selkirks"),
    6: (48.60, -113.90, "Glacier country and the Flathead valley"),
    7: (51.25, -115.95, "Bow Valley, Banff to Lake Louise"),
    8: (55.60, -122.20, "Hart Ranges and the Peace River break"),
    9: (58.70, -125.70, "Muskwa Ranges and the northern Rockies trench"),
    10: (60.00, -129.00, "Liard Plateau and the Cassiar edge"),
    11: (57.50, -129.70, "Spatsizi Plateau and the Stikine headwaters"),
    12: (62.05, -132.20, "Selwyn Mountains east of the Robert Campbell Highway"),
}

# --- The class rules, in one table --------------------------------------------
# Land-cover class codes (Copernicus CGLS-LC100 discrete map).
LC_SHRUB, LC_HERB, LC_CROP, LC_BUILT, LC_BARE, LC_SNOW, LC_WATER, LC_WET, LC_MOSS = (
    20, 30, 40, 50, 60, 70, 80, 90, 100)
LC_TREES = tuple(range(111, 117)) + tuple(range(121, 127))
LC_CLOSED_TREES = tuple(range(111, 117))

RULES = {
    "lake_water_share": 0.50,        # share of water pixels that makes a hex a lake
    "urban_built_share": 0.20,       # built-up share that makes a hex a town
    "wetland_share": 0.25,           # wetland share
    "cliff_p90_slope_deg": 38.0,     # steep 90 m cell slope (90th percentile in the hex)
    "cliff_relief_m": 650.0,         # and at least this much relief inside the hex
    "forest_share": 0.65,            # tree share for full forest
    "edge_share": 0.30,              # tree share for forest_edge (partial canopy)
    "old_growth_closed_share": 0.60, # closed canopy share, only where the window allows it
    "old_growth_max_elev_m": 1500.0,
    "boreal_min_lat": 54.5,          # north of this, trees are boreal
    "sagebrush_max_lat": 47.0,       # shrub steppe is sagebrush only south of this
    "alpine_snow_bare_share": 0.35,  # snow + bare share that makes alpine rock
    "subalpine_band_m": 250.0,       # band below treeline
    "treeline_at_43n_m": 3100.0,     # treeline altitude falls with latitude
    "treeline_drop_per_deg_m": 95.0,
    "river_line_sample_m": 250.0,    # densify mapped lines so no hex is skipped
    "town_built_share": 0.05,        # built-up share that grows a listed town (overrides) past its seed hex
}

# Only these Natural Earth road classes count as hazards (major highways).
ROAD_TYPES = {"Major Highway", "Secondary Highway", "Road"}
# Natural Earth railroad classes drawn as the railway tile.
RAIL_CLASSES = {"Railroad"}
# Windows where the rainforest rule (old_growth) applies: the inland temperate rainforest.
OLD_GROWTH_WINDOWS = {5}

# Preview colours only; the game's own colours live in the renderer.
PREVIEW_COLORS = {
    "forest": (45, 97, 52), "forest_edge": (96, 140, 70), "old_growth": (20, 70, 45),
    "grassland": (178, 192, 96), "sagebrush": (160, 160, 120), "alpine": (200, 200, 208),
    "alpine_meadow": (150, 190, 140), "subalpine": (96, 130, 100),
    "alpine_grassland": (175, 195, 120), "boreal": (58, 100, 84), "wetland": (96, 150, 140),
    "cliff": (110, 100, 96), "road": (220, 80, 60), "river": (60, 130, 220),
    "lake": (30, 80, 170), "urban": (230, 190, 70), "railway": (120, 60, 140),
}


def treeline_m(lat):
    return RULES["treeline_at_43n_m"] - RULES["treeline_drop_per_deg_m"] * (lat - 43.0)


# --- Minimal shapefile reader (no geopandas, no pyshp) --------------------------

def read_dbf(path):
    data = path.read_bytes()
    nrec, hlen, rlen = struct.unpack("<IHH", data[4:12])
    fields, off = [], 32
    while data[off] != 0x0D:
        fields.append((data[off:off + 11].split(b"\0")[0].decode(), data[off + 16]))
        off += 32
    rows = []
    for i in range(nrec):
        rec = data[hlen + i * rlen: hlen + (i + 1) * rlen]
        pos, row = 1, {}
        for name, flen in fields:
            row[name] = rec[pos:pos + flen].decode("latin-1").strip()
            pos += flen
        rows.append(row)
    return rows


def read_shp_lines(path, bbox):
    """Yield (record_index, [parts as Nx2 arrays]) for polyline/polygon records
    whose bounding box meets bbox=(west, south, east, north)."""
    data = path.read_bytes()
    off = 100
    idx = 0
    while off < len(data):
        _, clen = struct.unpack(">ii", data[off:off + 8])
        body = data[off + 8: off + 8 + clen * 2]
        off += 8 + clen * 2
        stype = struct.unpack("<i", body[:4])[0]
        if stype in (3, 5, 13, 15, 23, 25):
            xmin, ymin, xmax, ymax = struct.unpack("<4d", body[4:36])
            if not (xmax < bbox[0] or xmin > bbox[2] or ymax < bbox[1] or ymin > bbox[3]):
                nparts, npts = struct.unpack("<ii", body[36:44])
                parts = list(struct.unpack(f"<{nparts}i", body[44:44 + 4 * nparts]))
                p0 = 44 + 4 * nparts
                pts = np.frombuffer(body, dtype="<f8", count=2 * npts, offset=p0).reshape(-1, 2)
                parts.append(npts)
                yield idx, [pts[parts[i]:parts[i + 1]] for i in range(nparts)]
        idx += 1


def unzip_shp(zip_path, tmp, stem=None):
    with zipfile.ZipFile(zip_path) as z:
        z.extractall(tmp)
    return next(Path(tmp).glob("*.shp")) if stem is None else Path(tmp) / f"{stem}.shp"


# --- Geometry -----------------------------------------------------------------

class Window:
    """A hex window and the projection tying lon/lat to its hexes."""

    def __init__(self, lat, lon, cols=GRID_COLS, rows=GRID_ROWS):
        self.lat, self.lon = lat, lon
        self.cols, self.rows = cols, rows
        self.crs = CRS.from_proj4(f"+proj=laea +lat_0={lat} +lon_0={lon} +datum=WGS84 +units=m")
        self.fwd = Transformer.from_crs("EPSG:4326", self.crs, always_xy=True)
        self.inv = Transformer.from_crs(self.crs, "EPSG:4326", always_xy=True)
        self.size = HEX_M / math.sqrt(3)       # centre to corner
        self.half_w = cols * HEX_M / 2
        self.half_h = rows * HEX_M * ROW_STEP / 2
        self.q_shift = (rows - 1) // 2
        self.n = cols * rows

    def centers_xy(self):
        """(cols, rows) arrays and the x, y (metres, y up) of every hex centre."""
        rows, cols = np.mgrid[0:self.rows, 0:self.cols]
        x = HEX_M * (cols + 0.5 * (rows & 1)) - self.half_w + HEX_M / 4
        y = self.half_h - HEX_M * ROW_STEP * rows - HEX_M * ROW_STEP / 2
        return rows, cols, x, y

    def hex_of_xy(self, x, y):
        """Flat index (row * cols + col) of the hex under each point, or -1."""
        xr = x + self.half_w - HEX_M / 4
        yd = self.half_h - y - HEX_M * ROW_STEP / 2   # y down, relative to row 0 centre
        qf = (math.sqrt(3) / 3 * xr - yd / 3) / self.size
        rf = (2.0 / 3 * yd) / self.size
        # cube rounding
        sf = -qf - rf
        q, r, s = np.round(qf), np.round(rf), np.round(sf)
        dq, dr, ds = abs(q - qf), abs(r - rf), abs(s - sf)
        fix_q = (dq > dr) & (dq > ds)
        fix_r = ~fix_q & (dr > ds)
        q = np.where(fix_q, -r - s, q)
        r = np.where(fix_r, -q - s, r)
        r = r.astype(int)
        col = q.astype(int) + (r - (r & 1)) // 2
        ok = (r >= 0) & (r < self.rows) & (col >= 0) & (col < self.cols)
        return np.where(ok, r * self.cols + col, -1)

    def lonlat_bounds(self, margin_m=3000):
        xs = np.linspace(-self.half_w - margin_m, self.half_w + margin_m, 60)
        ys = np.linspace(-self.half_h - margin_m, self.half_h + margin_m, 40)
        gx, gy = np.meshgrid(xs, ys)
        lon, lat = self.inv.transform(gx.ravel(), gy.ravel())
        return (float(np.min(lon)), float(np.min(lat)), float(np.max(lon)), float(np.max(lat)))

    def axial(self, row, col):
        return col - (row - (row & 1)) // 2 + self.q_shift, row


def pixel_lonlat(transform, shape):
    rows, cols = np.mgrid[0:shape[0], 0:shape[1]]
    xs, ys = rasterio.transform.xy(transform, rows.ravel(), cols.ravel(), offset="center")
    return np.array(xs), np.array(ys)


def read_landcover(bounds):
    path = next((CACHE / "landcover").glob("*.tif"))
    with rasterio.open(path) as src:
        win = from_bounds(*bounds, transform=src.transform).round_offsets().round_lengths()
        arr = src.read(1, window=win)
        return arr, src.window_transform(win)


def read_dem(bounds):
    west, south, east, north = bounds
    files = []
    for lat in range(math.floor(south), math.floor(north) + 1):
        for lon in range(math.floor(west), math.floor(east) + 1):
            ns, ew = f"N{lat:02d}_00", f"W{-lon:03d}_00"
            f = CACHE / "elevation" / f"Copernicus_DSM_COG_30_{ns}_{ew}_DEM.tif"
            if f.exists():
                files.append(f)
    srcs = [rasterio.open(f) for f in files]
    try:
        arr, transform = merge(srcs, bounds=bounds, nodata=-9999)
    finally:
        for s in srcs:
            s.close()
    return arr[0].astype(np.float32), transform


def slopes_deg(dem, transform, lat):
    dy_m = abs(transform.e) * 111320.0
    dx_m = abs(transform.a) * 111320.0 * math.cos(math.radians(lat))
    gy, gx = np.gradient(dem, dy_m, dx_m)
    return np.degrees(np.arctan(np.hypot(gx, gy)))


def rasterize_lines(win, parts_lonlat, hex_hits):
    """Mark hexes crossed by lines (lists of Nx2 lon/lat arrays), densified."""
    step = RULES["river_line_sample_m"]
    for pts in parts_lonlat:
        x, y = win.fwd.transform(pts[:, 0], pts[:, 1])
        x, y = np.asarray(x), np.asarray(y)
        for i in range(len(x) - 1):
            dist = math.hypot(x[i + 1] - x[i], y[i + 1] - y[i])
            n = max(2, int(dist / step) + 1)
            t = np.linspace(0, 1, n)
            idx = win.hex_of_xy(x[i] + (x[i + 1] - x[i]) * t, y[i] + (y[i + 1] - y[i]) * t)
            hex_hits[idx[idx >= 0]] = True


# --- Per-window build ----------------------------------------------------------

def hex_stats(win, bounds):
    n = win.n
    # Land cover shares.
    lc, lc_tf = read_landcover(bounds)
    lon, lat = pixel_lonlat(lc_tf, lc.shape)
    x, y = win.fwd.transform(lon, lat)
    h = win.hex_of_xy(np.asarray(x), np.asarray(y))
    ok = h >= 0
    codes = lc.ravel()[ok]
    hh = h[ok]
    total = np.bincount(hh, minlength=n).astype(float)
    total[total == 0] = 1

    def share(classes):
        sel = np.isin(codes, classes)
        return np.bincount(hh[sel], minlength=n) / total

    shares = {
        "water": share([LC_WATER]), "built": share([LC_BUILT]), "wet": share([LC_WET]),
        "shrub": share([LC_SHRUB]), "herb": share([LC_HERB]), "crop": share([LC_CROP]),
        "bare": share([LC_BARE]), "snow": share([LC_SNOW]), "moss": share([LC_MOSS]),
        "trees": share(LC_TREES), "closed": share(LC_CLOSED_TREES),
    }
    # Elevation and slope.
    dem, dem_tf = read_dem(bounds)
    dlon, dlat = pixel_lonlat(dem_tf, dem.shape)
    dx, dy = win.fwd.transform(dlon, dlat)
    dh = win.hex_of_xy(np.asarray(dx), np.asarray(dy))
    slope = slopes_deg(np.where(dem < -1000, np.nan, dem), dem_tf, win.lat)
    dok = (dh >= 0) & (dem.ravel() > -1000)
    dv, dhh, sv = dem.ravel()[dok], dh[dok], slope.ravel()[dok]
    cnt = np.bincount(dhh, minlength=n).astype(float)
    cnt[cnt == 0] = 1
    mean_elev = np.bincount(dhh, weights=dv, minlength=n) / cnt
    p90 = np.zeros(n)
    relief = np.zeros(n)
    order = np.argsort(dhh, kind="stable")
    dhh_s, dv_s, sv_s = dhh[order], dv[order], sv[order]
    starts = np.searchsorted(dhh_s, np.arange(n))
    ends = np.searchsorted(dhh_s, np.arange(n), side="right")
    for i in range(n):
        if ends[i] > starts[i]:
            p90[i] = np.nanpercentile(sv_s[starts[i]:ends[i]], 90)
            seg = dv_s[starts[i]:ends[i]]
            relief[i] = seg.max() - seg.min()
    return shares, mean_elev, p90, relief


def line_layers(win, bounds):
    """Hexes crossed by mapped rivers, major roads and railways (Natural Earth)."""
    n = win.n
    river = np.zeros(n, dtype=bool)
    road = np.zeros(n, dtype=bool)
    rail = np.zeros(n, dtype=bool)
    with tempfile.TemporaryDirectory() as tmp:
        for zname, kinds in (("hydrography/ne_10m_rivers_north_america.zip", "river"),
                             ("hydrography/ne_10m_rivers_lake_centerlines.zip", "river"),
                             ("roads/ne_10m_roads.zip", "road"),
                             ("roads/ne_10m_railroads.zip", "rail")):
            shp = unzip_shp(CACHE / zname, Path(tmp) / Path(zname).stem)
            attrs = read_dbf(shp.with_suffix(".dbf"))
            for idx, parts in read_shp_lines(shp, bounds):
                row = attrs[idx]
                if kinds == "road":
                    if row.get("type") not in ROAD_TYPES:
                        continue
                    rasterize_lines(win, parts, road)
                elif kinds == "rail":
                    if row.get("featurecla") not in RAIL_CLASSES:
                        continue
                    rasterize_lines(win, parts, rail)
                else:
                    if "Centerline" in row.get("featurecla", "") and "Lake" in row.get("featurecla", ""):
                        continue   # a path drawn through a lake, not a river
                    rasterize_lines(win, parts, river)
    return river, road, rail


def town_mask(win, shares, towns, blocked=None):
    """Hexes of each listed town: the hex under the town's point, grown through
    neighbours whose built-up share reaches RULES["town_built_share"], up to
    the town's radius. Land cover alone misses small towns at 100 m (C51)."""
    n = win.n
    mask = np.zeros(n, dtype=bool)
    if not towns:
        return mask
    rows, cols, cx, cy = win.centers_xy()
    cx, cy = cx.ravel(), cy.ravel()
    for town in towns:
        x, y = win.fwd.transform(town["lon"], town["lat"])
        seed = int(win.hex_of_xy(np.array([x]), np.array([y]))[0])
        if seed < 0:
            raise SystemExit(f"town {town['name']} lies outside the window")
        if blocked is not None and blocked[seed]:
            # The town's point falls on a road, river or rail hex: seed the
            # nearest free hex instead, so the line stays unbroken.
            free = np.flatnonzero(~blocked)
            seed = int(free[np.argmin(np.hypot(cx[free] - x, cy[free] - y))])
        mask[seed] = True
        reach = town["radius_km"] * 1000.0
        frontier = [seed]
        while frontier:
            i = frontier.pop()
            for j in neighbours_flat(win, i):
                if mask[j] or shares["built"][j] < RULES["town_built_share"]:
                    continue
                if blocked is not None and blocked[j]:
                    continue
                if math.hypot(cx[j] - x, cy[j] - y) > reach:
                    continue
                mask[j] = True
                frontier.append(j)
    return mask


def neighbours_flat(win, i):
    """Flat indices of the in-window hex neighbours of flat index i (odd-r offset)."""
    r, c = divmod(i, win.cols)
    odd = r & 1
    deltas = ((0, -1), (0, 1), (-1, -1 + odd), (-1, odd), (1, -1 + odd), (1, odd))
    out = []
    for dr, dc in deltas:
        rr, cc = r + dr, c + dc
        if 0 <= rr < win.rows and 0 <= cc < win.cols:
            out.append(rr * win.cols + cc)
    return out


def classify(win, shares, elev, p90, relief, river, road, rail=None, town=None):
    """Apply RULES to every hex; returns tile ids (array of str)."""
    R = RULES
    n = win.n
    tiles = np.empty(n, dtype=object)
    tl = treeline_m(win.lat)
    northern = win.lat >= R["boreal_min_lat"]
    rail = np.zeros(n, dtype=bool) if rail is None else rail
    town = np.zeros(n, dtype=bool) if town is None else town
    for i in range(n):
        s = {k: v[i] for k, v in shares.items()}
        e = elev[i]
        open_cover = {"herb": s["herb"] + s["crop"], "shrub": s["shrub"], "moss": s["moss"]}
        if s["water"] >= R["lake_water_share"]:
            tiles[i] = "lake"
        elif road[i]:
            tiles[i] = "road"
        elif river[i]:
            tiles[i] = "river"
        elif rail[i]:
            tiles[i] = "railway"
        elif town[i] or s["built"] >= R["urban_built_share"]:
            tiles[i] = "urban"
        elif s["wet"] >= R["wetland_share"]:
            tiles[i] = "wetland"
        elif p90[i] >= R["cliff_p90_slope_deg"] and relief[i] >= R["cliff_relief_m"]:
            tiles[i] = "cliff"
        elif e >= tl:                                    # above treeline
            if s["snow"] + s["bare"] >= R["alpine_snow_bare_share"]:
                tiles[i] = "alpine"
            elif open_cover["herb"] >= max(open_cover["shrub"], open_cover["moss"]):
                tiles[i] = "alpine_grassland"
            else:
                tiles[i] = "alpine_meadow"
        elif s["trees"] >= R["forest_share"]:
            if win.lat >= R["boreal_min_lat"]:
                tiles[i] = "boreal"
            elif (win.id in OLD_GROWTH_WINDOWS and s["closed"] >= R["old_growth_closed_share"]
                  and e <= R["old_growth_max_elev_m"]):
                tiles[i] = "old_growth"
            else:
                tiles[i] = "forest"
        elif e >= tl - R["subalpine_band_m"] and (s["trees"] + s["shrub"] + s["moss"]) >= 0.3:
            tiles[i] = "subalpine"
        elif s["trees"] >= R["edge_share"]:
            tiles[i] = "boreal" if northern else "forest_edge"
        elif s["snow"] + s["bare"] >= R["alpine_snow_bare_share"]:
            tiles[i] = "alpine" if e >= tl - R["subalpine_band_m"] else "grassland"
        elif s["shrub"] > s["herb"] + s["crop"]:
            if northern:
                tiles[i] = "boreal"
            elif win.lat < R["sagebrush_max_lat"]:
                tiles[i] = "sagebrush"
            else:
                tiles[i] = "grassland"
        else:
            tiles[i] = "grassland"
    return tiles


def build_window(sub_id, lat, lon, note, override=None):
    override = override or {}
    wo = override.get("window", {})
    lat, lon, note = wo.get("centre_lat", lat), wo.get("centre_lon", lon), wo.get("centred_on", note)
    win = Window(lat, lon, wo.get("cols", GRID_COLS), wo.get("rows", GRID_ROWS))
    win.id = sub_id
    bounds = win.lonlat_bounds()
    shares, elev, p90, relief = hex_stats(win, bounds)
    river, road, rail = line_layers(win, bounds)
    blocked = road | river | rail | (shares["water"] >= RULES["lake_water_share"])
    town = town_mask(win, shares, override.get("towns", []), blocked)
    tiles = classify(win, shares, elev, p90, relief, river, road, rail, town)
    base = int(math.floor(elev.min() / ELEVATION_STEP_M) * ELEVATION_STEP_M)
    steps = np.rint((elev - base) / ELEVATION_STEP_M).astype(int)
    cells = []
    for r in range(win.rows):
        for c in range(win.cols):
            i = r * win.cols + c
            q, rr = win.axial(r, c)
            cells.append({"q": int(q), "r": int(rr), "tile": str(tiles[i]),
                          "elevation": int(steps[i])})
    doc = {
        "data_version": DATA_VERSION,
        "sub_area_id": sub_id,
        "origin": [0, 0],
        "elevation_step_m": ELEVATION_STEP_M,
        "elevation_base_m": base,
        "window": {"centre_lat": lat, "centre_lon": lon, "hex_km": HEX_KM,
                   "cols": win.cols, "rows": win.rows, "centred_on": note},
        "cells": cells,
    }
    return doc, win


# --- Reference checks and segments (C51) -------------------------------------
# These work on axial coordinates and a {(q, r): tile} map, so they are testable
# without the geo cache. `anchor_of` projects a lon/lat to the axial hex under it.

AXIAL_DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1))
SEGMENT_HALF_LENGTH = 4      # hexes of highway or river either side of a site's centre
SITE_SEARCH_RADIUS = 4       # how far (hexes) a site may snap to reach its hazard line
MIN_JOINED_REGION = 40       # each side a span joins must be a habitat region this big
                             # (Bow Valley's floor between Highway 1 and the Bow is 46)


def axial_distance(a, b):
    dq, dr = a[0] - b[0], a[1] - b[1]
    return (abs(dq) + abs(dr) + abs(dq + dr)) // 2


def anchor_of(win, lat, lon):
    """Axial (q, r) of the hex under lon/lat, or None outside the window."""
    x, y = win.fwd.transform(lon, lat)
    i = int(win.hex_of_xy(np.array([x]), np.array([y]))[0])
    if i < 0:
        return None
    r, c = divmod(i, win.cols)
    return win.axial(r, c)


def tile_map(doc):
    return {(c["q"], c["r"]): c["tile"] for c in doc["cells"]}


def check_references(tiles, refs, tolerance_hexes):
    """For each reference point (anchor + expected tile), the hex distance to the
    nearest hex of that tile. A point passes when that distance is within
    tolerance. Returns a list of result dicts in input order."""
    by_tile = {}
    for coord, t in tiles.items():
        by_tile.setdefault(t, []).append(coord)
    out = []
    for ref in refs:
        anchor = ref["anchor"]
        candidates = by_tile.get(ref["tile"], [])
        tol = ref.get("tolerance_hexes", tolerance_hexes)
        dist = None if anchor is None else min(
            (axial_distance(anchor, c) for c in candidates), default=None)
        out.append({"label": ref["label"], "tile": ref["tile"],
                    "anchor": None if anchor is None else list(anchor),
                    "nearest_hexes": dist, "tolerance_hexes": tol,
                    "ok": dist is not None and dist <= tol})
    return out


def _ring_sides(tiles, core, segment, habitat):
    """Connected pieces of the non-segment ring around `core` that hold habitat."""
    ring = set()
    for c in core:
        for dq, dr in AXIAL_DIRS:
            nb = (c[0] + dq, c[1] + dr)
            if nb in tiles and nb not in segment and nb not in core:
                ring.add(nb)
    sides, seen = [], set()
    for start in ring:
        if start in seen:
            continue
        piece, stack = [], [start]
        seen.add(start)
        while stack:
            cur = stack.pop()
            piece.append(cur)
            for dq, dr in AXIAL_DIRS:
                nb = (cur[0] + dq, cur[1] + dr)
                if nb in ring and nb not in seen:
                    seen.add(nb)
                    stack.append(nb)
        if any(tiles[p] in habitat for p in piece):
            sides.append(piece)
    return sides


def habitat_regions(tiles, habitat):
    """Label every habitat hex with its connected habitat region; returns
    ({coord: label}, {label: size}). Hazards and barriers separate regions."""
    label, size = {}, {}
    for start, t in tiles.items():
        if t not in habitat or start in label:
            continue
        n = len(size)
        label[start] = n
        stack, count = [start], 0
        while stack:
            cur = stack.pop()
            count += 1
            for dq, dr in AXIAL_DIRS:
                nb = (cur[0] + dq, cur[1] + dr)
                if nb not in label and tiles.get(nb) in habitat:
                    label[nb] = n
                    stack.append(nb)
        size[n] = count
    return label, size


def _join_score(tiles, core, segment, habitat, label, size):
    """Size of the smaller of the two largest distinct habitat regions that a
    span over `core` would join (0 when it reaches fewer than two)."""
    regions = set()
    for side in _ring_sides(tiles, core, segment, habitat):
        regions.update(label[p] for p in side if p in label)
    sizes = sorted((size[r] for r in regions), reverse=True)
    return sizes[1] if len(sizes) >= 2 else 0


def derive_segments(tiles, sites, habitat, used=None):
    """Cut one segment per site out of the hazard line it names.

    A site gives an `anchor` (axial hex of its real or inferred position) and a
    `hazard_type` (road or river). Candidate centres are that hazard's hexes
    within the site's search radius. A centre qualifies when a span over it,
    alone or together with one adjacent hex of a `span_through` hazard (say the
    river hugging the highway), would join two habitat regions each of at least
    MIN_JOINED_REGION hexes: ADR 0016's two-sided core, with sides worth joining.
    The nearest qualifying centre wins (ties: the larger join). The segment is
    the hazard line within SEGMENT_HALF_LENGTH steps of the centre, plus, when
    the span needs it, the `span_through` hexes along that stretch. Segments
    never share tiles. Returns (segments, problems)."""
    used = set() if used is None else set(used)
    label, size = habitat_regions(tiles, habitat)
    segments, problems = [], []
    for site in sites:
        hz = site["hazard_type"]
        through = set(site.get("span_through", []))
        anchor = site["anchor"]
        if anchor is None:
            problems.append(f"{site['id']}: outside the window")
            continue
        radius = site.get("search_radius", SITE_SEARCH_RADIUS)
        line = [c for c, t in tiles.items() if t == hz and c not in used
                and axial_distance(c, anchor) <= radius]
        best = None
        for centre in line:
            chain = _chain(tiles, centre, hz, used)
            options = [((centre,), chain)]
            if through:
                extra = {(c[0] + dq, c[1] + dr) for c in chain for dq, dr in AXIAL_DIRS
                         if tiles.get((c[0] + dq, c[1] + dr)) in through
                         and (c[0] + dq, c[1] + dr) not in used}
                for dq, dr in AXIAL_DIRS:
                    nb = (centre[0] + dq, centre[1] + dr)
                    if nb in extra:
                        options.append(((centre, nb), chain | extra))
            for core, seg_tiles in options:
                score = _join_score(tiles, core, seg_tiles, habitat, label, size)
                if score < MIN_JOINED_REGION:
                    continue
                key = (axial_distance(centre, anchor), len(core), -score, centre)
                if best is None or key < best[0]:
                    best = (key, centre, core, seg_tiles, score)
        if best is None:
            problems.append(f"{site['id']}: no {hz} hex within {radius} joins two habitat "
                            f"regions of {MIN_JOINED_REGION}+ hexes")
            continue
        _, centre, core, chain, score = best
        used.update(chain)
        surround = sorted({(c[0] + dq, c[1] + dr) for c in chain for dq, dr in AXIAL_DIRS
                           if (c[0] + dq, c[1] + dr) in tiles
                           and (c[0] + dq, c[1] + dr) not in chain
                           and tiles[(c[0] + dq, c[1] + dr)] in habitat})
        seg = {"id": site["id"], "sub_area_id": site["sub_area_id"], "label": site["label"],
               "tiles": [list(c) for c in sorted(chain)],
               "surround_tiles": [list(c) for c in surround],
               "hazard_type": hz, "connectivity_note": site["connectivity_note"],
               "site_basis": site["site_basis"], "site_source": site["site_source"],
               "site_centre": list(centre), "site_span": [list(c) for c in core],
               "site_snap_hexes": axial_distance(centre, anchor),
               "site_joins_hexes": score}
        segments.append(seg)
    return segments, problems


def _chain(tiles, centre, hz, used):
    """Hexes of hazard `hz` connected to `centre` within SEGMENT_HALF_LENGTH steps."""
    depth = {centre: 0}
    queue = [centre]
    while queue:
        cur = queue.pop(0)
        if depth[cur] == SEGMENT_HALF_LENGTH:
            continue
        for dq, dr in AXIAL_DIRS:
            nb = (cur[0] + dq, cur[1] + dr)
            if nb not in depth and nb not in used and tiles.get(nb) == hz:
                depth[nb] = depth[cur] + 1
                queue.append(nb)
    return set(depth)


def habitat_tiles():
    """Tile ids with a biome (habitat), from game/data/tiles.json."""
    reg = json.loads((REPO / "game" / "data" / "tiles.json").read_text())
    return {t["id"] for t in reg["tiles"] if t.get("biome")}


def write_segments(sub_id, segments, path=None):
    """Replace sub-area `sub_id`'s records in segments.json, keeping the others."""
    path = path or (REPO / "game" / "data" / "segments.json")
    doc = json.loads(path.read_text())
    kept = [s for s in doc["segments"] if int(s["sub_area_id"]) != sub_id]
    doc["segments"] = segments + kept
    lines = ["{", f'  "data_version": {doc["data_version"]},', '  "segments": [']
    recs = []
    for s in doc["segments"]:
        body = ",\n".join(f'      "{k}": {json.dumps(v)}' for k, v in s.items())
        recs.append("    {\n" + body + "\n    }")
    lines.append(",\n".join(recs))
    lines += ["  ]", "}"]
    path.write_text("\n".join(lines) + "\n")


def load_override(sub_id):
    path = OVERRIDES_DIR / f"sub_area_{sub_id}.json"
    return json.loads(path.read_text()) if path.exists() else None


def write_json(path, doc):
    # One cell per line keeps diffs readable at 4000 cells.
    head = {k: v for k, v in doc.items() if k != "cells"}
    lines = ["{"]
    for k, v in head.items():
        lines.append(f'  "{k}": {json.dumps(v)},')
    lines.append('  "cells": [')
    cells = [json.dumps(c, separators=(", ", ": ")) for c in doc["cells"]]
    lines.append(",\n".join("    " + c for c in cells))
    lines.append("  ]")
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


def render_preview(doc, path, px_per_km=12, segments=(), marks=()):
    from PIL import Image, ImageDraw
    size = px_per_km / math.sqrt(3)
    cols, rows = doc["window"]["cols"], doc["window"]["rows"]
    shift = (rows - 1) // 2
    width = int(px_per_km * (cols + 1))
    height = int(px_per_km * ROW_STEP * (rows + 1) + px_per_km)
    img = Image.new("RGB", (width, height), (20, 20, 24))
    d = ImageDraw.Draw(img)
    emax = max(c["elevation"] for c in doc["cells"]) or 1
    for c in doc["cells"]:
        q, r = c["q"] - shift, c["r"]
        cx = px_per_km * (q + r / 2.0) + px_per_km
        cy = px_per_km * ROW_STEP * r + px_per_km
        pts = [(cx + size * math.cos(math.radians(60 * k - 30)),
                cy + size * math.sin(math.radians(60 * k - 30))) for k in range(6)]
        base = PREVIEW_COLORS[c["tile"]]
        shade = 0.72 + 0.4 * c["elevation"] / emax          # lighter = higher
        d.polygon(pts, fill=tuple(min(255, int(v * shade)) for v in base))

    def centre(q, r):
        return (px_per_km * (q - shift + r / 2.0) + px_per_km, px_per_km * ROW_STEP * r + px_per_km)

    for seg in segments:                       # segments: white outline, centre dot
        for q, r in seg["tiles"]:
            cx, cy = centre(q, r)
            d.ellipse([cx - size * 0.8, cy - size * 0.8, cx + size * 0.8, cy + size * 0.8],
                      outline=(255, 255, 255), width=2)
        cx, cy = centre(*seg["site_centre"])
        d.ellipse([cx - 3, cy - 3, cx + 3, cy + 3], fill=(255, 255, 255))
    for q, r in marks:                         # reference points: small black cross
        cx, cy = centre(q, r)
        d.line([cx - 4, cy, cx + 4, cy], fill=(0, 0, 0), width=2)
        d.line([cx, cy - 4, cx, cy + 4], fill=(0, 0, 0), width=2)
    img.save(path, optimize=True)


# --- The corridor-scale world map (C50) ----------------------------------------
# One coarse grid over the whole corridor for world select: a heightmap and a land
# cover class per cell, the major rivers and highways as lines, and each sub-area's
# playable window as an outline. Cells are 6 km, so a window is about 13 x 7 of them.
CORRIDOR_PATH = REPO / "game" / "data" / "world_map.json"
CORRIDOR_DATA_VERSION = 1
CORRIDOR_CENTRE = (54.0, -122.0)      # lat, lon of the laea projection's origin
CORRIDOR_CELL_KM = 6.0
CORRIDOR_BUFFER_KM = 200.0            # how far past the sub-area windows' hull the map reaches
CORRIDOR_SAMPLES = 3                  # samples per cell side (3 x 3 = 9 per cell)
CORRIDOR_LINE_TOLERANCE = 0.25        # simplify mapped lines to this many cells
CORRIDOR_OUTLINE_STEPS = 6            # points per window side, so the outline bends with the projection
CORRIDOR_RIVER_MAX_RANK = {"rivers_lake_centerlines": 9, "rivers_north_america": 10}
# Cover classes the map stores (the renderer's palette keys on these).
CV_VOID, CV_SEA, CV_LAKE, CV_SNOW, CV_BARE, CV_FOREST, CV_SCRUB, CV_GRASS, CV_CROP, CV_WET, CV_BUILT = range(11)
CORRIDOR_COVER_NAMES = ["void", "sea", "lake", "snow", "bare", "forest", "scrub", "grass",
                        "crop", "wetland", "built"]
LC_OCEAN = 200
CORRIDOR_FOREST_SHARE = 0.4          # tree share that makes a cell forest whatever else it holds


def encode_u16(values):
    """Little-endian uint16 bytes of `values` as base64 text (clipped to 0..65535)."""
    import base64
    arr = np.clip(np.rint(np.asarray(values, dtype=float)), 0, 65535).astype("<u2")
    return base64.b64encode(arr.tobytes()).decode("ascii")


def encode_u8(values):
    import base64
    return base64.b64encode(np.asarray(values, dtype="u1").tobytes()).decode("ascii")


def cover_class(shares):
    """One of the CV_ classes from the share of land-cover samples in a cell
    (`shares` maps ocean, water, snow, bare, trees, shrub, herb, crop, wet, built)."""
    if shares["ocean"] >= 0.5:
        return CV_SEA
    if shares["water"] >= RULES["lake_water_share"]:
        return CV_LAKE
    if shares["snow"] >= 0.4:
        return CV_SNOW
    if shares["built"] >= 0.3:
        return CV_BUILT
    if shares["trees"] >= CORRIDOR_FOREST_SHARE:
        return CV_FOREST
    groups = {CV_FOREST: shares["trees"], CV_SCRUB: shares["shrub"], CV_GRASS: shares["herb"],
              CV_CROP: shares["crop"], CV_BARE: shares["bare"] + shares["snow"],
              CV_WET: shares["wet"]}
    best = max(groups, key=lambda k: (groups[k], -k))
    return best if groups[best] > 0 else CV_BARE


class Corridor:
    """The corridor grid and the projection tying lon/lat to it. Row 0 is the north edge;
    a cell's coordinates are (column + 0.5, row + 0.5) at its centre."""

    def __init__(self):
        lat, lon = CORRIDOR_CENTRE
        self.crs = CRS.from_proj4(f"+proj=laea +lat_0={lat} +lon_0={lon} +datum=WGS84 +units=m")
        self.fwd = Transformer.from_crs("EPSG:4326", self.crs, always_xy=True)
        self.inv = Transformer.from_crs(self.crs, "EPSG:4326", always_xy=True)
        self.cell = CORRIDOR_CELL_KM * 1000.0
        self.windows = []                      # (sub_id, Window)
        for sub_id, (wlat, wlon, note) in sorted(WINDOWS.items()):
            wo = (load_override(sub_id) or {}).get("window", {})
            w = Window(wo.get("centre_lat", wlat), wo.get("centre_lon", wlon),
                       wo.get("cols", GRID_COLS), wo.get("rows", GRID_ROWS))
            w.id = sub_id
            self.windows.append((sub_id, w))
        from shapely.geometry import MultiPoint
        centres = [self.fwd.transform(w.lon, w.lat) for _, w in self.windows]
        reach = MultiPoint(centres + [p for _, w in self.windows for p in self.window_corners_xy(w)])
        self.band = reach.convex_hull.buffer(CORRIDOR_BUFFER_KM * 1000.0)
        x0, y0, x1, y1 = self.band.bounds
        self.x0 = math.floor(x0 / self.cell) * self.cell
        self.y1 = math.ceil(y1 / self.cell) * self.cell
        self.cols = int(math.ceil((x1 - self.x0) / self.cell))
        self.rows = int(math.ceil((self.y1 - y0) / self.cell))

    def window_corners_xy(self, w):
        out = []
        for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            lo, la = w.inv.transform(sx * w.half_w, sy * w.half_h)
            out.append(self.fwd.transform(lo, la))
        return out

    def to_cell(self, x, y):
        """Metres in the corridor projection to cell coordinates (floats)."""
        return (np.asarray(x) - self.x0) / self.cell, (self.y1 - np.asarray(y)) / self.cell

    def outline(self, w):
        """The window's footprint as a closed ring of cell coordinates."""
        corners = [(-w.half_w, -w.half_h), (w.half_w, -w.half_h), (w.half_w, w.half_h),
                   (-w.half_w, w.half_h)]
        ring = []
        for k in range(4):
            (ax, ay), (bx, by) = corners[k], corners[(k + 1) % 4]
            for s in range(CORRIDOR_OUTLINE_STEPS):
                t = s / CORRIDOR_OUTLINE_STEPS
                lo, la = w.inv.transform(ax + (bx - ax) * t, ay + (by - ay) * t)
                x, y = self.fwd.transform(lo, la)
                cx, cy = self.to_cell(x, y)
                ring.append([round(float(cx), 2), round(float(cy), 2)])
        return ring

    def sample_points(self):
        """Lon/lat of every sample point, shape (rows, cols, S*S) each, and the in-band mask."""
        n = CORRIDOR_SAMPLES
        offs = (np.arange(n) + 0.5) / n
        cc, rr = np.meshgrid(np.arange(self.cols), np.arange(self.rows))
        xs = self.x0 + (cc[..., None, None] + offs[None, None, None, :]) * self.cell
        ys = self.y1 - (rr[..., None, None] + offs[None, None, :, None]) * self.cell
        xs, ys = np.broadcast_arrays(xs, ys)
        lon, lat = self.inv.transform(xs.ravel(), ys.ravel())
        shape = (self.rows, self.cols, n * n)
        import shapely
        inside = shapely.contains_xy(self.band, xs.ravel(), ys.ravel()).reshape(shape)
        return (np.asarray(lon).reshape(shape), np.asarray(lat).reshape(shape),
                xs.reshape(shape), ys.reshape(shape), inside)


def corridor_elevation(lon, lat):
    """Elevation (m) at each lon/lat, NaN where there is no tile (sea or off the data).
    Reads each 1-degree COG tile once, decimated, and indexes it."""
    out = np.full(lon.shape, np.nan, dtype=np.float32)
    tile_lat = np.floor(lat).astype(int)
    tile_lon = np.floor(lon).astype(int)
    for tl, tn in sorted({(a, b) for a, b in zip(tile_lat.ravel(), tile_lon.ravel())}):
        f = CACHE / "elevation" / f"Copernicus_DSM_COG_30_N{tl:02d}_00_W{-tn:03d}_00_DEM.tif"
        if not f.exists():
            continue
        with rasterio.open(f) as src:
            step = 8
            data = src.read(1, out_shape=(src.height // step, src.width // step),
                            resampling=rasterio.enums.Resampling.average).astype(np.float32)
            tf = src.transform * src.transform.scale(src.width / data.shape[1],
                                                      src.height / data.shape[0])
        sel = (tile_lat == tl) & (tile_lon == tn)
        col = np.clip(((lon[sel] - tf.c) / tf.a).astype(int), 0, data.shape[1] - 1)
        row = np.clip(((lat[sel] - tf.f) / tf.e).astype(int), 0, data.shape[0] - 1)
        v = data[row, col]
        v[v < -1000] = np.nan
        out[sel] = v
    return out


def corridor_landcover(lon, lat):
    """CGLS-LC100 code at each lon/lat (0 where outside the raster). Read in strips of
    source rows so the global raster is never held whole."""
    out = np.zeros(lon.shape, dtype=np.uint8)
    path = next((CACHE / "landcover").glob("*.tif"))
    strip = 2048
    with rasterio.open(path) as src:
        tf = src.transform
        row = np.floor((lat - tf.f) / tf.e).astype(int)
        col = np.floor((lon - tf.c) / tf.a).astype(int)
        ok = (row >= 0) & (row < src.height) & (col >= 0) & (col < src.width)
        for r0 in range(int(row[ok].min()) // strip * strip, int(row[ok].max()) + 1, strip):
            sel = ok & (row >= r0) & (row < r0 + strip)
            if not sel.any():
                continue
            c0, c1 = int(col[sel].min()), int(col[sel].max()) + 1
            block = src.read(1, window=rasterio.windows.Window(c0, r0, c1 - c0, strip))
            out[sel] = block[row[sel] - r0, col[sel] - c0]
    return out


def corridor_lakes(xs, ys, inside):
    """Share of each cell's samples that fall inside a Natural Earth lake polygon."""
    import shapely
    hit = np.zeros(xs.shape, dtype=bool)
    with tempfile.TemporaryDirectory() as tmp:
        shp = unzip_shp(CACHE / "hydrography/ne_10m_lakes.zip", Path(tmp) / "lakes")
        attrs = read_dbf(shp.with_suffix(".dbf"))
        bbox = (-141, 41, -106, 66)
        for idx, parts in read_shp_lines(shp, bbox):
            if attrs[idx].get("featurecla") not in ("Lake", "Reservoir"):
                continue
            for pts in parts:
                if len(pts) < 4:
                    continue
                px, py = CORRIDOR_PROJ_FWD(pts[:, 0], pts[:, 1])
                poly = shapely.Polygon(np.column_stack([px, py]))
                if not poly.is_valid:
                    poly = poly.buffer(0)
                x0, y0, x1, y1 = poly.bounds
                sel = (xs >= x0) & (xs <= x1) & (ys >= y0) & (ys <= y1)
                if sel.any():
                    hit[sel] |= shapely.contains_xy(poly, xs[sel], ys[sel])
    return hit


CORRIDOR_PROJ_FWD = None


def corridor_lines(cor):
    """Major rivers and highways as polylines in cell coordinates, simplified."""
    import shapely
    lines = {"rivers": [], "roads": []}
    band_cells = shapely.transform(cor.band, lambda a: np.column_stack(cor.to_cell(a[:, 0], a[:, 1])))
    bbox = (-141.0, 41.0, -106.0, 66.0)
    with tempfile.TemporaryDirectory() as tmp:
        for zname, kind in (("hydrography/ne_10m_rivers_lake_centerlines.zip", "rivers"),
                            ("hydrography/ne_10m_rivers_north_america.zip", "rivers"),
                            ("roads/ne_10m_roads.zip", "roads")):
            shp = unzip_shp(CACHE / zname, Path(tmp) / Path(zname).stem)
            attrs = read_dbf(shp.with_suffix(".dbf"))
            stem = Path(zname).stem.replace("ne_10m_", "")
            for idx, parts in read_shp_lines(shp, bbox):
                row = attrs[idx]
                if kind == "roads":
                    if row.get("type") != "Major Highway":
                        continue
                else:
                    cls = row.get("featurecla", "").strip("\0")
                    if cls != "River":
                        continue
                    if int(row.get("scalerank") or 99) > CORRIDOR_RIVER_MAX_RANK[stem]:
                        continue
                for pts in parts:
                    if len(pts) < 2:
                        continue
                    x, y = cor.fwd.transform(pts[:, 0], pts[:, 1])
                    cx, cy = cor.to_cell(x, y)
                    line = shapely.LineString(np.column_stack([cx, cy]))
                    clipped = line.intersection(band_cells)
                    geoms = getattr(clipped, "geoms", [clipped])
                    for g in geoms:
                        if g.geom_type != "LineString" or g.length < 0.5:
                            continue
                        g = g.simplify(CORRIDOR_LINE_TOLERANCE)
                        lines[kind].append([[round(float(a), 2), round(float(b), 2)]
                                            for a, b in g.coords])
    return lines


def build_corridor():
    global CORRIDOR_PROJ_FWD
    cor = Corridor()
    CORRIDOR_PROJ_FWD = cor.fwd.transform
    print(f"corridor grid {cor.cols} x {cor.rows} cells of {CORRIDOR_CELL_KM:g} km", file=sys.stderr)
    lon, lat, xs, ys, inside = cor.sample_points()
    print("  sampling elevation", file=sys.stderr)
    elev = corridor_elevation(lon, lat)
    print("  sampling land cover", file=sys.stderr)
    lc = corridor_landcover(lon, lat)
    print("  lakes", file=sys.stderr)
    lake = corridor_lakes(xs, ys, inside)
    n = CORRIDOR_SAMPLES ** 2

    def share(mask):
        return mask.sum(axis=2) / n

    sea_sample = (lc == LC_OCEAN) | (np.isnan(elev) & (lc == 0))
    shares = {
        "ocean": share(lc == LC_OCEAN), "water": share((lc == LC_WATER) | lake),
        "snow": share(lc == LC_SNOW), "bare": share(lc == LC_BARE),
        "trees": share(np.isin(lc, LC_TREES)), "shrub": share((lc == LC_SHRUB) | (lc == LC_MOSS)),
        "herb": share(lc == LC_HERB), "crop": share(lc == LC_CROP),
        "wet": share(lc == LC_WET), "built": share(lc == LC_BUILT),
    }
    cover = np.zeros((cor.rows, cor.cols), dtype=np.uint8)
    for r in range(cor.rows):
        for c in range(cor.cols):
            if inside[r, c].sum() < n // 2:
                continue                                     # outside the band: void
            cover[r, c] = cover_class({k: v[r, c] for k, v in shares.items()})
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", RuntimeWarning)    # all-sea cells have no land sample
        mean_elev = np.nanmean(np.where(sea_sample, np.nan, elev), axis=2)
    mean_elev = np.nan_to_num(mean_elev, nan=0.0)
    mean_elev[(cover == CV_SEA) | (cover == CV_VOID)] = 0.0
    lines = corridor_lines(cor)
    doc = {
        "data_version": CORRIDOR_DATA_VERSION,
        "projection": {"kind": "laea", "centre_lat": CORRIDOR_CENTRE[0],
                       "centre_lon": CORRIDOR_CENTRE[1]},
        "cell_km": CORRIDOR_CELL_KM,
        "cols": cor.cols, "rows": cor.rows,
        "cover_classes": CORRIDOR_COVER_NAMES,
        "elevation_m": encode_u16(mean_elev.ravel()),
        "cover": encode_u8(cover.ravel()),
        "sub_areas": [{"id": sid, "outline": cor.outline(w),
                       "centre": [round(float(v), 2) for v in cor.to_cell(*cor.fwd.transform(w.lon, w.lat))]}
                      for sid, w in cor.windows],
        "rivers": lines["rivers"],
        "roads": lines["roads"],
    }
    return doc, mean_elev, cover


def write_corridor(doc, path=CORRIDOR_PATH):
    head = {k: v for k, v in doc.items() if k not in ("sub_areas", "rivers", "roads")}
    lines = ["{"]
    for k, v in head.items():
        lines.append(f'  "{k}": {json.dumps(v)},')
    lines.append('  "sub_areas": [')
    lines.append(",\n".join("    " + json.dumps(s, separators=(", ", ": ")) for s in doc["sub_areas"]))
    lines.append("  ],")
    for key in ("rivers", "roads"):
        lines.append(f'  "{key}": [')
        lines.append(",\n".join("    " + json.dumps(l, separators=(",", ":")) for l in doc[key]))
        lines.append("  ]" + ("," if key == "rivers" else ""))
    lines.append("}")
    path.write_text("\n".join(lines) + "\n")


def render_corridor_preview(doc, elev, cover, path, px=4):
    from PIL import Image, ImageDraw
    colors = {CV_VOID: (243, 234, 216), CV_SEA: (96, 140, 170), CV_LAKE: (60, 110, 190),
              CV_SNOW: (236, 238, 242), CV_BARE: (160, 150, 140), CV_FOREST: (60, 110, 62),
              CV_SCRUB: (150, 160, 100), CV_GRASS: (190, 190, 110), CV_CROP: (210, 200, 130),
              CV_WET: (96, 150, 140), CV_BUILT: (200, 120, 90)}
    rows, cols = cover.shape
    img = Image.new("RGB", (cols * px, rows * px))
    d = ImageDraw.Draw(img)
    emax = float(elev.max()) or 1.0
    for r in range(rows):
        for c in range(cols):
            base = colors[int(cover[r, c])]
            shade = 0.65 + 0.55 * float(elev[r, c]) / emax if cover[r, c] != CV_VOID else 1.0
            d.rectangle([c * px, r * px, (c + 1) * px - 1, (r + 1) * px - 1],
                        fill=tuple(min(255, int(v * shade)) for v in base))
    for line in doc["rivers"]:
        d.line([(x * px, y * px) for x, y in line], fill=(40, 90, 200), width=1)
    for line in doc["roads"]:
        d.line([(x * px, y * px) for x, y in line], fill=(200, 60, 40), width=1)
    for s in doc["sub_areas"]:
        d.polygon([(x * px, y * px) for x, y in s["outline"]], outline=(255, 255, 255))
        d.text((s["centre"][0] * px + 6, s["centre"][1] * px - 4), str(s["id"]), fill=(0, 0, 0))
    img.save(path, optimize=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--only", type=int, help="build one sub-area id")
    ap.add_argument("--preview-dir", type=Path,
                    default=REPO / "docs" / "plan" / "sprint" / "shots" / "C49")
    ap.add_argument("--stats", action="store_true", help="print tile counts per window")
    ap.add_argument("--no-write", action="store_true")
    ap.add_argument("--corridor", action="store_true",
                    help="build only the corridor-scale world map (game/data/world_map.json)")
    ap.add_argument("--report", type=Path,
                    help="write reference-check and segment results as JSON here")
    args = ap.parse_args()
    args.preview_dir.mkdir(parents=True, exist_ok=True)
    if args.corridor:
        doc, elev, cover = build_corridor()
        if not args.no_write:
            write_corridor(doc)
        render_corridor_preview(doc, elev, cover, args.preview_dir / "world_map.png")
        return
    failed = False
    report = {}
    for sub_id, (lat, lon, note) in sorted(WINDOWS.items()):
        if args.only and sub_id != args.only:
            continue
        override = load_override(sub_id)
        doc, win = build_window(sub_id, lat, lon, note, override)
        counts = {}
        for c in doc["cells"]:
            counts[c["tile"]] = counts.get(c["tile"], 0) + 1
        elevs = [c["elevation"] for c in doc["cells"]]
        print(f"sub_area_{sub_id}: {len(doc['cells'])} cells, elevation 0..{max(elevs)} steps "
              f"(base {doc['elevation_base_m']} m)", file=sys.stderr)
        if args.stats:
            print("   ", dict(sorted(counts.items(), key=lambda kv: -kv[1])), file=sys.stderr)
        segments, marks = [], []
        if override:
            tiles = tile_map(doc)
            refs = [dict(r, anchor=anchor_of(win, r["lat"], r["lon"]))
                    for r in override.get("reference_points", [])]
            checks = check_references(tiles, refs, override.get("reference_tolerance_hexes", 2))
            for chk in checks:
                flag = "ok  " if chk["ok"] else "FAIL"
                print(f"    {flag} {chk['tile']:8} {chk['label']}: nearest {chk['nearest_hexes']} hexes",
                      file=sys.stderr)
                failed |= not chk["ok"]
            sites = [dict(st, sub_area_id=sub_id, anchor=anchor_of(win, st["lat"], st["lon"]))
                     for st in override.get("crossing_sites", [])]
            sites = [{k: v for k, v in st.items() if k not in ("lat", "lon")} for st in sites]
            segments, problems = derive_segments(tiles, sites, habitat_tiles())
            for prob in problems:
                print(f"    FAIL segment {prob}", file=sys.stderr)
            failed |= bool(problems)
            for seg in segments:
                print(f"    segment {seg['id']}: {len(seg['tiles'])} tiles, span {seg['site_span']}"
                      f" (snapped {seg['site_snap_hexes']} hexes, joins {seg['site_joins_hexes']}+ hexes,"
                      f" {seg['site_basis']})", file=sys.stderr)
            marks = [tuple(r["anchor"]) for r in refs if r["anchor"] is not None]
            report[sub_id] = {"references": checks, "segments": segments, "problems": problems}
            if not args.no_write and not problems:
                write_segments(sub_id, segments)
        if not args.no_write:
            write_json(WORLD_DIR / f"sub_area_{sub_id}.json", doc)
        render_preview(doc, args.preview_dir / f"sub_area_{sub_id}.png", segments=segments, marks=marks)
    if args.report:
        args.report.write_text(json.dumps(report, indent=2) + "\n")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
