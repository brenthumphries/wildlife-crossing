---
title: "0025 — Real-Geography Maps and Their Data Licences"
date: 2026-12-08
status: accepted
---

## Context

The sub-area maps and the corridor world map are hand-authored. The product
owner wants every sub-area and the world map of the Yellowstone-to-Yukon
corridor derived from real elevation, land cover, rivers and roads, in line
with the north-star principle that ecological accuracy matters.

`game/data` is CC0 ([ADR 0017](0017-licensing.md)). Data under a share-alike
licence, such as OpenStreetMap's ODbL, would put terms on that directory that
CC0 cannot carry, so it cannot be used.

## Decision

Sub-area maps and the corridor world map are derived by a committed,
re-runnable pipeline: `tools/geo_fetch.py` downloads source data and
`tools/geo_build.py` turns it into the hex data in `game/data`. Anyone can
rerun it and get the same output.

- **Sources** are public-domain or attribution-only. Candidates are
  government elevation and land-cover datasets (for example USGS and Natural
  Resources Canada products) and Natural Earth. Their licences are **confirmed
  by item C48**, which records each in `THIRD-PARTY-NOTICES.md` from upstream
  text. A source whose licence is not confirmed is not used.
- **No OpenStreetMap or other share-alike data.**
- **Scale** follows [ADR 0023](0023-3d-presentation-layer.md): about 1 km per
  hex.
- **Scope.** All 12 sub-areas and the world map are rebuilt; only Bow Valley
  is playable. Indigenous place names, territories and narrative content stay
  behind the cultural-advisor review (roadmap Phase 5).

## Consequences

### Positive
- Maps are grounded in real terrain and can be regenerated if a rule changes.
- Every data source has a recorded licence, keeping `game/data` CC0.

### Negative / Trade-offs
- Excluding OSM means roads and rail come from government datasets, which may
  be coarser or patchier.
- Real terrain at 1 km per hex will not match the current hand-tuned Bow
  Valley, so its gameplay needs re-fitting (item C51).

### Neutral / Follow-on work
- Raw downloads are not committed unless their licence allows it; the fetch
  script is what is committed.
- Attribution-only sources need notices that ship with exported binaries.
