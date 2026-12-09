---
title: "Mobile metrics: V21 simulator and emulator verification"
date: 2026-12-09
tags: [sprint, v0.3.0, mobile]
status: active
---

# Mobile metrics (V21)

**Simulator and emulator numbers are not phone numbers.** The emulator draws through the
host's GPU (ANGLE over Vulkan on an Apple M4) and shares the Mac's CPU, so compare these
figures with each other, not with a handset. A real mid-range phone has not been measured.

Built from `release/v0.3.0` at `cdab8f2` plus V21's probe (below), with
`tools/build_mobile.sh` (debug export, `gl_compatibility`).

## Device profiles

| Platform | Profile | Result |
|---|---|---|
| Android | AVD `wc_phone`: Android 15 (API 35, google_apis arm64-v8a), 1080×2400 at 420 dpi (sw411dp), 2 GB RAM, 4 cores, landscape | Ran. Everything below is from this device. |
| iOS | `wc_ios` (iPhone 17 clone) and the stock iPad Pro 11-inch (M5), iOS 26.5 | **Did not run.** See *iOS*. |

## Android (`wc_phone`)

| Metric | 2D (default) | 3D (`--renderer=3d`) |
|---|---|---|
| Frame rate, Bow Valley tutorial at 1x | **7.5 fps** (38 frames per 5 s, mean 133 ms, worst 144–150 ms) | **45–51 fps** (mean 20–22 ms, worst 36–56 ms) |
| Draw calls per frame | **4,532** | 171 |
| Memory, total PSS after about a minute of play | 208–236 MB (RSS 304–331 MB) | 203 MB (RSS 299 MB) |
| Engine static memory (`Performance.MEMORY_STATIC`) | 62 MB | 68 MB |
| Memory after background and resume | 217 MB PSS | not measured |

| Metric | Value |
|---|---|
| Cold start, `am start -W` (process start to first frame of the activity) | 1.33–1.39 s (four runs) |
| Cold start, process start to the title's "Title screen ready" log line | 2.97–3.0 s (three runs) |
| Play pressed to "Tutorial loaded" (2D) | about 5 s |
| Debug APK (arm64-v8a only) | 35.9 MB (34.2 MiB); 95 MB uncompressed, of which `libgodot_android.so` is 75 MB |

How the numbers were taken:

- Frame rate and draw calls come from `PerfProbe`, a node that logs one `perf ...` line
  every 5 s when the game is launched with `--perf-log` (`game/scripts/systems/perf_probe.gd`).
  A debug Android build takes no launch args from `adb`, so `LaunchArgs`
  (`game/scripts/systems/launch_args.gd`) also reads `user://launch-args` on debug builds:
  `adb shell run-as com.wildlifecrossing.game sh -c 'echo "--perf-log --renderer=3d" > /data/data/com.wildlifecrossing.game/files/launch-args'`.
- `adb shell dumpsys gfxinfo` reports 0 frames for a Godot surface, and
  `dumpsys SurfaceFlinger --latency` returned a frame about every 1.5 s whatever the game was
  doing (it tracked the polling interval). Neither is usable; use the probe.
- Memory is `dumpsys meminfo com.wildlifecrossing.game`.
- The 2D figure is not an emulator artefact. The same probe on the Mac desktop, in a window,
  gave 7.5 fps and 4,534 draw calls for the same scene. See *Findings*.

## The scripted walk (Android)

Driven with `adb shell input tap | swipe` and `am start`. Shots are in
`docs/plan/sprint/shots/V21/android/`.

| Step | How | Result |
|---|---|---|
| Title | cold launch | `01-title.png`: Continue, Play, Credits, text size, Quit. Landscape, no letterbox. |
| Start Bow Valley | tap Play | `02-play-2d.png`: tutorial loads; hint toasts show. Camera starts off-centre (see Findings). |
| Pan | `input swipe` 1,000 px | `04-pan.png`: the map moves with the finger. Works. |
| Long-press inspect | `input swipe x y x y 1000` | No visible inspect label on the world map or on a road. **Not confirmed** (see Findings). |
| World map, fly-in | Add crossing, then tap Central Canadian Rockies | `05-world-map.png`, `06-segment-view.png`: corridor relief, fly-in and the segment view with its roads all render. Works. |
| Pinch | **not scriptable** | `adb input` has no second finger, and the emulator's multitouch device needs `adb root`, which the sprint's rules refuse. Pinch is covered by C45's synthetic-touch tests only. |
| Place a crossing | Menu, Tutorial crossing, tap tiles | `07-menu.png`, `08-build-mode.png`: the menu and build bar work and Cancel works. **No tile was selected** by my taps ("0 tile(s) selected"), so a placed crossing was not confirmed. |
| Advance a season | 4x | Not reached. A season is 90 days; the clock moved from D1 to D7 in about 6 minutes at 1x to 4x on the emulator (it was fighting an Xcode build for part of that). Day changes were observed; the season change was not. |
| Background and resume | HOME, then relaunch | `10-resumed-after-home.png`: same session back. `files/saves/lifecycle.json` was written on HOME (C47). After `force-stop`, `11-cold-start-continue.png` shows Continue enabled. Works. |
| 3D | launch-args `--renderer=3d` | `13-3d-play.png`: Blender hex terrain, forest, river, road, railway, village. 45–51 fps. |

## iOS

**Blocked, as C44 found. Nothing in this item changes that.** `tools/build_mobile.sh ios`
exports the Xcode project, and `xcodebuild` builds a 108 MB simulator `.app` (x86_64, the only
simulator slice in Godot 4.6.3's template, GH-102149). `xcrun simctl install` then fails on
iOS 26.5: "Failed to find matching arch". So the title, the play loop and the iOS frame time and
memory were **not observed**, on an iPhone or an iPad. Options, for the product owner (also in
the notes): wait for a Godot template with an arm64 simulator slice, or build for a physical
device with a Team ID after the sprint.

## Findings

1. **The 2D renderer is the performance problem on mobile.** 7.5 fps and 4,500 draw calls per
   frame on the Bow Valley tutorial, on the emulator and on the Mac. The 3D renderer does the
   same scene in 171 draw calls at 45–51 fps. Per-hex drawing in `_draw` is the likely cause.
   Not fixed: it is a renderer rewrite, and Q14 decides whether 3D becomes the default.
2. **The opening camera is off-centre on a phone.** The map's left edge sits at the screen's
   centre, so half the playfield is off to the right, behind the hint toasts (also noted
   in C46). In build mode a swipe does not pan, so the highway cannot be reached without
   leaving build mode first.
3. **Hint text is desktop wording on touch:** "Click Add crossing, or press M", "Press Enter to
   confirm".
4. **The Exit map button is clipped at the bottom edge** of the 20:9 phone in the world map
   (`05-world-map.png`).
5. **Long-press inspect** produced nothing visible on the Android emulator on the world map or
   on a road. It may be the `adb` swipe (a press with no motion events), so this is unproven
   either way. It needs a hands-on check or a synthetic-touch run on the device.
6. **Taps in the first second after a screen change can be dropped** (Menu, after Exit map,
   needed a second tap). Probably the scene was still loading at 7.5 fps.
