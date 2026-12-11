#!/usr/bin/env python3
"""Download the real-geography sources for the Y2Y corridor into a cache outside the repo.

Rationale (2026-12-08, ADR 0025): sub-area and world maps are derived from real
elevation, land cover, rivers and roads. ``tools/geo_build.py`` (a later item)
reads what this script fetches. Keeping the fetch separate, stdlib-only and
re-runnable means anyone can reproduce the inputs, and the repo never carries
the raw downloads (their licences, recorded in ``THIRD-PARTY-NOTICES.md``, are
attribution-only and the files are gigabytes).

``tools/geo_sources.json`` is the committed manifest: each source's URL,
licence name, licence URL and attribution text as published. This script fills
in ``date_fetched`` and per-file SHA-256 checksums after a download, so a later
run can verify the cache without trusting the network.

**Licence gate.** A source whose licence text matches a forbidden marker
(ODbL, OpenStreetMap, share-alike, non-commercial) is refused before any
download. ``game/data`` is CC0 and cannot carry those terms.

Downloads are resumable: bytes go to ``<name>.part`` and continue with an HTTP
Range request after an interruption. A finished file is skipped if its
recorded checksum still matches.

Usage:
    geo_fetch.py list                       # show sources and cache state
    geo_fetch.py fetch [--only ID ...]      # download, then update the manifest
    geo_fetch.py verify                     # re-hash the cache against the manifest
    --cache DIR   cache directory (default ~/wildlife-sprint/cache/geo,
                  or $GEO_CACHE)
"""

from __future__ import annotations

import argparse
import concurrent.futures
import datetime
import hashlib
import json
import math
import os
import pathlib
import sys
import urllib.error
import urllib.request

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST_PATH = pathlib.Path(__file__).resolve().parent / "geo_sources.json"
DEFAULT_CACHE = "~/wildlife-sprint/cache/geo"
CHUNK_BYTES = 1 << 20
TIMEOUT_SECONDS = 60
WORKERS = 8
RETRIES = 4
USER_AGENT = "geo-fetch/1.0"


class LicenceError(Exception):
    """A source's licence text matches a forbidden marker."""


def load_manifest(path: pathlib.Path = MANIFEST_PATH) -> dict:
    """Read the committed source manifest."""
    with open(path, encoding="utf-8") as fh:
        return json.load(fh)


def save_manifest(manifest: dict, path: pathlib.Path = MANIFEST_PATH) -> None:
    """Write the manifest back with stable formatting."""
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(manifest, fh, indent=2, ensure_ascii=False)
        fh.write("\n")


def check_licence(source: dict, forbidden: list[str]) -> None:
    """Raise LicenceError if the source's licence or URLs hit a forbidden marker."""
    haystack = " ".join(
        str(source.get(key, "")) for key in ("name", "licence_name", "licence_url", "landing_url")
    ).lower()
    haystack += " " + " ".join(source_urls(source)).lower()
    for marker in forbidden:
        if marker.lower() in haystack:
            raise LicenceError(f"{source['id']}: forbidden licence marker {marker!r}")


def source_urls(source: dict) -> list[str]:
    """Every URL a source downloads from (tile list excluded)."""
    urls = [source[k] for k in ("url",) if k in source and source.get("kind") != "copernicus_dem_tiles"]
    urls += source.get("urls", [])
    return urls


def tile_names(bbox: dict) -> list[str]:
    """Copernicus 1-degree tile stems covering the bbox, e.g. N51_00_W116_00.

    A tile named N51 W116 covers latitude 51 to 52 and longitude -116 to -115.
    """
    south = math.floor(bbox["south"])
    north = math.ceil(bbox["north"])
    west = math.floor(bbox["west"])
    east = math.ceil(bbox["east"])
    names = []
    for lat in range(south, north):
        for lon in range(west, east):
            ns = "N" if lat >= 0 else "S"
            ew = "E" if lon >= 0 else "W"
            names.append(f"{ns}{abs(lat):02d}_00_{ew}{abs(lon):03d}_00")
    return names


def copernicus_tile_url(base: str, stem: str) -> tuple[str, str]:
    """(url, cache file name) for one GLO-90 tile stem."""
    folder = f"Copernicus_DSM_COG_30_{stem}_DEM"
    return f"{base}{folder}/{folder}.tif", f"{folder}.tif"


def sha256_of(path: pathlib.Path) -> str:
    """SHA-256 hex digest of a file."""
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(CHUNK_BYTES), b""):
            digest.update(chunk)
    return digest.hexdigest()


def md5_of(path: pathlib.Path) -> str:
    """MD5 hex digest, only for checking a publisher's published checksum."""
    digest = hashlib.md5()  # noqa: S324 - integrity check against the publisher, not security
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(CHUNK_BYTES), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, dest: pathlib.Path) -> bool:
    """Download url to dest, resuming a .part file. Returns False on HTTP 404."""
    dest.parent.mkdir(parents=True, exist_ok=True)
    part = dest.with_name(dest.name + ".part")
    for attempt in range(RETRIES):
        have = part.stat().st_size if part.exists() else 0
        request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
        if have:
            request.add_header("Range", f"bytes={have}-")
        try:
            with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as resp:
                mode = "ab" if (have and resp.status == 206) else "wb"
                with open(part, mode) as out:
                    while True:
                        chunk = resp.read(CHUNK_BYTES)
                        if not chunk:
                            break
                        out.write(chunk)
            os.replace(part, dest)
            return True
        except urllib.error.HTTPError as err:
            if err.code == 404:
                return False
            if err.code == 416 and part.exists():
                # Range not satisfiable: the .part is already complete.
                os.replace(part, dest)
                return True
            if attempt == RETRIES - 1:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError):
            if attempt == RETRIES - 1:
                raise
    return False


def fetch_file(url: str, dest: pathlib.Path, known: dict | None) -> dict | None:
    """Fetch one file unless the cache already matches. Returns its manifest entry."""
    if dest.exists() and known and known.get("sha256") and sha256_of(dest) == known["sha256"]:
        return known
    if not download(url, dest):
        return None
    return {"url": url, "bytes": dest.stat().st_size, "sha256": sha256_of(dest)}


def available_tiles(source: dict) -> set[str]:
    """Tile folder names the publisher lists (ocean tiles do not exist)."""
    request = urllib.request.Request(source["tile_list_url"], headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as resp:
        return {line.strip() for line in resp.read().decode().splitlines() if line.strip()}


def fetch_source(source: dict, bbox: dict, cache: pathlib.Path) -> None:
    """Download everything a source needs and update its manifest entry in place."""
    out_dir = cache / source["id"]
    known = source.get("files", {})
    jobs: list[tuple[str, pathlib.Path, str]] = []
    if source["kind"] == "copernicus_dem_tiles":
        listed = available_tiles(source)
        for stem in tile_names(bbox):
            url, name = copernicus_tile_url(source["url"], stem)
            if name[:-4] in listed:
                jobs.append((url, out_dir / name, name))
    elif source["kind"] == "single_file":
        name = source["url"].rsplit("/", 1)[1]
        jobs.append((source["url"], out_dir / name, name))
    else:
        for url in source["urls"]:
            name = url.rsplit("/", 1)[1]
            jobs.append((url, out_dir / name, name))

    files: dict = {}
    with concurrent.futures.ThreadPoolExecutor(max_workers=WORKERS) as pool:
        futures = {pool.submit(fetch_file, url, dest, known.get(name)): name for url, dest, name in jobs}
        for done, future in enumerate(concurrent.futures.as_completed(futures), 1):
            name = futures[future]
            entry = future.result()
            if entry is None:
                print(f"  missing upstream (404): {name}", file=sys.stderr)
                continue
            files[name] = entry
            if len(jobs) > 20 and done % 50 == 0:
                print(f"  {source['id']}: {done}/{len(jobs)}")
    if not files:
        raise RuntimeError(f"{source['id']}: nothing downloaded")

    published = source.get("published_md5")
    if published:
        name = next(iter(files))
        actual = md5_of(out_dir / name)
        if actual != published:
            raise RuntimeError(f"{source['id']}: md5 {actual} != published {published}")
    source["files"] = dict(sorted(files.items()))
    source["date_fetched"] = datetime.date.today().isoformat()


def verify_source(source: dict, cache: pathlib.Path) -> list[str]:
    """Problems found re-hashing a source's cached files; empty if clean."""
    problems = []
    for name, entry in source.get("files", {}).items():
        path = cache / source["id"] / name
        if not path.exists():
            problems.append(f"{source['id']}/{name}: missing")
        elif sha256_of(path) != entry["sha256"]:
            problems.append(f"{source['id']}/{name}: checksum mismatch")
    return problems


def resolve_cache(arg: str | None) -> pathlib.Path:
    """Cache directory; refuses any path inside the repository."""
    cache = pathlib.Path(arg or os.environ.get("GEO_CACHE") or DEFAULT_CACHE).expanduser().resolve()
    if cache == REPO_ROOT or REPO_ROOT in cache.parents:
        raise SystemExit(f"cache {cache} is inside the repository; raw geodata must stay outside it")
    return cache


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("command", choices=["list", "fetch", "verify"])
    parser.add_argument("--only", nargs="+", metavar="ID", help="source ids to act on")
    parser.add_argument("--cache", help="cache directory")
    args = parser.parse_args(argv)

    manifest = load_manifest()
    cache = resolve_cache(args.cache)
    sources = [s for s in manifest["sources"] if not args.only or s["id"] in args.only]
    for source in sources:
        check_licence(source, manifest["forbidden_licence_markers"])

    if args.command == "list":
        print(f"cache: {cache}\nbbox: {manifest['bbox']}")
        for s in sources:
            print(f"{s['id']:<12} {s['licence_name']:<60} files={len(s['files'])} fetched={s['date_fetched']}")
        return 0
    if args.command == "verify":
        problems = [p for s in sources for p in verify_source(s, cache)]
        print("\n".join(problems) or "cache matches manifest")
        return 1 if problems else 0

    for source in sources:
        print(f"fetching {source['id']} -> {cache / source['id']}")
        fetch_source(source, manifest["bbox"], cache)
        save_manifest(manifest)  # checkpoint after each source
        print(f"  {len(source['files'])} files")
    return 0


if __name__ == "__main__":
    sys.exit(main())
