---
title: "Art Direction"
date: 2026-06-17
tags: [design, art]
status: active
---

## Purpose

This document defines the visual direction for Wildlife Crossing and the concrete
asset list needed to produce it: palette, tile dimensions, sprite specs for the
eight launch species and the three overpass biome variants, the connectivity
overlay/heatmap rendering spec (colorblind-safe), the locked sub-area
desaturation treatment, and seasonal terrain variants. Its acceptance bar is a
**per-asset list with dimensions and priority sufficient to commission or
generate placeholder-replacing art**.

Direction follows the PRD pillars: warm, naturalistic, low-poly 3D with a
player-controlled camera, in the Stardew Valley register, hopeful and cozy.
(Amended 2026-12-09, [ADR 0023](../../docs/adr/0023-3d-presentation-layer.md): the
first draft said "pixel-art, top-down 2D". Sections 3, 4 and 8 below describe that 2D
direction and are kept as the record; §11 is the working direction for the 3D view
and wins wherever they differ.) Biome vocabulary draws on
[[crown-of-continent-zone-map]]. The grid is **hexagonal**
([ADR 0002](../../docs/adr/0002-hex-grid-topology.md)); tile dimensions below are
the hex bounding box.

---

## 1. Visual pillars

- **Warm and naturalistic.** Earthy, slightly desaturated naturals; sunlight, not
  fluorescent. The landscape is the subject, never a backdrop.
- **Cozy, not stressful.** Soft edges, gentle contrast, no harsh reds except the
  single invalid-placement state. Even fragmentation reads as "a problem to
  solve," not danger.
- **Legible at a glance.** Habitat bands, lock state, and connectivity must read
  instantly and survive colorblind viewing.
- **Educational honesty.** Species and terrain are recognisable enough that a
  player learns true things about Y2Y ecology.

---

## 2. Palette

A warm naturalistic base with a single perceptually-uniform data axis
(orange→teal) reused across overlay and habitat bands so colour always means the
same thing.

### Base environment

| Role | Hex | Use |
|---|---|---|
| Canvas / sky-neutral | `#F3EAD8` | UI backdrop, parchment |
| Forest deep | `#2E4A36` | dense canopy |
| Forest mid | `#4C7A4A` | montane forest |
| Grassland | `#A8B560` | prairie / meadow |
| Alpine rock | `#8A8E97` | talus, exposed rock |
| Snow / glacier | `#E8EEF2` | snowfield, ice (blue tinge `#C9DBE6`) |
| Water deep | `#2B5A72` | deep lake |
| Water shallow | `#6FB3B8` | shore, river |
| Wetland | `#9CA84E` | marsh, sedge |
| Earth / ramp | `#7A5A3A` | overpass ramps, trails |

### Data axis (orange→teal, colorblind-safe)

Single sequential ramp used by the connectivity overlay and habitat bands.
Chosen to remain distinguishable under deuteranopia/protanopia (diverging
hue + monotonic lightness):

| Stop | Hex | Meaning |
|---|---|---|
| Fragmented | `#E08A3C` (warm orange) | low connectivity / Poor |
| — | `#D9A85C` | Fair |
| — | `#8FB07A` | Good |
| Connected | `#2E8B8B` (teal) | high connectivity / Excellent |

### UI accents

| Role | Hex |
|---|---|
| Confirm / positive | `#2E8B8B` |
| Invalid placement (only hard red) | `#C0492F` |
| Locked overlay tint | `#6B6E73` at reduced saturation |
| Gold (capstone, partnership badge) | `#D8A93C` |

---

## 3. Tile system

> **2D direction, superseded for the shipped game.** v0.3.0 draws 3D models built to the geometry in §11. The pixel measures below applied to the 2D renderer, which was removed.

- **Grid:** hexagonal, **pointy-top** (corrected 2026-12-09; the first draft said flat-top, the renderer never drew it that way, and ADR 0023 decision 5 fixes pointy-top). Internal coordinates axial `[q,r]`.
- **Tile size:** **32×32 px** bounding box at 1× (flat-to-flat width 32 px is the
  axis the segment-zoom threshold measures). Rendered at 1×/2×/3× via a global
  `CanvasItem` scale. (The scoped `game/CLAUDE.md` lists 16×16 as the square-tile
  default; hex bounding boxes use 32×32 so the hex interior matches the 16px
  detail density — noted below as a logged decision.)
- **Authoring:** Aseprite source in a sibling `_src/`, exported PNG sheets per
  biome theme ([[crown-of-continent-zone-map]] tile archetypes are the content
  brief).

> Decision logged: hex tiles are authored at a **32×32 bounding box** (not the
> 16×16 square default) so the inscribed hex carries roughly the same visual
> detail as a 16px square tile and the ≥16px / 12px zoom thresholds land on a
> readable on-screen size. The global render scale and the
> `SEGMENT_ZOOM_ACTIVATE_PX`/`DEACTIVATE_PX` constants are tuned against this
> box. If hex authoring proves heavy, a 24×24 box is the fallback.

### Terrain tile archetypes (priority)

Reuse the archetype set from [[crown-of-continent-zone-map]]: forest (dense west,
open east, larch-autumn), subalpine, krummholz, glacier/snowfield, alpine rock,
alpine meadow, lake (deep/shallow), river (straight/bend/confluence/bank),
wetland, prairie, and forest↔subalpine / forest↔prairie transitions. Plus the
human-footprint hazard/barrier tiles below (these create the crossing problem).

| Tile | Flags | Dimensions | Priority |
|---|---|---|---|
| Road (highway) | `is_hazardous` | 32×32 | P0 |
| River (as hazard crossing) | `is_hazardous` | 32×32 (+bend/confluence) | P0 |
| Fence line | `is_impassable` | 32×32 | P0 |
| Wall / building / urban | `is_impassable` | 32×32 ×3 variants | P1 |
| Core biomes (forest, grassland, alpine, wetland, water) | terrain | 32×32 each | P0 |
| Secondary biomes/transitions | terrain | 32×32 each | P2 |

---

## 4. Crossing sprites — overpass (three biome variants)

> **2D direction, superseded.** The crossings are Blender models now (§11, `assets/models/crossing_*.glb`). Pixel dimensions below no longer apply; the vegetation and biome intent does.

A **vegetated pixel-art overpass with earthen ramps and native plantings** in the
warm Stardew register, with **three variants keyed to surrounding biome**
([[wildlife-overpass-crossing]] resolved decision).

| Asset | Biome context | Plantings/feel | Dimensions | Priority |
|---|---|---|---|---|
| `overpass_forest` | forest | conifer saplings, ferns, mossy deck | 32×32 per spanned cell + ramp end-caps | P0 |
| `overpass_grassland` | grassland/prairie | fescue grass, low shrubs, warm tan | 32×32 per cell + ramp caps | P0 |
| `overpass_alpine` | alpine/subalpine | heather, scree edges, hardy wildflowers | 32×32 per cell + ramp caps | P0 |

Each variant needs: a **mid-span tile** (tileable across cells), two **ramp
end-caps** (entry/exit), and an **under-construction** state. The biome variant
is resolved at placement from the surrounding terrain (data-driven sprite key,
[ADR 0003](../../docs/adr/0003-crossing-tile-architecture.md)). Placeholder
sprites are acceptable through prototype (Phase 1).

**Crossing-success visual:** a brief, soft particle burst (leaves/light motes in
the data-axis teal) on the spanned tile when `animal_crossed` fires, with a small
"+N" counter when crossings coalesce within the 2-second window
([[audio-design]] coalescing). Gentle, never flashy — cozy pillar.

---

## 5. Species sprites (all eight)

> **Amended 2026-12-09 (ADR 0023 decision 1).** Animals are billboarded sprites rendered from low-poly Blender models (64 px cells, 8 facing directions, 6 idle and 6 walk frames), not hand-drawn pixel art, and are not top-down. The species list and the readable-at-zoom aim stand. The portraits used in the UI are unchanged.

Top-down pixel-art animals readable at gameplay zoom, each with an idle, a walk
cycle (the visible "animals behave" payoff), and a crossing animation. Sizes are
sprite footprints (not hitboxes); larger-bodied species read bigger.

| Species | sprite_set | Footprint (px) | Animations | Distinguishing read | Priority |
|---|---|---|---|---|---|
| Grizzly bear | `grizzly_bear` | 28×28 | idle, walk, cross | bulky brown, shoulder hump | P0 |
| Elk | `elk` | 26×30 | idle, walk, cross | tan body, antlers (bull) | P0 |
| Pronghorn | `pronghorn` | 22×24 | idle, walk(fast), cross | tan/white, black horns | P0 |
| Mountain caribou | `mountain_caribou` | 26×30 | idle, walk, cross | grey-brown, broad antlers | P0 |
| Wolverine | `wolverine` | 18×18 | idle, walk, cross | dark, low, pale stripe | P0 |
| Gray wolf | `gray_wolf` | 22×22 | idle, walk(pack), cross | grey, lean, long legs | P0 |
| Canada lynx | `canada_lynx` | 18×18 | idle, walk, cross | grey, ear tufts, big paws | P0 |
| Bighorn sheep | `bighorn_sheep` | 22×22 | idle, walk, cross | brown, curled horns (ram) | P0 |

Each species also needs: a **death frame/fade** (gentle, non-gory — the cozy
pillar; a soft fade-out, not blood) and a small **portrait** (64×64) for the
inspect panel and wiki. Seasonal coat variants for migratory/elevational species
are P2 (e.g. lynx paler in winter).

---

## 6. Connectivity overlay / heatmap rendering

- Soft-edged heatmap over terrain at **~40% opacity**, using the **orange→teal**
  data axis (§2). Rendered as a smooth field interpolating per-patch cached
  connectivity values (per-tile is a rendering interpolation only;
  [ADR 0004](../../docs/adr/0004-connectivity-patch-adjacency-graph.md)).
- The **three most fragmented segments in view** get a subtle slow pulse
  (opacity/limited bloom oscillation, ~1.5s period). No numeric labels on the
  overlay; numbers live in the hover tooltip ([[ui-ux-spec]] §5).
- **Colorblind safety:** the ramp is monotonic in lightness, so fragmentation
  also reads as light→dark independent of hue; verify against deuteranope/
  protanope/tritanope simulation before sign-off. A settings toggle can swap to a
  texture-pattern overlay (hatch density = fragmentation) as a non-colour
  fallback.

---

## 7. Locked sub-area treatment

Locked sub-areas ([[crossing-location-selection]] P0) are rendered:

- **Desaturated** to ~25% chroma and slightly darkened with the locked tint
  (`#6B6E73`), so they read clearly as "not yet" rather than "never."
- A **lock badge** (simple padlock glyph) centred on the sub-area at world zoom.
- **No ecological overlay** at all (locked areas show terrain only until
  unlocked — the map-fog rule). Zoom is blocked at the sub-area boundary with a
  soft edge vignette.
- On unlock (`sub_area_unlocked`), a brief **colour-bloom transition** restores
  full saturation — the visual reward beat paired with the unlock fanfare.

---

## 8. Seasonal terrain variants

> **Amended 2026-12-09.** In 3D the season is a lighting and shader grade (`SeasonLook`, `terrain_season.gdshader`), not per-tile art, as ADR 0023 anticipated. The table below states the intended looks.

Seasons visibly change the world ([[game-design-overview]] seasons). Required
seasonal variants (P1 unless noted):

| Terrain | Spring | Summer | Autumn | Winter |
|---|---|---|---|---|
| Forest (west larch) | green | green | gold (major moment) | bare/snow-dusted |
| Grassland/prairie | green | golden-tan | tan | snow patches |
| River | normal | normal | normal | **frozen (clears `is_hazardous`)** P0 |
| Wetland | flooded (spring melt) | reduced | reduced | frozen |
| Alpine meadow | wildflowers emerging | full bloom | fading | snow |
| River banks (flood) | **+1 tile hazard width (spring flood)** P0 | normal | normal | frozen |

Frozen-river and spring-flood variants are **P0** because they change
traversability and hazard extent (simulation, not just cosmetics). Others are P1
mood variants. A global seasonal colour-grade (warmer in autumn, cooler in
winter) is applied on top via shader to reduce per-tile variant count.

---

## 9. UI art

| Asset | Notes | Priority |
|---|---|---|
| HUD frames (budget, time, season ring, milestone) | parchment + earth palette | P0 |
| Habitat band swatches (4) | clay/sand/sage/teal per [[ui-ux-spec]] §8 | P0 |
| Relationship stage pips + partnership badge | grey-green→teal, gold badge | P0 |
| Placement preview states | green valid / red invalid | P0 |
| Lock badge, info icons, crossing-type icons | simple glyphs | P0 |
| Unlock colour-bloom + capstone celebration sequence | gold motes, Continental Connection | P1 |
| Entity/portrait frames | for nine entities + eight species | P1 |

---

## 10. Asset production summary (priority rollup)

- **P0 (Phase 1–2 playable):** core biome tiles, road/river/fence hazard tiles,
  three overpass biome variants (mid + ramp + construction), eight species
  (idle/walk/cross/death/portrait), connectivity heatmap shader, habitat band +
  stage UI swatches, placement-preview states, frozen-river & spring-flood
  variants, lock badge + desaturation.
- **P1:** seasonal mood variants, unlock colour-bloom + capstone sequence,
  entity/species portraits and frames, urban/building barrier variants.
- **P2:** secondary biome/transition tiles, seasonal species coat variants.

## 11. 3D assets (ADR 0023, C57)

The world is drawn in 3D ([ADR 0023](../../docs/adr/0023-3d-presentation-layer.md)); sections 3, 4 and 8 describe the superseded 2D pixel-art direction and are kept as the record (the 2D renderer was removed in v0.3.0). Environment assets are built in Blender **by script**, never by hand, so a palette or proportion change is one edit and a rerun.

**Style.** Low-poly, flat-shaded (faceted, no smoothing), no textures. Colour lives in per-face vertex colour from the section 2 palette, read by one rough, non-metallic material. Light is warm and from one side (the renderer's sun is warm white at about 50 degrees); shapes read by their facets, not by detail. Stardew register: chunky, friendly silhouettes (conifers are two stacked cones, rocks are six-sided boulders), nothing sharp or realistic.

**Palette.** Section 2 only: forest mid `#4C7A4A` ground and `#2E4A36` trees, grassland `#A8B560` with tan `#C9B872` tufts, alpine rock `#8A8E97` over a darker `#6E727B` ground with snow `#E8EEF2` caps, earth `#7A5A3A` skirts and ramps, moss `#7E9A52` for vegetated decks. A new colour needs a row in section 2 first. C58 added these derived 3D tones (all tints of the section 2 hues, lightened so flat ground reads under the renderer's sun): sage `#9BA37E` / `#7C8663` (sagebrush), sand `#CFC596` (sagebrush and dry ground), boreal ground `#3C5E40`, old-growth ground `#3E6244`, alpine ground `#7D818A`, river water `#4F96A6`, lake water `#3F7D98`, asphalt `#6B6C74`, road line `#E3B94F` (the flower yellow), gravel `#A39A88`, timber `#8A6A44`, rail steel `#8D8F96`, urban ground `#9A968C`, wall `#CDBFA3`, roof `#A9553A`.

**Geometry (ADR 0023 decision 5).** Pointy-top hex, **2.0 world units flat-to-flat**, origin at the **centre of the top surface**, skirt **1.0** below it, built in Blender at z = 0 for the top (Z-up; the glTF export makes it Y-up). Decoration stays inside the inner 78 % of the hex so it never crosses into a neighbour. The tile fills the full 2.0; the renderer places it at the tile centre plus the tile's elevation and does not scale it. Where a neighbour is lower the renderer draws an earth prism underneath to close the gap.

**Budgets** (per instance; a full sub-area is about 4,000 tiles drawn as a few MultiMeshes, so the sum is what a phone pays):

| Class | Triangles | Textures | Materials |
|---|---|---|---|
| Terrain tile | 250 max (aim 150) | none | 1 |
| Crossing mid-span tile | 250 max | none | 1 |
| Prop (fence post, sign) | 60 max | none | 1 |
| Whole sub-area on screen | about 300,000 | none | one per distinct asset |

C58 set (all 19 tile ids, two seeded variants for the 12 natural tiles, 32 files): 26 to 158 triangles each, forest 126 / 136, alpine 128. Measured on the desktop (M4) for Bow Valley fully dressed (4,032 tiles): 5.1 ms per frame and 126 draw calls close up, 3.9 ms and 65 draw calls for the whole sub-area. Phone figures: see the C58 notes. Pilot figures (C57, superseded): forest 230, grassland 156, alpine 132, forest overpass 196. **These are over the sub-area line on the real Bow Valley:** it has about 4,000 hexes, of which 1,700 are forest and 1,100 alpine, so the pilot assets come to roughly 0.6 million triangles. The frame time with them is not yet measured on a phone. A tile type that fills most of a sub-area (forest, alpine) should aim for the low end, and C58 should measure on the emulator before settling.

**Variants.** `tile_<tile_id>_v2.glb` is the second variant of a natural tile; the renderer picks per cell by a fixed hash of the coordinate. Rivers, lakes, fences, railway, road and overpass have one variant; urban has two (the second is the town cluster: a hall with a steeple ringed by houses).

**Joined pieces and crossings (C59).** Road, railway and fence have one model per rotation class of the six-edge mask, `tile_<id>_m<NN>` (NN is the smallest rotation of the mask; 12 classes for road and railway, 14 for fence); the renderer turns it about Y to join same-id neighbours (`TileOrientation`). A lone road or rail arm is drawn straight on; a fence ends in a post. Rivers still run east-west. Crossings come in three shapes per type and biome, `crossing_<type>_<biome>` (mid-span), `_end` (joined on -x, ramped or open on +x) and `_single`, for overpass, underpass and corridor over forest, grassland and alpine; a covered tile takes the biome family of its uncovered neighbours (its own tile is road or river). **Overpass bridges (2026-12-09, product owner's decision):** a span-piece overpass laid along the road buried the highway, so an overpass over a road tile now keeps its road model and adds `crossing_overpass_<biome>_bridge` turned across it: a planted deck 0.6 wide at the overpass height over the road, on earthen ramps that land on the shoulders, with no tile base (43 to 76 triangles). A span reads as a line of bridges with the road visible under and between them. The C65 gold span layer lies on the ground under the bridges. The `crossing_overpass_<biome>` span pieces are still used for an overpass over a tile that is not road. Props `prop_car`, `prop_truck`, `prop_train`, `prop_wagon` (60-triangle cap) stand on some straight road and rail tiles, chosen by coordinate hash.

**Naming.** `tile_<tile_id>.glb` for terrain (`<tile_id>` is the id in `tiles.json`), `crossing_<type>_<biome>.glb` for crossings (`crossing_overpass_forest.glb`), snake_case, one mesh and one node per file, node named like the file. Files go to `game/assets/models/`. The renderer finds a model by name and falls back to the plain prism when the file is missing.

**Source and regeneration.** The generator is `game/assets/source/blender/generate_assets.py`; `python3 tools/blender_export.py` regenerates every `.glb` (headless Blender, seeded, byte-identical on rerun), and `--check` fails if the committed files are stale. The `.glb` files are committed so CI and clones need no Blender.

**Seasons.** Per section 8, season is a global grade in the renderer, not a model variant.

## Related

- [[ui-ux-spec]] — where each asset appears and how it behaves
- [[audio-design]] — cues paired with the visual feedback here
- [[crown-of-continent-zone-map]] — biome/tile archetype content brief
- [[wildlife-overpass-crossing]] — overpass variant requirement
- [ADR 0002](../../docs/adr/0002-hex-grid-topology.md), [ADR 0003](../../docs/adr/0003-crossing-tile-architecture.md)
