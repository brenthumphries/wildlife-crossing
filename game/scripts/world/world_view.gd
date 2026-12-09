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
