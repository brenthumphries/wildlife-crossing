---
title: "3D parity with 2D (V22)"
date: 2026-12-09
tags: [sprint, v0.3.0, 3d]
status: active
---

# 3D parity with 2D

Q14 reads this. **Verdict: not full parity yet. Every 2D behaviour works in 3D, and 3D adds rotate, tilt, terrain relief, models, billboard animals and a seasonal grade, but one real defect (the season look is stale after a load or Continue) and four legibility gaps (listed at the end) should be fixed before 3D replaces 2D.**

Evidence: `tools/shot_parity.gd` boots Main in each renderer and walks the checklist. It asserts the behaviour and saves a shot per item, in `shots/V22/3d-<id>.png` and, for comparison, `2d-<id>.png`. Raw results: `shots/V22/results-3d.tsv`, `results-2d.tsv`. Shots are downsized (3D 960 px, 2D 640 px, palette-reduced) to keep the repository small. Re-run with
`godot --path game -s ../tools/shot_parity.gd -- --renderer=3d --out=docs/plan/sprint/shots/V22` (needs a window).

**How to read the result.** *Pass* = the behaviour works in 3D and I judged the shot legible. *Pass (note)* = works, with a weakness worth fixing. *Fail* = wrong or missing. The mechanical check passed for every row in both renderers; the judgement is mine, from the shots, against `art-direction.md`.

The checklist comes from the UI scripts in `game/scripts/ui/`, ADR 0021 (world select shows the live world), ADR 0022 (seasonal terrain) and the v0.2.0 *What's new*.

## World and agents

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| W01 | Bow Valley terrain, every tile drawn (4,032) | **Pass.** 4,032 drawn, 18 tile types as Blender prisms, relief, roads, rail, forest | `3d-W01-terrain.png` |
| W02 | Agents (animals) drawn and moving | **Pass.** 522 alive, 522 drawn; all eight species have a sprite sheet | `3d-W02-agents.png`, `3d-W02b-agents-close.png` |
| W03 | Crossings drawn once built | **Pass (fixed in C65).** A gold span underlay under every overpass tile joins the Blender pieces into one continuous crossing. Shots `C65/*-overpass-*` | `3d-B06-confirm-builds-crossing.png` |

## Camera and picking

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| C01 | Drag to pan | **Pass** | `3d-C01-pan.png` |
| C02 | Wheel / pinch to zoom | **Pass** (46 px to 69 px a tile at 1.5x) | `3d-C02-zoom.png` |
| C03 | (2D has none) rotate | **Pass**, new in 3D | `3d-C03-rotate.png` |
| C04 | (2D has none) tilt | **Pass**, new in 3D | `3d-C04-tilt.png` |
| C05 | A screen point picks the tile under it | **Pass.** 10 of 10 span tiles round-trip, including on slopes | `3d-C05-picking.png` |

## Build mode

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| B01 | B or Menu > Tutorial crossing enters build mode | **Pass** | `3d-B01-enter-build-mode.png` |
| B02 | Click or tap toggles a span tile | **Pass.** 3 of 3 | `3d-B02-click-selects-tiles.png` |
| B03 | Chosen tiles tinted, hover ghost, running cost | **Pass (fixed in C65).** Chosen tiles are now a near-opaque blue (2D's meaning) with a white outline and read at a glance in all four seasons. The build hover marker was confirmed with a real pointer (`Input.warp_mouse`, Main's own hover path resolved the tile under it) and shows as a green hex next to the chosen tiles. Shots `docs/plan/sprint/shots/C65/before-chosen-*` and `after-chosen-*` | `3d-B03-ghost-preview-and-cost.png`, `3d-B05-hotspot-rings-and-full-span.png` |
| B04 | Hotspot rings from a corridor study | **Pass.** Orange rings on 119 hotspot tiles | `3d-O01-hotspot-rings.png` |
| B05 | Enter confirms: crossing built, budget charged, corridor count and milestone banner | **Pass.** 1 crossing, 10 tiles, "First crossing" banner | `3d-B06-confirm-builds-crossing.png`, `3d-B08-milestone-celebration.png` |
| B06 | Escape cancels | **Pass** | `3d-B07-cancel.png` |

## Overlay and world select

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| O01 | Connectivity heat overlay | **Pass (fixed in C65).** Heat alpha raised for 3D (boost +0.30, capped 0.88) so the tint reads at wide framing and in every season; 2D unchanged. Shots `C65/*-heat-*` | `3d-O02-connectivity-heat.png` |
| O02 | Segment hover highlight (ADR 0021, #84) | **Pass (fixed in C65).** Segment hover is a stronger violet fill with a white outline, lifted over models so roads no longer bury it. Shots `C65/*-segment-*` | `3d-O03-segment-hover-highlight.png`, `3d-M04-segment-hover-label.png` |
| M01 | M or Add crossing opens the world map | **Pass** | `3d-M01-world-view-opens.png` |
| M02 | Sub-area hover summary (#106) | **Pass.** "7 segments, 1 existing crossing" | `3d-M02-sub-area-summary-hover.png` |
| M03 | Zoom flies into segment mode and the live world shows through (ADR 0021) | **Pass.** At 24 px asked, 24.0 px measured, mode SEGMENT. Thresholds were re-tuned in C56 | `3d-M03-segment-zoom-activates.png` |
| M04 | Hover shows a connectivity label (#107) | **Pass.** "Well connected" | `3d-M04-segment-hover-label.png` |
| M05 | Click a road opens the confirm panel with the crossing count (#76, #105) | **Pass** | `3d-M05-click-opens-confirm-panel.png` |
| M06 | Confirm hands off to build mode | **Pass** | `3d-M06-confirm-enters-build-mode.png` |
| M07 | Long-press inspect on touch | **Pass** | `3d-M07-touch-inspect.png` |
| M08 | Leaving restores the player's camera exactly | **Pass** | `3d-M08-exit-restores-camera.png` |

## Seasons

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| S01 | Each season visible in the terrain (ADR 0022: rivers freeze, banks flood) | **Pass.** Bow Valley now has 91 river tiles. Frozen rivers show white in both renderers. 3D adds a per-season sun, sky and terrain grade (C61) | `3d-S01-season-spring.png`, `-summer`, `-fall`, `-winter` |
| S02 | The grizzly is absent in winter, crossings rise in migration season | **Pass.** Simulation-only, shared by both renderers (not re-shot) | n/a |

## UI over the view

All of these are CanvasLayers that sit over either renderer unchanged. They show identical pixels over 3D.

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| U01 | Pause / 1x / 2x / 4x | **Pass.** 0, 1, 2, 4 | `3d-U01-time-controls.png` |
| U02 | Budget, donation, clock, calendar, milestone track | **Pass** | `3d-U02-hud-budget-clock-calendar.png` |
| U03 | Toasts | **Pass** | `3d-U03-toasts.png` |
| U04 | Info panel (I, Info button) | **Pass** | `3d-U04-info-panel.png` |
| U05 | Pause menu | **Pass** | `3d-U05-pause-menu.png` |
| U06 | Text size larger / smaller / reset | **Pass** | `3d-U06-text-size.png` |
| U07 | Credits (F1) | **Pass** | `3d-U07-credits.png` |
| U08 | Signal Chase (F2) | **Pass** | `3d-U08-signal-chase-minigame.png` |
| U09 | Snowpack Survey (F3) | **Pass** | `3d-U09-snowpack-minigame.png` |
| U10 | Toolbar: Add crossing, Info | **Pass** | `3d-U10-toolbar.png` |
| U11 | First-time hint banner | **Pass** | `3d-U11-hint-coach.png` |

## Saves and devices

| # | 2D behaviour | 3D | Shot |
|---|---|---|---|
| P01 | F5 / F9 round-trip restores budget, crossings, clock and the look of the world | **Pass (fixed in C65).** `WorldRenderer3D` follows the clock's season on every frame it changes without a `season_changed` (a restore); test `season_look_test.gd::test_a_load_puts_the_renderer_on_the_loaded_season` reproduces the probe | `3d-P01-save-load-round-trip.png` (state restored, look is whatever it was before the load) |
| P02 | Autosave on each season | **Pass** | `3d-P02-autosave.png` |
| L01 | Phone layout (compact bar, 44 pt targets) | **Pass** at 2400 x 1080, 420 dpi | `3d-L01-phone-layout.png` |

## The suite with 3D as the default

Scratch commit `467a5bc` on local branch `scratch/v22-default-3d` (not pushed, not landed) sets `WorldView.DEFAULT_RENDERER` to `3d`.

| Run | Scripts | Tests | Passing | Failing |
|---|---|---|---|---|
| Baseline, 2D default (`release/v0.3.0` at `42a3449`) | 62 | 1,035 | 1,035 | 0 |
| 3D default | 62 | 1,035 | 1,033 | **2** |

Both failures assert that the default is 2D, and say so in their names. Nothing else notices the change:

- `world_view_test.gd::test_renderer_defaults_to_2d` (2 asserts: `renderer_from_args` returns the default)
- `world_renderer_3d_test.gd::test_main_still_boots_in_2d_by_default` (the default boots 3D; `_renderer` is not null)

C63 changes both. Caveat: most tests that boot Main pick a renderer explicitly or do not depend on it (13 scripts boot Main; 4 set `renderer_override`), so a green run is weaker evidence than it looks. The parity walk above is the stronger signal.

## Frame time

| Device | 2D | 3D |
|---|---|---|
| **Mac desktop** (M4, 1600 x 900 window, vsync off, 120-frame samples). Quiet machine | Paused: 80.3 ms mean. Clock at 1x: 135.4 ms mean, p95 203 | Paused: **5.8 ms** mean. Clock at 1x: 30.0 ms mean, **median 7.5 ms**, p95 113, worst 329 |
| **Android emulator** `wc_phone` (API 35, arm64, ANGLE over the host GPU), Bow Valley at 1x, `PerfProbe` | **7.5 fps**, 133 ms mean, 4,528 draw calls, PSS 207 MB | **54 to 57 fps**, 17.4 to 18.5 ms mean, worst 27 to 56 ms, about 52 draw calls, PSS 198 to 201 MB |
| **iOS Simulator** | Not measured. Blocked (see below) | Not measured |

- Desktop files: `shots/V22/frametime-quiet-machine.txt` (the numbers above) and `frametime-2d.txt` / `frametime-3d.txt` (a later run taken while the Mac was under heavy load, load average above 15, so every figure is inflated; ignore it for comparison).
- With the clock running, 3D's median is 7.5 ms but p95 is 113 ms: the cost is the simulation tick (about 600 agents on 4,032 hexes, C49), which 2D carries too. It is not the renderer, but it is a stutter the player will feel at 1x. Not 3D-specific, but a 3D default does not fix it.
- Emulator numbers are not phone numbers (V21: the emulator shares the Mac's GPU and CPU). The 3D draw-call count has fallen from 171 (V21) to about 52 since then, by the Blender models in C57 to C59. Built from `release/v0.3.0` at `42a3449` with `tools/build_mobile.sh android`, launched with `--perf-log --renderer=<name>` through `user://launch-args`.
- **iOS:** still the blocker V21 recorded. Godot 4.6.3's simulator template has only an x86_64 slice and `simctl install` refuses it on iOS 26.5. Nothing in this item changes that.
- 3D on the phone also keeps V21's finding that the opening camera sits off-centre (the map's left edge at the screen's centre).

## Gaps, shortest list

1. **P01: re-apply the season look after a load or Continue.** Real defect. Call `set_season(sim.seasons.season, false)` (and refresh) in `Main._load_from`, or have the renderer read the clock when its world is rebuilt.
2. **Build ghost.** Make the chosen-tile tint stronger, and confirm the hover marker with a real pointer (B03).
3. **Segment hover and heat legibility.** Strengthen the violet highlight and the heat tint at 24 px and at wide framing (O01, O02).
4. **Crossing models read as separate pieces.** Join them, or add a gold underlay while the type is `overpass` (W03).
5. **Phone opening camera** (carried from V21).
6. Update the two default-renderer tests, and take the first real-device and iOS frame times, when C63 lands.

**Verdict, one line: 3D is at functional parity with 2D on 39 of the 40 checked behaviours (the exception is P01, a stale season look after a load); it is far ahead on frame time (about 55 fps against 7.5 fps on the emulator) and on look. Fix gap 1 and the legibility gaps 2 to 4 and it can replace 2D.**
