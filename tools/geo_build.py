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
import zipfile
from pathlib import Path

import numpy as np
import rasterio
from pyproj import CRS, Transformer
from rasterio.merge import merge
from rasterio.windows import from_bounds

REPO = Path(__file__).resolve().parent.parent
WORLD_DIR = REPO / "game" / "data" / "world"
MANIFEST = REPO / "tools" / "geo_sources.json"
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
}

# Only these Natural Earth road classes count as hazards (major highways).
ROAD_TYPES = {"Major Highway", "Secondary Highway", "Road"}
# Windows where the rainforest rule (old_growth) applies: the inland temperate rainforest.
OLD_GROWTH_WINDOWS = {5}

# Preview colours only; the game's own colours live in the renderer.
PREVIEW_COLORS = {
    "forest": (45, 97, 52), "forest_edge": (96, 140, 70), "old_growth": (20, 70, 45),
    "grassland": (178, 192, 96), "sagebrush": (160, 160, 120), "alpine": (200, 200, 208),
    "alpine_meadow": (150, 190, 140), "subalpine": (96, 130, 100),
    "alpine_grassland": (175, 195, 120), "boreal": (58, 100, 84), "wetland": (96, 150, 140),
    "cliff": (110, 100, 96), "road": (220, 80, 60), "river": (60, 130, 220),
    "lake": (30, 80, 170), "urban": (230, 190, 70),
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

    def __init__(self, lat, lon):
        self.lat, self.lon = lat, lon
        self.crs = CRS.from_proj4(f"+proj=laea +lat_0={lat} +lon_0={lon} +datum=WGS84 +units=m")
        self.fwd = Transformer.from_crs("EPSG:4326", self.crs, always_xy=True)
        self.inv = Transformer.from_crs(self.crs, "EPSG:4326", always_xy=True)
        self.size = HEX_M / math.sqrt(3)       # centre to corner
        self.half_w = GRID_COLS * HEX_M / 2
        self.half_h = GRID_ROWS * HEX_M * ROW_STEP / 2
        self.q_shift = (GRID_ROWS - 1) // 2

    def centers_xy(self):
        """(cols, rows) arrays and the x, y (metres, y up) of every hex centre."""
        rows, cols = np.mgrid[0:GRID_ROWS, 0:GRID_COLS]
        x = HEX_M * (cols + 0.5 * (rows & 1)) - self.half_w + HEX_M / 4
        y = self.half_h - HEX_M * ROW_STEP * rows - HEX_M * ROW_STEP / 2
        return rows, cols, x, y

    def hex_of_xy(self, x, y):
        """Flat index (row * GRID_COLS + col) of the hex under each point, or -1."""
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
        ok = (r >= 0) & (r < GRID_ROWS) & (col >= 0) & (col < GRID_COLS)
        return np.where(ok, r * GRID_COLS + col, -1)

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
    n = GRID_ROWS * GRID_COLS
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
    n = GRID_ROWS * GRID_COLS
    river = np.zeros(n, dtype=bool)
    road = np.zeros(n, dtype=bool)
    lake_poly = np.zeros(n, dtype=bool)
    with tempfile.TemporaryDirectory() as tmp:
        for zname, kinds in (("hydrography/ne_10m_rivers_north_america.zip", "river"),
                             ("hydrography/ne_10m_rivers_lake_centerlines.zip", "river"),
                             ("roads/ne_10m_roads.zip", "road")):
            shp = unzip_shp(CACHE / zname, Path(tmp) / Path(zname).stem)
            attrs = read_dbf(shp.with_suffix(".dbf"))
            for idx, parts in read_shp_lines(shp, bounds):
                row = attrs[idx]
                if kinds == "road":
                    if row.get("type") not in ROAD_TYPES:
                        continue
                    rasterize_lines(win, parts, road)
                else:
                    if "Centerline" in row.get("featurecla", "") and "Lake" in row.get("featurecla", ""):
                        continue   # a path drawn through a lake, not a river
                    rasterize_lines(win, parts, river)
    return river, road, lake_poly


def classify(win, shares, elev, p90, relief, river, road):
    """Apply RULES to every hex; returns tile ids (array of str)."""
    R = RULES
    n = GRID_ROWS * GRID_COLS
    tiles = np.empty(n, dtype=object)
    tl = treeline_m(win.lat)
    northern = win.lat >= R["boreal_min_lat"]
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
        elif s["built"] >= R["urban_built_share"]:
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


def build_window(sub_id, lat, lon, note):
    win = Window(lat, lon)
    win.id = sub_id
    bounds = win.lonlat_bounds()
    shares, elev, p90, relief = hex_stats(win, bounds)
    river, road, _ = line_layers(win, bounds)
    tiles = classify(win, shares, elev, p90, relief, river, road)
    base = int(math.floor(elev.min() / ELEVATION_STEP_M) * ELEVATION_STEP_M)
    steps = np.rint((elev - base) / ELEVATION_STEP_M).astype(int)
    cells = []
    for r in range(GRID_ROWS):
        for c in range(GRID_COLS):
            i = r * GRID_COLS + c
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
                   "cols": GRID_COLS, "rows": GRID_ROWS, "centred_on": note},
        "cells": cells,
    }
    return doc, win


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


def render_preview(doc, path, px_per_km=12):
    from PIL import Image, ImageDraw
    size = px_per_km / math.sqrt(3)
    shift = (GRID_ROWS - 1) // 2
    width = int(px_per_km * (GRID_COLS + 1))
    height = int(px_per_km * ROW_STEP * (GRID_ROWS + 1) + px_per_km)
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
    img.save(path, optimize=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--only", type=int, help="build one sub-area id")
    ap.add_argument("--preview-dir", type=Path,
                    default=REPO / "docs" / "plan" / "sprint" / "shots" / "C49")
    ap.add_argument("--stats", action="store_true", help="print tile counts per window")
    ap.add_argument("--no-write", action="store_true")
    args = ap.parse_args()
    args.preview_dir.mkdir(parents=True, exist_ok=True)
    for sub_id, (lat, lon, note) in sorted(WINDOWS.items()):
        if args.only and sub_id != args.only:
            continue
        doc, _ = build_window(sub_id, lat, lon, note)
        counts = {}
        for c in doc["cells"]:
            counts[c["tile"]] = counts.get(c["tile"], 0) + 1
        elevs = [c["elevation"] for c in doc["cells"]]
        print(f"sub_area_{sub_id}: {len(doc['cells'])} cells, elevation 0..{max(elevs)} steps "
              f"(base {doc['elevation_base_m']} m)", file=sys.stderr)
        if args.stats:
            print("   ", dict(sorted(counts.items(), key=lambda kv: -kv[1])), file=sys.stderr)
        if not args.no_write:
            write_json(WORLD_DIR / f"sub_area_{sub_id}.json", doc)
        render_preview(doc, args.preview_dir / f"sub_area_{sub_id}.png")


if __name__ == "__main__":
    main()
