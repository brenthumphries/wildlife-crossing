"""Tests for the cache-free parts of tools/geo_build.py (C51): reference-point
checks and segment derivation, on small hand-built axial grids."""
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import geo_build as g  # noqa: E402

HABITAT = {"forest", "railway"}


def strip_map(width=20, height=9, road_r=4, river_r=None):
    """Forest grid with a road along row `road_r` (and a river along `river_r`)."""
    tiles = {}
    for r in range(height):
        for q in range(-r // 2, width - r // 2):
            tiles[(q, r)] = "forest"
    for (q, r) in list(tiles):
        if r == road_r:
            tiles[(q, r)] = "road"
        if river_r is not None and r == river_r:
            tiles[(q, r)] = "river"
    return tiles


def site(**kw):
    base = {"id": "s_test", "sub_area_id": 7, "label": "Test", "hazard_type": "road",
            "connectivity_note": "n", "site_basis": "inferred", "site_source": "test"}
    base.update(kw)
    return base


class AxialDistance(unittest.TestCase):
    def test_neighbours_are_one_apart(self):
        for dq, dr in g.AXIAL_DIRS:
            self.assertEqual(g.axial_distance((0, 0), (dq, dr)), 1)

    def test_straight_line(self):
        self.assertEqual(g.axial_distance((0, 0), (3, -3)), 3)


class References(unittest.TestCase):
    def test_point_on_its_tile_passes(self):
        tiles = strip_map()
        out = g.check_references(tiles, [{"label": "hwy", "tile": "road", "anchor": (5, 4)}], 2)
        self.assertTrue(out[0]["ok"])
        self.assertEqual(out[0]["nearest_hexes"], 0)

    def test_point_too_far_fails_and_per_point_tolerance_applies(self):
        tiles = strip_map()
        far = {"label": "hwy", "tile": "road", "anchor": (5, 0)}   # 4 rows above the road
        self.assertFalse(g.check_references(tiles, [far], 2)[0]["ok"])
        self.assertTrue(g.check_references(tiles, [dict(far, tolerance_hexes=4)], 2)[0]["ok"])

    def test_missing_tile_or_anchor_fails(self):
        tiles = strip_map()
        out = g.check_references(tiles, [{"label": "rail", "tile": "railway", "anchor": (5, 4)},
                                         {"label": "off", "tile": "road", "anchor": None}], 2)
        self.assertEqual([o["ok"] for o in out], [False, False])


class Regions(unittest.TestCase):
    def test_road_splits_habitat_in_two(self):
        label, size = g.habitat_regions(strip_map(), HABITAT)
        self.assertEqual(len(size), 2)
        self.assertNotEqual(label[(5, 0)], label[(5, 8)])


class Segments(unittest.TestCase):
    def test_segment_is_the_road_around_the_site(self):
        tiles = strip_map()
        segs, problems = g.derive_segments(tiles, [site(anchor=(6, 2))], HABITAT)
        self.assertEqual(problems, [])
        seg = segs[0]
        self.assertEqual(len(seg["tiles"]), 2 * g.SEGMENT_HALF_LENGTH + 1)
        self.assertTrue(all(tiles[tuple(c)] == "road" for c in seg["tiles"]))
        self.assertEqual(len(seg["site_span"]), 1)
        self.assertEqual(seg["site_basis"], "inferred")

    def test_sliver_between_road_and_river_is_not_worth_joining(self):
        # The river one row below the road leaves no habitat strip: a road span
        # alone reaches only one region, so the site must span the river too.
        tiles = strip_map(road_r=4, river_r=5)
        segs, problems = g.derive_segments(tiles, [site(anchor=(6, 4))], HABITAT)
        self.assertEqual(segs, [])
        self.assertEqual(len(problems), 1)
        segs, problems = g.derive_segments(
            tiles, [site(anchor=(6, 4), span_through=["river"])], HABITAT)
        self.assertEqual(problems, [])
        self.assertEqual(len(segs[0]["site_span"]), 2)
        self.assertIn("river", {tiles[tuple(c)] for c in segs[0]["tiles"]})

    def test_segments_never_share_tiles(self):
        tiles = strip_map(width=30)
        segs, problems = g.derive_segments(
            tiles, [site(id="a", anchor=(8, 4)), site(id="b", anchor=(10, 4))], HABITAT)
        self.assertEqual(problems, [])
        a = {tuple(c) for c in segs[0]["tiles"]}
        b = {tuple(c) for c in segs[1]["tiles"]}
        self.assertFalse(a & b)

    def test_site_out_of_reach_is_a_problem(self):
        segs, problems = g.derive_segments(strip_map(), [site(anchor=None)], HABITAT)
        self.assertEqual((segs, len(problems)), ([], 1))


if __name__ == "__main__":
    unittest.main()
