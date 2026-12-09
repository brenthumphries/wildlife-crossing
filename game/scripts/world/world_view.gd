## The one seam between the hex simulation and whatever draws it (ADR 0023):
## where a tile sits in the world, which tile is under a screen point, and how
## a sub-area is framed. Callers hold a WorldView and never a projection.
@abstract
class_name WorldView
extends RefCounted

## The launch option that picks the renderer, as a user argument after `--`
## (`godot -- --renderer=3d`). Read once, by Main, through `renderer_from_args`.
const RENDERER_ARG_PREFIX := "--renderer="
const RENDERER_2D := "2d"
const RENDERER_3D := "3d"
const DEFAULT_RENDERER := RENDERER_2D
const RENDERERS: Array[String] = [RENDERER_2D, RENDERER_3D]
## Row layout shared by both projections, for `fit_tile_px` (in tiles).
const FIT_ROW_SHEAR := 0.5
const FIT_ROW_STEP := 0.866

## The world-space position of the centre of tile `c`. A 2D view answers on
## the z = 0 plane; a 3D view answers on the tile's top surface.
@abstract func tile_to_world(c: Vector2i) -> Vector3

## The tile under `screen_position`, given in viewport pixels (what
## `get_viewport().get_mouse_position()` and GUI events report).
@abstract func screen_to_tile(screen_position: Vector2) -> Vector2i

## Frame the tiles `coords` (a sub-area) so that a tile reads as
## `on_screen_tile_px` pixels flat-to-flat at the centre of the view. An empty
## `coords` keeps the current centre and only sets the scale.
@abstract func frame_tiles(coords: Array, on_screen_tile_px: float) -> void

## How large a tile reads on screen right now, flat-to-flat in viewport
## pixels, at the centre of the view. The measure the segment-zoom thresholds
## use (ADR 0002, ADR 0021); a perspective view takes it at its focus point.
@abstract func on_screen_tile_px() -> float

## An opaque snapshot of the current framing, for `restore_framing`.
@abstract func capture_framing() -> Dictionary

## Put back a framing taken with `capture_framing`, exactly.
@abstract func restore_framing(framing: Dictionary) -> void

# --- view intents from the InputRouter (C45) ----------------------------------
# A view that cannot do one of these (2D has no rotation or tilt) leaves it a no-op.

## Move the view so the ground under the pointer follows a drag of
## `screen_delta` viewport pixels.
func pan_by(_screen_delta: Vector2) -> void:
	pass

## Zoom by `factor` (> 1 brings the ground closer) about `screen_centre`.
func zoom_by(_factor: float, _screen_centre: Vector2) -> void:
	pass

## Turn the view about the vertical axis by `radians`.
func rotate_by(_radians: float) -> void:
	pass

## Tilt the view for a vertical two-finger drag of `screen_dy` pixels.
func tilt_by(_screen_dy: float) -> void:
	pass

# --- segment-zoom thresholds (ADR 0021, ADR 0023 "Zoom thresholds") ----------
# Both are on-screen tile sizes, read against `on_screen_tile_px()`. A view
# whose tile size varies across the screen re-tunes them for its own projection.

## The tile size, in viewport pixels at the view's focus, at which world
## select enters segment mode.
func segment_zoom_activate_px() -> float:
	return float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX)

## The tile size below which segment mode is left again. Lower than the
## activate value, so the band between them is the PRD's hysteresis.
func segment_zoom_deactivate_px() -> float:
	return float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)

## Frame the tiles `coords` so their bounding box is centred on `visible_rect` (viewport pixels:
## the viewport less the safe-area insets) at `on_screen_tile_px`. `viewport_size` is the whole
## viewport, whose centre the camera looks at. The default ignores the rect and centres on the viewport.
func frame_tiles_in(coords: Array, on_screen_tile_px: float, _visible_rect: Rect2,
		_viewport_size: Vector2) -> void:
	frame_tiles(coords, on_screen_tile_px)

## The tile size (flat-to-flat px) at which `coords` just fills `size` pixels. Both projections
## lay rows about sqrt(3)/2 of a tile apart and half a tile sheared, so one measure serves both.
func fit_tile_px(coords: Array, size: Vector2) -> float:
	if coords.is_empty() or size.x <= 0.0 or size.y <= 0.0:
		return INF
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c: Vector2i in coords:
		var p := Vector2(c.x + c.y * FIT_ROW_SHEAR, c.y * FIT_ROW_STEP)
		lo = lo.min(p)
		hi = hi.max(p)
	var extent := hi - lo + Vector2.ONE   # a tile's own width and (about) height on each side
	return minf(size.x / extent.x, size.y / extent.y)

## Frame the play area `coords` in the visible rect: centred on it, as large as fits but never
## outside `min_tile_px`..`max_tile_px`, so a small screen shows a readable middle rather than a
## speck and a big one does not blow the map up.
func frame_play_area(coords: Array, visible_rect: Rect2, viewport_size: Vector2,
		min_tile_px: float, max_tile_px: float) -> void:
	var px := clampf(fit_tile_px(coords, visible_rect.size), min_tile_px, max_tile_px)
	frame_tiles_in(coords, px, visible_rect, viewport_size)

## Frame a single tile at `on_screen_tile_px`.
func frame_tile(c: Vector2i, on_screen_tile_px: float) -> void:
	frame_tiles([c], on_screen_tile_px)

## The renderer named by `--renderer=<name>` in `user_args`, or
## DEFAULT_RENDERER when the option is absent or names no known renderer.
## The last occurrence wins. Pure, so the launch contract is in the suite.
static func renderer_from_args(user_args: PackedStringArray) -> String:
	var choice := DEFAULT_RENDERER
	for arg in user_args:
		if arg.begins_with(RENDERER_ARG_PREFIX):
			var value := arg.substr(RENDERER_ARG_PREFIX.length()).to_lower()
			choice = value if RENDERERS.has(value) else DEFAULT_RENDERER
	return choice
