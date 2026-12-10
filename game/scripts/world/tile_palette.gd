## The world's colour rules: base terrain fills, seasonal terrain, and the build, segment,
## hotspot and crossing marker colours. Renderer-neutral; WorldRenderer3D and
## WorldOverlays3D read them (they were WorldRenderer's until the 2D renderer was removed, C63).
class_name TilePalette
extends RefCounted

## Ghost-preview colors (build-review B4): a chosen-but-uncompleted span tile,
## a hovered tile the player could add, and a hovered tile that is not part
## of the segment / not coverable by the current crossing type. Distinct from
## the gold completed fill so an in-progress span never reads as an
## already-completed crossing.
const COLOR_BUILD_CHOSEN := Color(0.35, 0.75, 0.95, 0.85)
const COLOR_BUILD_HOVER_VALID := Color(0.35, 0.95, 0.45, 0.5)
const COLOR_BUILD_HOVER_INVALID := Color(0.95, 0.30, 0.30, 0.4)
## Segment-selection hover highlight (crossing-location-selection PRD rule 9):
## violet, so it reads apart from the orange/teal connectivity overlay, the
## blue/green/red build ghost, the gold completed fill and the orange hotspot ring.
const COLOR_SEGMENT_HOVER := Color(0.70, 0.40, 0.95, 0.65)
## A completed crossing's gold fill.
const COLOR_COMPLETED_CROSSING := Color(0.92, 0.80, 0.25)
## Corridor-study hotspot ring (roadmap Phase 3): orange, so it reads apart from
## the blue chosen ghost, the green/red hover and the gold completed fill.
const COLOR_HOTSPOT := Color(1.0, 0.55, 0.0, 0.95)
## Base terrain fills. A river and a road share the hazard red.
const COLOR_IMPASSABLE := Color(0.30, 0.30, 0.30)
const COLOR_HAZARD := Color(0.62, 0.20, 0.20)
const COLOR_FOREST := Color(0.20, 0.50, 0.22)
const COLOR_ALPINE := Color(0.60, 0.70, 0.82)
const COLOR_OTHER := Color(0.40, 0.40, 0.40)
## The railway (C51) is passable right-of-way, not a hazard: a muted plum, so
## it reads as a line through the valley apart from the hazard red, the spring
## flood brown and the impassable grey.
const COLOR_RAILWAY := Color("#6E5A80")
const RAILWAY_TILE_ID := "railway"
## Seasonal terrain (ADR 0022): a frozen river is pale ice, a flooded bank is
## brown floodwater — both distinct from the base river's hazard red and from
## the alpine blue-grey.
const COLOR_FROZEN_RIVER := Color(0.88, 0.95, 1.0)
const COLOR_FLOODED := Color(0.45, 0.36, 0.22)

## The fill for tile `c` of `world` this season: seasonal terrain first, so a
## frozen river and a flooded bank read apart from the base river.
static func tile_color(world: WorldData, c: Vector2i) -> Color:
	if world.is_impassable(c):
		return COLOR_IMPASSABLE
	if world.is_frozen(c):
		return COLOR_FROZEN_RIVER
	if world.is_flooded(c):
		return COLOR_FLOODED
	if world.is_hazardous(c):
		return COLOR_HAZARD
	if world.tile_at(c) == RAILWAY_TILE_ID:
		return COLOR_RAILWAY
	match world.biome_at(c):
		"forest":
			return COLOR_FOREST
		"alpine":
			return COLOR_ALPINE
		_:
			return COLOR_OTHER
