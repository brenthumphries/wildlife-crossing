---
title: "Release regression: v0.3.0 release candidate (V23)"
date: 2026-12-09
tags: [sprint, v0.3.0, release]
status: active
---

# Release regression (V23)

Candidate: `origin/release/v0.3.0` at `145a1a0` (after C63), fresh clone in `~/wildlife-sprint/rc/`,
Godot 4.6.3 on an Apple M4 Mac. Nothing was changed in the clone (the macOS preset was edited
for one export and restored).

## Summary

| Area | Result |
|---|---|
| GUT (headless) | **Pass.** 62 scripts, 1,024 tests, 1,024 passing. 62 `*_test.gd` files on disk, so none was dropped. |
| Tools tests | **Pass.** 294 OK. |
| Data validation | **Pass.** Covered by the GUT data tests, and `check_pck_contents.py` found all 22 data files in each pack. |
| Six exports | **Pass, with a caveat on iOS.** Five build and package. iOS exports and compiles but cannot be installed (see below). |
| Desktop smoke boots | **Pass** on macOS here. Linux and Windows pass in CI (last run). |
| Mobile boot | **Android pass.** **iOS did not boot** (known, C44/V21). |
| v0.1.0 and v0.2.0 saves | **Both load and the game runs on. Crossings and populations are dropped** (see below). Not what the v0.2.0 notes promise. |

## Exports

| Preset | Result | Evidence |
|---|---|---|
| Linux x86_64 | Built, 71 MB binary + 11.8 MB pck | `check_pck_contents.py`: OK, 473 files, 22 data files, no `addons/gut` or `tests` |
| Linux arm64 | Built, 65 MB + pck | same check OK |
| Windows x86_64 | Built, 105 MB exe + pck | same check OK |
| macOS | Built, 78 MB `.dmg`, containing `Wildlife Crossing.app` | **Only with signing and notarisation switched off for the run.** The committed preset signs and notarises, which needs the release Mac's identity and an Apple ID (`signing-runbook.md`). Without them Godot refuses ("Neither Apple ID name nor App Store Connect issuer ID name specified"). That is the expected state for a local run, not a regression. A signed build is the product owner's step. |
| Android (debug APK) | Built by `tools/build_mobile.sh android`, installed and launched | below |
| iOS (Simulator) | Xcode project exports; `xcodebuild` reports **BUILD SUCCEEDED** | `simctl install` fails: "Failed to find matching arch". Godot 4.6.3's simulator template has x86_64 only (GH-102149). Unchanged since C44. |

## Smoke boots

| Binary | Result |
|---|---|
| macOS app (from the `.dmg`), `tools/smoke_boot.sh` 30 s | **Pass.** "Title screen ready", then (`--skip-menu`) "Tutorial loaded", both exit 124 as designed. |
| Linux x86_64 | Not runnable on this Mac. CI job "Export desktop builds" runs `smoke_boot.sh` on it: **success** on the last release-branch run (PR #181, `sprint/C63-3d-default`, 2026-12-10). |
| Windows | CI job "Smoke-test the Windows binary": **success**, same run. |
| Linux arm64 | Not boot-tested anywhere (not in CI, not runnable here). Pack contents verified only. |

The same run also passed "GUT tests", "Tool tests", "DCO" and "Export Android debug APK".

## Mobile

**Android** (AVD `wc_phone`, API 35, landscape 2400x1080), debug APK from the RC clone, fresh `pm clear`.
Shots in `docs/plan/sprint/shots/V23/`.

| Step | Result |
|---|---|
| Cold launch | Title (`android-title.png`). Continue disabled on a clean install. |
| Play | Tutorial loads **in 3D with no launch flag** (C63): `android-play.png`. Log: "Tutorial loaded. Tap Menu, then Tutorial crossing...". Terrain, forest, river, roads, railway, animals render. |
| Pan | Swipe moves the camera (`android-pan.png`). |
| Add crossing / world map | Corridor map with open and locked sub-areas and the touch hint (`android-worldmap.png`). |
| Menu | Opens (`android-menu.png`). |
| Background, resume | HOME writes `files/saves/lifecycle.json`; the session returns (`android-resumed.png`). |
| Cold start after `force-stop` | Continue is **enabled** (`android-continue.png`). |
| Errors | No `SCRIPT ERROR`, `FATAL` or crash in logcat. |

Not repeated (V21 covers them, none changed since): pinch, long-press inspect, a placed crossing, a season
change, fps. A fps figure for 3D as the default was not re-measured; V21's 45 to 51 fps stands.

**iOS**: did not run. See Exports.

## Old saves

Real saves were written by the real old builds: `git archive` of the `v0.1.0` and `v0.2.0` tags, a crossing built
on the tutorial span, then the build's own quick-save (`tools/regress_gen_old_save.gd`). Each was loaded into the
RC's `Main` with `_load_from` (`tools/regress_load_save.gd`), run for 120 frames and re-saved.

| Save | Loads | Result |
|---|---|---|
| v0.1.0 | Yes, no error | Budget **$0** (as v0.2.0's notes say). Clock restored. **Crossing dropped.** |
| v0.2.0 | Yes, no error | Budget $100,000 restored. Clock restored. **Crossing dropped.** |

Both runs log `Saved crossing x_s7_trans_canada_bow_a no longer forms a valid span — skipped` and skip the
three saved patches (`Saved patch '7:forest_complex:0,0' does not exist in this world`). C51 re-fitted Bow Valley to
real geography, so the old coordinates mean nothing. This was predicted in C51's notes. It means a player who
Continues an old game keeps the budget, but loses the crossings they paid for (the money is not refunded) and
the saved populations. **Not small:** a fix needs a decision (refund, or re-place the crossing on the nearest new
site), so it is not attempted here. It belongs in the release notes' *Known issues* and replaces the v0.2.0
promise that old saves "load": they load, and the game runs, but the world is new.
`save_version` is still 1 and the migration chain is empty.

## Findings for the release notes (D12)

1. **Old saves lose crossings and populations** (above). Budget refund question for the product owner.
2. **iOS builds compile but were not run.** Already item 1 in `cut.md`.
3. **The title and exports still say v0.2.0.** `game/project.godot` `config/version` and seven version fields in
   `game/export_presets.cfg` (Windows file/product version, macOS short/long, Android `version/name`, iOS short/long).
   D12's prompt covers only `project.godot`; the presets need the same bump, and Android's `version/code` too if
   it has to rise for a store. Not changed here.
4. **Android's Back button appears to quit the app** from the world map (no lifecycle save was written after it, and
   the title came back on relaunch; inferred, not watched). Phone polish, not a v0.3.0 blocker.
5. **Linux arm64 has never been booted.**
6. The macOS release export needs the product owner's signing setup (unchanged).
