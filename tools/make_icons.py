#!/usr/bin/env python3
"""Make every app icon and the boot splash from the Blender scene (C62).

    python3 tools/make_icons.py [--blender PATH] [--keep DIR]

Renders game/assets/source/blender/generate_icons.py in headless Blender, then
writes the per-platform files under game/assets/icons/ and game/assets/ui/splash.png.
Needs ImageMagick (`magick`) and, for the .icns, macOS `iconutil`. The export
presets and project.godot point at the outputs (see PRESET_PATHS); the test in
tools/tests/test_icons.py keeps the two in step.
"""
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "game", "assets", "source", "blender", "generate_icons.py")
ICONS = os.path.join(ROOT, "game", "assets", "icons")
SPLASH = os.path.join(ROOT, "game", "assets", "ui", "splash.png")
DEFAULT_BLENDER = "/Applications/Blender.app/Contents/MacOS/Blender"

# Adaptive-icon safe zone: Android masks to a circle of 66 dp of 108 dp, so the
# foreground and monochrome art is shrunk to this fraction of the canvas.
ADAPTIVE_CONTENT = 0.68
ANDROID_CANVAS = 432
ANDROID_MAIN = 192
# macOS icons sit in a rounded square 824/1024 of the canvas (Apple's template).
MAC_CONTENT = 824
MAC_CORNER = 185
MAC_ICONSET = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
WINDOWS_ICO_SIZES = [256, 128, 64, 48, 32, 16]
LINUX_SIZES = [16, 32, 48, 64, 128, 256, 512]
IOS_LEGACY = {  # preset option -> pixels (the 1024 ones come from the renders)
    "icons/ios_128x128": 128, "icons/ios_136x136": 136, "icons/ios_192x192": 192,
    "icons/ipad_152x152": 152, "icons/ipad_167x167": 167, "icons/iphone_120x120": 120,
    "icons/iphone_180x180": 180, "icons/notification_114x114": 114, "icons/notification_40x40": 40,
    "icons/notification_60x60": 60, "icons/notification_76x76": 76, "icons/settings_58x58": 58,
    "icons/settings_87x87": 87, "icons/spotlight_120x120": 120, "icons/spotlight_80x80": 80,
}
PROJECT_ICON = "icon_512.png"

# preset index name -> {option: file under game/assets/icons}; everything the presets reference.
PRESET_PATHS = {
    "Windows x86_64": {"application/icon": "windows/icon.ico"},
    "macOS": {"application/icon": "macos/icon.icns"},
    "Android": {
        "launcher_icons/main_192x192": "android/main_192x192.png",
        "launcher_icons/adaptive_foreground_432x432": "android/adaptive_foreground_432x432.png",
        "launcher_icons/adaptive_background_432x432": "android/adaptive_background_432x432.png",
        "launcher_icons/adaptive_monochrome_432x432": "android/adaptive_monochrome_432x432.png",
    },
    "iOS": dict(
        {"icons/icon_1024x1024": "ios/icon_1024x1024.png",
         "icons/icon_1024x1024_dark": "ios/icon_1024x1024_dark.png",
         "icons/icon_1024x1024_tinted": "ios/icon_1024x1024_tinted.png"},
        **{opt: "ios/" + opt.split("/")[1] + ".png" for opt in IOS_LEGACY}),
}
# Linux has no icon option in its preset: it uses config/icon from project.godot.
PROJECT_SETTINGS = {
    "config/icon": PROJECT_ICON,
    "config/macos_native_icon": "macos/icon.icns",
    "config/windows_native_icon": "windows/icon.ico",
}


def magick(*args):
    subprocess.run(["magick", *map(str, args)], check=True)


def render(blender, out):
    cmd = [blender, "-b", "--factory-startup", "--python-exit-code", "1", "-P", SCRIPT, "--", "--out", out]
    run = subprocess.run(cmd, capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit("Blender failed:\n" + "\n".join((run.stdout + run.stderr).splitlines()[-12:]))


def sized(src, dst, px):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    magick(src, "-filter", "Lanczos", "-resize", f"{px}x{px}", dst)


def adaptive(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    inner = round(ANDROID_CANVAS * ADAPTIVE_CONTENT)
    magick(src, "-filter", "Lanczos", "-resize", f"{inner}x{inner}", "-background", "none",
           "-gravity", "center", "-extent", f"{ANDROID_CANVAS}x{ANDROID_CANVAS}", dst)


def mac_master(src, dst):
    """1024 canvas, rounded square of MAC_CONTENT px, transparent margin."""
    pad = (1024 - MAC_CONTENT) // 2
    magick(src, "-resize", f"{MAC_CONTENT}x{MAC_CONTENT}", "-background", "none", "-gravity", "center",
           "-extent", "1024x1024", "(", "-size", "1024x1024", "xc:none", "-fill", "white", "-draw",
           f"roundrectangle {pad},{pad} {pad + MAC_CONTENT - 1},{pad + MAC_CONTENT - 1} {MAC_CORNER},{MAC_CORNER}",
           ")", "-compose", "DstIn", "-composite", dst)


def make_icns(master, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        iconset = os.path.join(tmp, "icon.iconset")
        os.makedirs(iconset)
        for size, scale in MAC_ICONSET:
            name = f"icon_{size}x{size}" + ("@2x" if scale == 2 else "") + ".png"
            sized(master, os.path.join(iconset, name), size * scale)
        subprocess.run(["iconutil", "-c", "icns", iconset, "-o", dst], check=True)


def build(renders):
    full, dark, fg, bg, mono = (os.path.join(renders, n + ".png") for n in ("full", "dark", "fg", "bg", "mono"))
    shutil.rmtree(ICONS, ignore_errors=True)
    os.makedirs(ICONS)
    # iOS wants opaque squares; the system rounds them. Tinted is the luminance only.
    ios = os.path.join(ICONS, "ios")
    os.makedirs(ios)
    magick(full, "-alpha", "off", os.path.join(ios, "icon_1024x1024.png"))
    magick(dark, "-alpha", "off", os.path.join(ios, "icon_1024x1024_dark.png"))
    magick(full, "-alpha", "off", "-colorspace", "Gray", "-colorspace", "sRGB",
           os.path.join(ios, "icon_1024x1024_tinted.png"))
    for opt, px in IOS_LEGACY.items():
        magick(full, "-alpha", "off", "-filter", "Lanczos", "-resize", f"{px}x{px}",
               os.path.join(ios, opt.split("/")[1] + ".png"))
    # Android
    droid = os.path.join(ICONS, "android")
    sized(full, os.path.join(droid, "main_192x192.png"), ANDROID_MAIN)
    adaptive(fg, os.path.join(droid, "adaptive_foreground_432x432.png"))
    sized(bg, os.path.join(droid, "adaptive_background_432x432.png"), ANDROID_CANVAS)
    adaptive(mono, os.path.join(droid, "adaptive_monochrome_432x432.png"))
    # macOS
    with tempfile.TemporaryDirectory() as tmp:
        master = os.path.join(tmp, "mac_master.png")
        mac_master(full, master)
        make_icns(master, os.path.join(ICONS, "macos", "icon.icns"))
    # Windows
    os.makedirs(os.path.join(ICONS, "windows"))
    magick(full, "-alpha", "off", "-define", "icon:auto-resize=" + ",".join(map(str, WINDOWS_ICO_SIZES)),
           os.path.join(ICONS, "windows", "icon.ico"))
    # Linux (hicolor sizes for packagers; 512 is also the project icon)
    for px in LINUX_SIZES:
        sized(full, os.path.join(ICONS, "linux", f"icon_{px}.png"), px)
    shutil.copy(os.path.join(ICONS, "linux", "icon_512.png"), os.path.join(ICONS, PROJECT_ICON))
    shutil.copy(os.path.join(renders, "splash.png"), SPLASH)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--blender")
    p.add_argument("--keep", help="also leave the raw Blender renders in this directory")
    args = p.parse_args(argv)
    blender = next((c for c in (args.blender, os.environ.get("BLENDER"), shutil.which("blender"), DEFAULT_BLENDER)
                    if c and os.path.exists(c)), None)
    if not blender:
        sys.exit("Blender not found: pass --blender or set BLENDER")
    if not shutil.which("magick"):
        sys.exit("ImageMagick (magick) not found")
    with tempfile.TemporaryDirectory() as tmp:
        render(blender, tmp)
        if args.keep:
            shutil.copytree(tmp, args.keep, dirs_exist_ok=True)
        build(tmp)
    print("icons written to", ICONS)
    return 0


if __name__ == "__main__":
    sys.exit(main())
