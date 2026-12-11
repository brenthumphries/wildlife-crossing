"""Checks the generated app icons exist at the sizes each platform needs and that the presets use them (C62)."""
import configparser
import os
import re
import struct
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import make_icons as mi  # noqa: E402

GAME = os.path.join(ROOT, "game")
ICONS = mi.ICONS


def png_size(path):
    with open(path, "rb") as f:
        head = f.read(24)
    assert head[:8] == b"\x89PNG\r\n\x1a\n", path
    return struct.unpack(">II", head[16:24])


def preset_options(name):
    text = open(os.path.join(GAME, "export_presets.cfg")).read()
    for block in re.split(r"(?m)^(?=\[preset\.\d+\]$)", text):
        if re.search(r'(?m)^name="%s"$' % re.escape(name), block):
            return dict(re.findall(r'(?m)^([\w/@]+)="([^"]*)"$', block))
    raise AssertionError("no preset " + name)


class IconFiles(unittest.TestCase):
    def test_every_preset_option_points_at_an_existing_file(self):
        for preset, options in mi.PRESET_PATHS.items():
            opts = preset_options(preset)
            for opt, rel in options.items():
                self.assertEqual(opts.get(opt), "res://assets/icons/" + rel, (preset, opt))
                self.assertTrue(os.path.isfile(os.path.join(ICONS, rel)), rel)

    def test_android_sizes(self):
        d = os.path.join(ICONS, "android")
        self.assertEqual(png_size(os.path.join(d, "main_192x192.png")), (192, 192))
        for n in ("adaptive_foreground", "adaptive_background", "adaptive_monochrome"):
            self.assertEqual(png_size(os.path.join(d, n + "_432x432.png")), (432, 432))

    def test_ios_sizes(self):
        for opt, px in mi.IOS_LEGACY.items():
            self.assertEqual(png_size(os.path.join(ICONS, "ios", opt.split("/")[1] + ".png")), (px, px))
        for n in ("", "_dark", "_tinted"):
            self.assertEqual(png_size(os.path.join(ICONS, "ios", "icon_1024x1024%s.png" % n)), (1024, 1024))

    def test_ios_icons_are_opaque(self):
        # App Store rejects an alpha channel: PNG colour type 2 (RGB) or 0 (grey), not 6 or 4.
        for n in ("icon_1024x1024.png", "icon_1024x1024_dark.png", "icon_1024x1024_tinted.png"):
            with open(os.path.join(ICONS, "ios", n), "rb") as f:
                self.assertIn(f.read(26)[25], (0, 2), n)

    def test_windows_ico_has_every_required_size(self):
        data = open(os.path.join(ICONS, "windows", "icon.ico"), "rb").read()
        reserved, kind, count = struct.unpack("<HHH", data[:6])
        self.assertEqual((reserved, kind), (0, 1))
        sizes = set()
        for i in range(count):
            w = data[6 + 16 * i] or 256
            sizes.add(w)
        self.assertGreaterEqual(sizes, {16, 32, 48, 64, 128, 256})

    def test_macos_icns(self):
        data = open(os.path.join(ICONS, "macos", "icon.icns"), "rb").read()
        self.assertEqual(data[:4], b"icns")
        self.assertEqual(struct.unpack(">I", data[4:8])[0], len(data))

    def test_linux_pngs_and_project_icon(self):
        for px in mi.LINUX_SIZES:
            self.assertEqual(png_size(os.path.join(ICONS, "linux", "icon_%d.png" % px)), (px, px))
        self.assertEqual(png_size(os.path.join(ICONS, mi.PROJECT_ICON)), (512, 512))

    def test_project_settings_and_splash(self):
        text = open(os.path.join(GAME, "project.godot")).read()
        for key, rel in mi.PROJECT_SETTINGS.items():
            self.assertIn('%s="res://assets/icons/%s"' % (key, rel), text)
        self.assertIn('boot_splash/image="res://assets/ui/splash.png"', text)
        w, h = png_size(mi.SPLASH)
        self.assertEqual(w * 9, h * 16)

    def test_exclude_filter_kept(self):
        for preset in mi.PRESET_PATHS:
            self.assertEqual(preset_options(preset).get("exclude_filter"), "addons/gut/*,tests/*")


if __name__ == "__main__":
    unittest.main()
