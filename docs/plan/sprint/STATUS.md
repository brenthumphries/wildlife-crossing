---
title: v0.3.0 sprint status
date: 2026-12-09
tags: [sprint, status]
status: active
---

# v0.3.0 sprint status

Day 2 of 9. Written by tools/sprint.py at 2026-12-09T21:09-06:00. 28 done, 1 open.

| Item | Track | Tier | Status | PR | Note |
|---|---|---|---|---|---|
| D11 Record the v0.3.0 decisions: accept ADR 0023, add ADRs for mobile and the real-geography map | docs | 1 | done | #152 |  |
| C44 Add iOS and Android export presets and a local mobile build script | mobile | 1 | done | #153 |  |
| C48 Fetch the real-geography sources for the Y2Y corridor and record their licences | map | 1 | done | #154 |  |
| C52 Introduce the world-view seam in 2D (ADR 0023 step 4) | 3d | 1 | done | #155 |  |
| C49 Derive every sub-area's hex map and elevation from the real data | map | 1 | done | #156 |  |
| C53 Build the 3D renderer, orbit camera and ray picking behind a launch flag | 3d | 1 | done | #157 |  |
| C45 Add the touch input layer: tap, long-press, drag and pinch, with a path for every hover fact | mobile | 1 | done | #158 |  |
| C54 Raise the 3D terrain by elevation: skirts, picking on slopes, framing | 3d | 1 | done | #159 |  |
| C51 Re-fit Bow Valley's gameplay to its real geography | map | 1 | done | #160 |  |
| C57 Blender pilot: asset rules, export pipeline, three terrain tiles and the forest overpass | art | 2 | done | #161 |  |
| C46 Fit the HUD and panels to phone screens: safe areas, landscape lock, 44 pt targets, on-screen shortcuts | mobile | 1 | done | #167 |  |
| C47 Save on app pause and background, and resume exactly | mobile | 1 | done | #162 |  |
| C55 Port the connectivity overlay, build preview, segment hover and hotspot rings to 3D | 3d | 2 | done | #168 |  |
| C56 Port world select and segment zoom to 3D with re-tuned thresholds | 3d | 2 | done | #169 |  |
| C58 Model the full terrain set: all 18 tile types | art | 2 | done | #163 |  |
| C59 Model the crossings, roads, railway, fences and props | art | 2 | done | #164 |  |
| C50 Build the corridor-scale world map from real terrain | map | 2 | done | #170 |  |
| V21 Verify on the iOS Simulator and an Android emulator: boot, play loop, frame time, memory | mobile | 1 | done | #171 |  |
| C62 Make the app icons and splash for all six platforms in Blender | art | 2 | done | #165 |  |
| C60 Make the eight species as low-poly models rendered to billboard sprite sheets | art | 3 | done | #172 |  |
| C61 Add lighting and the seasonal grade | art | 3 | done | #173 |  |
| V22 Check the 3D view for parity with 2D and record the result | 3d | 2 | done | #175 |  |
| C64 Phone play fixes: opening camera framing, panning in build mode, touch wording in hints | mobile | 2 | done | #176 |  |
| C65 3D polish before the default: season look after a load, and the four legibility gaps V22 found | 3d | 2 | done | #178 |  |
| Q14 Cut decision: what ships in v0.3.0 and whether 3D becomes the default | release | 1 | done | #180 |  |
| C63 Make 3D the default renderer and remove the 2D renderer | 3d | 3 | done | #181 |  |
| V23 Release regression: full suite, six exports, desktop smoke boots, simulator and emulator runs | release | 1 | done | #182 |  |
| D12 Write the v0.3.0 release notes and amend the docs ADR 0023 names | release | 1 | done | #183 |  |
| B10 Open the release-candidate pull request into main and write the review brief | release | 1 | open |  |  |

Decisions: 3d_default = yes.
