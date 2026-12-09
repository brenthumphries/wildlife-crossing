"""Tests for tools/blender_export.py: the Blender lookup and the argument handling."""
import os
import sys
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import blender_export  # noqa: E402


class FindBlenderTest(unittest.TestCase):
    def test_explicit_path_wins(self):
        self.assertEqual(blender_export.find_blender(__file__), __file__)

    def test_missing_blender_exits_with_a_message(self):
        with mock.patch.dict(os.environ, {}, clear=True), \
                mock.patch("shutil.which", return_value=None), \
                mock.patch.object(blender_export, "DEFAULT_BLENDER", "/nonexistent/blender"):
            with self.assertRaises(SystemExit):
                blender_export.find_blender(None)

    def test_the_generator_script_exists(self):
        self.assertTrue(os.path.exists(blender_export.SCRIPT))


class GenerateCommandTest(unittest.TestCase):
    def test_only_flags_are_passed_through(self):
        with mock.patch("subprocess.run") as run:
            run.return_value.stdout = ""
            blender_export.generate("/b", "/out", ["tile_forest", "tile_alpine"])
        cmd = run.call_args[0][0]
        self.assertEqual(cmd.count("--only"), 2)
        self.assertIn("/out", cmd)


if __name__ == "__main__":
    unittest.main()
