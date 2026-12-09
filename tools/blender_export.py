#!/usr/bin/env python3
"""Regenerate every Blender-built asset into game/assets/models/ (C57).

    python3 tools/blender_export.py [--blender PATH] [--out DIR] [--only NAME ...] [--check]

Runs game/assets/source/blender/generate_assets.py in headless Blender. The
output is deterministic: `--check` regenerates into a temp dir and fails if the
committed .glb files differ.
"""
import argparse
import filecmp
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPT = os.path.join(ROOT, "game", "assets", "source", "blender", "generate_assets.py")
DEFAULT_OUT = os.path.join(ROOT, "game", "assets", "models")
DEFAULT_BLENDER = "/Applications/Blender.app/Contents/MacOS/Blender"


def find_blender(explicit):
    for candidate in (explicit, os.environ.get("BLENDER"), shutil.which("blender"), DEFAULT_BLENDER):
        if candidate and os.path.exists(candidate):
            return candidate
    sys.exit("Blender not found: pass --blender or set BLENDER")


def generate(blender, out_dir, only):
    cmd = [blender, "-b", "--factory-startup", "--python-exit-code", "1", "-P", SCRIPT, "--", "--out", out_dir]
    for name in only:
        cmd += ["--only", name]
    run = subprocess.run(cmd, capture_output=True, text=True)
    if run.returncode != 0:
        sys.exit("Blender failed:\n" + "\n".join((run.stdout + run.stderr).splitlines()[-12:]))
    return run.stdout


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--blender")
    p.add_argument("--out", default=DEFAULT_OUT)
    p.add_argument("--only", action="append", default=[])
    p.add_argument("--check", action="store_true", help="fail if committed files differ")
    args = p.parse_args(argv)
    blender = find_blender(args.blender)
    if args.check:
        with tempfile.TemporaryDirectory() as tmp:
            print(generate(blender, tmp, args.only), end="")
            bad = [n for n in sorted(os.listdir(tmp))
                   if not os.path.exists(os.path.join(args.out, n))
                   or not filecmp.cmp(os.path.join(tmp, n), os.path.join(args.out, n), shallow=False)]
            if bad:
                sys.exit("out of date: " + ", ".join(bad))
        print("assets up to date")
        return 0
    print(generate(blender, args.out, args.only), end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
