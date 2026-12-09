---
title: "0024 — Mobile Platforms Through Godot Export"
date: 2026-12-08
status: accepted
---

## Context

The design proposal of 2026-12-07 found that Godot 4.6 exports to iOS and
Android, and that the project already sets the mobile renderer and ETC2/ASTC
texture compression in `project.godot`. The product owner wants the game on
phones and tablets alongside macOS, Windows and Linux. The question is whether
that needs a different engine or only more of the one in use.

## Decision

Ship mobile through Godot's own export. Add iOS and Android export presets, a
touch input layer and a phone layout. There is no engine migration. The
simulation holds no input or layout state, so the change is confined to the
view and input layers.

For v0.3.0, verification is on the iOS Simulator and an Android emulator.
App Store and Google Play distribution (TestFlight, signing, store listings)
follow v0.3.0.

## Consequences

### Positive
- No engine change and no rewrite; the 688-test simulation suite carries over.
- Desktop and mobile share one codebase and one export pipeline.

### Negative / Trade-offs
- iOS builds need macOS and Xcode, so they can only be produced on the Mac.
- Hover, which the UI uses for tooltips and previews, does not exist on touch.
  It is replaced by tap and long-press, which changes several interactions.
- Simulators and emulators do not measure real-device performance or thermal
  behaviour. That risk is accepted until a physical device is tried.

### Neutral / Follow-on work
- Store signing, provisioning and distribution are decided after v0.3.0
  ([ADR 0018](0018-code-signing-and-notarization.md) covers desktop only).
- Export presets must keep `exclude_filter="addons/gut/*,tests/*"`
  ([ADR 0017](0017-licensing.md)).
- Related: [ADR 0023](0023-3d-presentation-layer.md) (the `gl_compatibility`
  renderer applies on mobile too).
