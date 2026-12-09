#!/usr/bin/env python3
"""Tests for tools/geo_fetch.py: bounding box, tile names, manifest, licence gate, resume.

Stdlib only, because CI's tools job has no geo environment. Nothing here touches
the network: downloads run against a throwaway local HTTP server.

Run:
    python3 -m unittest discover -s tools/tests -b
"""

from __future__ import annotations

import hashlib
import http.server
import json
import pathlib
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import geo_fetch  # noqa: E402

PAYLOAD = bytes(range(256)) * 40


class _RangeHandler(http.server.BaseHTTPRequestHandler):
    """Serves PAYLOAD at /file with Range support, 404 elsewhere."""

    def log_message(self, *args):  # silence
        pass

    def do_GET(self):  # noqa: N802
        if self.path != "/file":
            self.send_error(404)
            return
        start = 0
        header = self.headers.get("Range")
        if header:
            start = int(header.split("=")[1].rstrip("-"))
            self.send_response(206)
        else:
            self.send_response(200)
        body = PAYLOAD[start:]
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.manifest = geo_fetch.load_manifest()

    def test_bbox_covers_the_corridor(self):
        b = self.manifest["bbox"]
        self.assertLessEqual(b["south"], 42.5)  # Wind River Range
        self.assertGreaterEqual(b["north"], 64.0)
        self.assertLess(b["west"], b["east"])
        self.assertLess(b["south"], b["north"])

    def test_every_source_has_recorded_licence_fields(self):
        needed = ("id", "licence_name", "licence_url", "attribution", "landing_url", "date_fetched", "files")
        for source in self.manifest["sources"]:
            for key in needed:
                self.assertIn(key, source, f"{source.get('id')} lacks {key}")
            self.assertTrue(source["licence_url"].startswith("https://"))

    def test_four_required_layers_are_present(self):
        layers = " ".join(s["layer"] for s in self.manifest["sources"])
        for word in ("elevation", "land cover", "rivers", "roads"):
            self.assertIn(word, layers)

    def test_no_forbidden_licence_in_manifest(self):
        for source in self.manifest["sources"]:
            geo_fetch.check_licence(source, self.manifest["forbidden_licence_markers"])

    def test_fetched_entries_carry_checksums(self):
        for source in self.manifest["sources"]:
            if source["date_fetched"]:
                self.assertTrue(source["files"])
                for entry in source["files"].values():
                    self.assertEqual(len(entry["sha256"]), 64)


class LicenceGateTests(unittest.TestCase):
    def test_odbl_source_is_refused(self):
        bad = {"id": "osm", "name": "Roads", "licence_name": "Open Database License (ODbL)",
               "licence_url": "https://opendatacommons.org/licenses/odbl/", "landing_url": "x", "url": "x"}
        with self.assertRaises(geo_fetch.LicenceError):
            geo_fetch.check_licence(bad, ["odbl"])

    def test_openstreetmap_url_is_refused(self):
        bad = {"id": "r", "name": "x", "licence_name": "x", "licence_url": "x", "landing_url": "x",
               "urls": ["https://download.geofabrik.de/openstreetmap/x.pbf"]}
        with self.assertRaises(geo_fetch.LicenceError):
            geo_fetch.check_licence(bad, ["openstreetmap"])


class TileTests(unittest.TestCase):
    def test_tile_count_and_edges(self):
        bbox = {"west": -140.0, "south": 42.0, "east": -108.0, "north": 65.0}
        names = geo_fetch.tile_names(bbox)
        self.assertEqual(len(names), 23 * 32)
        self.assertIn("N42_00_W140_00", names)
        self.assertIn("N64_00_W109_00", names)
        self.assertNotIn("N65_00_W109_00", names)

    def test_tile_url_shape(self):
        url, name = geo_fetch.copernicus_tile_url("https://h/", "N51_00_W116_00")
        self.assertEqual(name, "Copernicus_DSM_COG_30_N51_00_W116_00_DEM.tif")
        self.assertEqual(url, "https://h/Copernicus_DSM_COG_30_N51_00_W116_00_DEM/" + name)

    def test_fractional_bbox_rounds_outward(self):
        names = geo_fetch.tile_names({"west": -115.5, "south": 50.5, "east": -114.5, "north": 51.5})
        self.assertEqual(len(names), 4)


class CacheTests(unittest.TestCase):
    def test_cache_inside_repo_is_refused(self):
        with self.assertRaises(SystemExit):
            geo_fetch.resolve_cache(str(geo_fetch.REPO_ROOT / "cache"))

    def test_default_cache_is_outside_repo(self):
        cache = geo_fetch.resolve_cache(None)
        self.assertNotIn(geo_fetch.REPO_ROOT, [cache, *cache.parents])


class DownloadTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), _RangeHandler)
        cls.base = f"http://127.0.0.1:{cls.server.server_address[1]}"
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()

    def test_download_and_checksum(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = pathlib.Path(tmp) / "a" / "file"
            entry = geo_fetch.fetch_file(self.base + "/file", dest, None)
            self.assertEqual(entry["sha256"], hashlib.sha256(PAYLOAD).hexdigest())
            self.assertEqual(entry["bytes"], len(PAYLOAD))

    def test_resume_from_part_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = pathlib.Path(tmp) / "file"
            dest.with_name("file.part").write_bytes(PAYLOAD[:1000])
            self.assertTrue(geo_fetch.download(self.base + "/file", dest))
            self.assertEqual(dest.read_bytes(), PAYLOAD)
            self.assertFalse(dest.with_name("file.part").exists())

    def test_known_good_file_is_not_refetched(self):
        with tempfile.TemporaryDirectory() as tmp:
            dest = pathlib.Path(tmp) / "file"
            first = geo_fetch.fetch_file(self.base + "/file", dest, None)
            # A URL that would 404 proves no request is made.
            again = geo_fetch.fetch_file(self.base + "/gone", dest, first)
            self.assertEqual(again, first)

    def test_404_returns_none(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(geo_fetch.fetch_file(self.base + "/gone", pathlib.Path(tmp) / "x", None))


if __name__ == "__main__":
    unittest.main()
