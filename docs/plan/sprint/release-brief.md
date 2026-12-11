## release: v0.3.0

Nine-day sprint, 32 pull requests merged into `release/v0.3.0` (#152 to #183). **Not merged, not tagged, no auto-merge.** Each pull request merged only after CI passed. At V23 the suite was 62 GUT scripts / 1,024 tests and 294 tool tests (V23, #182).

### What shipped

| Effort | Pull requests |
|---|---|
| iOS and Android | #153 presets and build script, #158 touch layer, #167 phone HUD, #162 save on pause, #165 icons and splash, #176 phone play fixes, #171 Android emulator run |
| Real map of the corridor | #154 sources and licences, #156 all 12 sub-area maps, #160 Bow Valley re-fit, #170 corridor world map |
| 3D and Blender art | #155 world-view seam, #157 renderer and camera, #159 relief, #168 overlays, #169 world select and zoom, #161 pilot, #163 19 tiles, #164 crossings, roads, rail, props, #172 eight species, #173 lighting and seasons, #175 and #178 parity and polish |
| Decision and release | #152 ADRs 0023 to 0025, #180 cut (3D default), #181 3D only, 2D removed, #182 regression, #183 release notes and doc amendments |

3D is the default and the only view. Bow Valley is the only playable region.

### What was cut or partial

Nothing was cut (`docs/plan/sprint/cut.md`). Partial:

- **iOS never ran.** Godot 4.6.3's simulator template is x86_64 only. It exports and compiles.
- **Android** was walked on an emulator, not a phone. Pinch, a confirmed long-press, a placed crossing and a season change were not walked by hand.
- **Known issues** (release notes): simulation stutter at 1x (p95 113 ms desktop), old saves lose crossings, species seeded by biome, trains not a hazard.

### Decisions taken without you

Accept or reverse each.

| # | Decision | From |
|---|---|---|
| 1 | 3D is default, 2D removed | Q14 |
| 2 | Copernicus DEM and CC BY land-cover notices stay on the data inside CC0 `game/data`; `LICENSE-ASSETS` not reworded | C48 |
| 3 | Mobile licences ride in the in-app Credits screen | C44 |
| 4 | iOS verification left for a device or a newer template, after v0.3.0 | V21 |
| 5 | Old saves lose crossings, no refund | V23 |
| 6 | Blender generator scripts stay MIT despite `import bpy` | D12 |
| 7 | Pronghorn and mountain caribou seeded by biome, left as is; trains not a hazard | C51 |
| 8 | Two overpass sites inferred | C51 |
| 9 | Elevation true, not exaggerated | C54 |
| 10 | Desktop opens at 24 px tiles, centred | C64 |
| 11 | Heat 40% over forest; gold on all forest tiles in fall | C55, C61 |
| 12 | `Animal.tscn` left unused; Menu button desktop-hidden | D12, C46 |
| 13 | Agent pathfinding not capped | C53 |

### What to walk (30 minutes, in order)

1. **3D view (10 min).** Run the game, open Bow Valley. Pan, zoom, rotate, tilt. Place a crossing, turn on the heat overlay, change season.
2. **Corridor map (5 min).** Exit to world select; check the relief, locked regions and fly-in.
3. **Phone (10 min).** `tools/build_mobile.sh` on the Android emulator: boot, tap, drag, one save and resume.
4. **Art (5 min).** Shots in `docs/plan/sprint/shots/`, judged against `art-direction.md`. First check: does the faceted look read as Stardew-warm; are the dark forests too dark.

### Sign-off

Merging attests every sprint commit under the ADR 0019 amendment: they carry the configured sign-off, and your merge is the attestation.

### Left for you

Root `CLAUDE.md` still describes a 2D pixel-art game and I may not edit it. `website/index.html` still says Mac, Windows and Linux only.

### After merge

1. Fill the date and Downloads table in `docs/release-notes/v0.3.0.md`; flip `status: draft`.
2. Tag `v0.3.0`.
3. Follow `docs/signing-runbook.md` (macOS notarisation, checksums, signature).
4. Publish the release from `docs/plan/sprint/release-draft.md`.

Sprint item B10
