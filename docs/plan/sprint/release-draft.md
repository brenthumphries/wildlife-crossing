---
title: "GitHub release body draft: v0.3.0"
date: 2026-12-09
status: draft
---

Not published. Paste into the GitHub release after the signing runbook. Fill the date and file list first.

---

# Wildlife Crossing v0.3.0

The world is now 3D. Look at Bow Valley through a camera you control, over hex terrain raised from real elevation, with models, animals and lighting that change with the seasons. The map under it is real: elevation, land cover, rivers, roads and the railway, and the world map shows the whole Yellowstone to Yukon corridor. The game also gains Android and iOS builds with touch controls.

## Highlights

- 3D view with pan, zoom, rotate and tilt. The 2D view is removed.
- Bow Valley re-fitted to real geography, Lake Louise to Canmore.
- All twelve regions mapped from real data; the corridor world map in relief.
- 19 terrain tiles, crossings, roads, rail, fences, props and eight species, made in Blender.
- Touch input and a phone layout; saves on pause.

## Known issues

- Only Bow Valley is playable; eleven regions are locked.
- iOS builds were never run, and Android was tested on an emulator only. No store builds.
- The simulation stutters at 1x speed with about 600 animals.
- Old saves load but lose their crossings and populations.
- Species are seeded by biome, so pronghorn die out; trains are not yet a hazard.
- Windows and Linux builds are unsigned.

Full notes: `docs/release-notes/v0.3.0.md`.

## Downloads

| File | Platform |
|---|---|
| (macOS disk image) | macOS, signed and notarized |
| (.exe and .pck) | Windows, unsigned |
| (.x86_64 and .pck) | Linux, unsigned |
| SHA256SUMS.txt and .asc | Signed checksums |

## Data credits

Copernicus DEM GLO-90, Copernicus Global Land Service land cover (CC BY 4.0) and Natural Earth. See `THIRD-PARTY-NOTICES.md`.
