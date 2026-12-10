---
title: "v0.3.0 cut: what ships, and whether 3D becomes the default (Q14)"
date: 2026-12-09
tags: [sprint, v0.3.0, release]
status: active
---

# v0.3.0 cut

Written by Q14 on day 2. Sources: `tools/sprint.py status`, every note in `notes/`,
`3d-parity.md` (V22), `mobile-metrics.md` (V21), and C65's notes.

## Decision: `3d_default = yes`

- **Parity.** V22 found 39 of 40 behaviours at parity and listed one defect (P01, stale season
  look after a load) and three legibility gaps (build ghost, segment/heat, crossing pieces). C65
  fixed exactly those (PR #178), with a test that fails without the P01 fix and before/after shots.
  The fifth gap, the phone opening camera, was fixed by C64 (#176).
  I did not re-run the parity walk after C65; C65's shots and tests are the evidence.
- **Frame time.** Android emulator, Bow Valley at 1x: 3D 55 to 58 fps (C65) against 2D 7.5 fps with
  about 4,500 draw calls. Desktop (Mac, quiet): 3D 5.8 ms paused against 2D 80 ms. This is
  acceptable. iOS could not run (x86_64-only simulator template); per the plan that does not count
  against 3D. Emulator figures are not phone figures.
- **Known caveat.** With the clock running, the simulation tick (about 600 agents on 4,032 hexes)
  gives 3D a p95 of 113 ms on desktop. It is not the renderer and 2D carries it too. It is listed
  under *What the release notes must say*.
- **Consequence.** C63 runs next (make 3D the default and remove the 2D renderer). It must update
  the two tests V22 named (`world_view_test.gd::test_renderer_defaults_to_2d`,
  `world_renderer_3d_test.gd::test_main_still_boots_in_2d_by_default`). The title-screen setting is
  not needed, because 3D is the default. The release items (V23, D12, B10) follow C63.

## Tiers

| Tier | Complete? |
|---|---|
| 1 (the release) | **Yes**, with one gap: iOS was never run (V21). Android was. |
| 2 (the vision) | **Yes.** All Blender art, 3D overlays and world select, the corridor world map and 3D parity are done. |
| 3 (polish) | **Partly.** Animals (C60) and lighting (C61) are done. C63 is pending. |

## Items

"Shipped" means landed in `release/v0.3.0` and will be in the release candidate.

| Item | Outcome | Reason |
|---|---|---|
| D11 Decisions, ADR 0023 accepted, mobile and geography ADRs | Shipped | #152 |
| C44 iOS and Android export presets, mobile build script | Shipped | #153. iOS exports and builds, but cannot be installed on the simulator (see V21) |
| C48 Real-geography sources and licences | Shipped | #154. Copernicus DEM and CC BY land cover notices stay with the data (product owner question in notes) |
| C52 World-view seam in 2D | Shipped | #155 |
| C49 Hex maps and elevation for every sub-area | Shipped | #156 |
| C53 3D renderer, orbit camera, picking | Shipped | #157 |
| C45 Touch input layer | Shipped | #158. Pinch is covered by synthetic-touch tests only |
| C54 3D terrain relief | Shipped | #159 |
| C51 Bow Valley re-fit to real geography | Shipped | #160. Species are still seeded by biome, so pronghorn die out and mountain caribou appear (notes) |
| C57 Blender pilot | Shipped | #161 |
| C46 Phone HUD and panels | Shipped | #167 |
| C47 Save on pause and resume | Shipped | #162. Confirmed on the Android emulator |
| C55 3D overlays | Shipped | #168 |
| C56 3D world select and segment zoom | Shipped | #169 |
| C58 All terrain tiles | Shipped | #163 |
| C59 Crossings, roads, rail, fences, props | Shipped | #164 |
| C50 Corridor-scale world map | Shipped | #170 |
| V21 Simulator and emulator verification | **Partial** | #171. Android walked and measured. iOS did not run. Not walked on Android: pinch, a confirmed long-press inspect, a placed crossing, a season change |
| C62 App icons and splash, six platforms | Shipped | #165 |
| C60 Eight species as billboard sprites | Shipped | #172 |
| C61 Lighting and seasonal grade | Shipped | #173. Gold across all forest tiles in fall is a judgement (notes) |
| V22 3D parity check | Shipped | #175. Its gaps were fixed by C65 and C64 |
| C64 Phone play fixes | Shipped | #176. Desktop now opens at 24 px tiles centred on the map |
| C65 3D polish | Shipped | #178 |
| Q14 This decision | Shipped | This pull request |
| C63 Make 3D the default, remove 2D | **Pending: runs before the release items** | Decided yes above |
| V23 Release regression | **Pending: runs before the release items** | Follows C63 |
| D12 Release notes and ADR amendments | **Pending: runs before the release items** | Follows V23 |
| B10 Release-candidate pull request into `main` | **Pending: runs before the release items** | Follows D12 |

Nothing is cut. D12 reports what finally happened to the pending items.

## What the release notes must say

1. **iOS builds export and compile but were not run.** Godot 4.6.3's simulator template has only an
   x86_64 slice and `simctl install` refuses it on iOS 26.5. No iOS frame time, memory or touch
   check exists. Real-device testing and TestFlight come after v0.3.0.
2. **Mobile numbers are from an Android emulator**, not a phone.
3. **Mobile input gaps**: pinch and long-press inspect are covered by synthetic tests, not by a
   hands-on or device run.
4. **Simulation stutter at 1x.** The real map with about 600 agents makes the tick the cost
   (p95 113 ms on desktop). C53 recorded about 3 fps in either renderer before the 3D models
   landed. Agent pathfinding is not capped or spread. Say so as a known issue.
5. **Data notices.** Copernicus DEM and CC BY land cover derivatives stay under their notices inside
   CC0 `game/data`; the product owner has not yet ruled on `LICENSE-ASSETS` wording.
6. **Ecology caveats.** Seeding by biome, not by sub-area species list, so pronghorn die out in Bow
   Valley and mountain caribou are seeded. Trains are not yet a mortality hazard.
7. **Only Bow Valley is playable**, as decided. No Indigenous names or narrative content.
8. **3D is the default and the 2D renderer is removed** once C63 lands. If C63 does not land, the
   notes must say 2D is still the default and 3D is `--renderer=3d` only.
