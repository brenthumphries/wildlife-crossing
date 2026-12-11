#!/usr/bin/env python3
"""Regenerate the species billboard sprite sheets into game/assets/sprites/species/ (C60).

    python3 tools/species_sprites.py [--blender PATH] [--out DIR] [--only NAME ...]
                                     [--blend FILE] [--contact FILE]

Runs game/assets/source/blender/generate_species.py in headless Blender. Output is
deterministic frame for frame, so a rerun reproduces the committed PNGs.
"""
import argparse
import os
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "game", "assets", "source", "blender", "generate_species.py")
DEFAULT_OUT = os.path.join(ROOT, "game", "assets", "sprites", "species")
DEFAULT_BLENDER = "/Applications/Blender.app/Contents/MacOS/Blender"


def find_blender(explicit):
    for candidate in (explicit, os.environ.get("BLENDER"), shutil.which("blender"), DEFAULT_BLENDER):
        if candidate and os.path.exists(candidate):
            return candidate
    sys.exit("Blender not found: pass --blender or set BLENDER")


def command(blender, out, only, blend, contact):
    cmd = [blender, "-b", "--factory-startup", "--python-exit-code", "1", "-P", SCRIPT, "--", "--out", out]
    for name in only:
        cmd += ["--only", name]
    if blend:
        cmd += ["--blend", blend]
    if contact:
        cmd += ["--contact", contact]
    return cmd


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--blender")
    p.add_argument("--out", default=DEFAULT_OUT)
    p.add_argument("--only", action="append", default=[])
    p.add_argument("--blend")
    p.add_argument("--contact")
    args = p.parse_args(argv)
    run = subprocess.run(command(find_blender(args.blender), args.out, args.only, args.blend, args.contact),
                         capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit("Blender failed:\n" + "\n".join((run.stdout + run.stderr).splitlines()[-15:]))
    print(run.stdout, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
