## Tests for the WorldView seam (ADR 0023 step 4) and its 2D implementation:
## the projection, picking and framing contract as pure functions, and the
## `--renderer=` launch option.
extends GutTest

## A grid comfortably larger than any sub-area (Bow Valley is 26 by 10).
const GRID_Q := 40
const GRID_R := 30
## A camera framing for the screen round trip: zoomed and panned off origin.
const CAMERA_ZOOM := Vector2(2.5, 2.5)
const CAMERA_POSITION := Vector2(311.0, 147.0)
const VIEWPORT_SIZE := Vector2(1280.0, 720.0)

func _grid() -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for r in GRID_R:
		for q in GRID_Q:
			coords.append(Vector2i(q, r))
	return coords

# The canvas transform a Camera2D at `position` and `zoom` gives a viewport of
# VIEWPORT_SIZE (anchor at the centre, Godot's default).
func _camera_canvas(position: Vector2, zoom: Vector2) -> Transform2D:
	return Transform2D(0.0, zoom, 0.0, VIEWPORT_SIZE * 0.5 - position * zoom)

# --- the contract: tile → point → tile across the grid ---

func test_tile_round_trips_through_world_pixels_across_the_grid() -> void:
	for c in _grid():
		assert_eq(WorldView2D.coord_at_px(WorldView2D.px_at_coord(c)), c, "round-trips %s" % c)

func test_tile_round_trips_through_a_framed_screen_across_the_grid() -> void:
	var canvas := _camera_canvas(CAMERA_POSITION, CAMERA_ZOOM)
	for c in _grid():
		var screen := canvas * WorldView2D.px_at_coord(c)
		assert_eq(WorldView2D.tile_under(screen, canvas), c, "round-trips on screen %s" % c)

func test_tile_to_world_is_the_projection_on_the_ground_plane() -> void:
	var view := WorldView2D.new()
	for c in [Vector2i(0, 0), Vector2i(13, 6), Vector2i(25, 9)]:
		var p := WorldView2D.px_at_coord(c)
		assert_eq(view.tile_to_world(c), Vector3(p.x, p.y, 0.0), "world position of %s" % c)

func test_screen_to_tile_without_a_camera_is_the_world_inverse() -> void:
	var view := WorldView2D.new()
	for c in [Vector2i(0, 0), Vector2i(13, 6), Vector2i(25, 9)]:
		assert_eq(view.screen_to_tile(WorldView2D.px_at_coord(c)), c)

func test_a_point_near_a_tile_centre_resolves_to_that_tile() -> void:
	var near := WorldView2D.px_at_coord(Vector2i(12, 5)) + Vector2(3.0, -2.0)
	assert_eq(WorldView2D.coord_at_px(near), Vector2i(12, 5))

## Pins the projection to known values. Round trips pass for any
## self-consistent pair, so they cannot catch the transform itself drifting —
## which is how the camera came to use a different one (2026-07-19).
func test_projection_has_the_expected_sheared_basis() -> void:
	var t := WorldView2D.TILE_PX
	assert_eq(WorldView2D.px_at_coord(Vector2i(0, 0)), Vector2.ZERO, "origin")
	assert_eq(WorldView2D.px_at_coord(Vector2i(1, 0)), Vector2(t, 0.0), "x is unsheared")
	var y_step := WorldView2D.px_at_coord(Vector2i(0, 1))
	assert_almost_eq(y_step.x, t * 0.5, 0.001, "y shears half a tile right")
	assert_almost_eq(y_step.y, t * 0.87, 0.001, "y drops 0.87 of a tile")

## The regression guard for the camera bug: framing the tutorial crossing must
## go through the projection. Naive `coord * TILE_PX` lands 72px off in x and
## ~19px off in y — enough to push the crossing site out of the opening frame.
func test_camera_focus_projection_differs_from_naive_multiplication() -> void:
	var c := Main.CAMERA_FOCUS_COORD
	var projected := WorldView2D.px_at_coord(c)
	var naive := Vector2(c.x * WorldView2D.TILE_PX, c.y * WorldView2D.TILE_PX)
	assert_almost_eq(projected.x, 384.0, 0.01, "projected x of the focus tile")
	assert_almost_eq(projected.y, 125.28, 0.01, "projected y of the focus tile")
	assert_gt(projected.distance_to(naive), 1.0,
			"naive multiplication is NOT the projection — do not use it for framing")

## Regression guard for build item C10: `window/stretch/mode = "canvas_items"`
## rescales real screen pixels to the configured viewport, with "keep" aspect
## adding a uniform scale plus a letterbox offset. A descale that drops the
## letterbox offset, or scales the wrong axis, fails a known tile here.
func test_tile_round_trips_through_a_stretched_screen() -> void:
	var stretch_mode: Variant = ProjectSettings.get_setting("display/window/stretch/mode")
	assert_eq(stretch_mode, "canvas_items", "this guard only matters while stretch is enabled")
	var width: Variant = ProjectSettings.get_setting("display/window/size/viewport_width")
	var height: Variant = ProjectSettings.get_setting("display/window/size/viewport_height")
	var content_size := Vector2(float(width), float(height))
	var window_size := Vector2(1920.0, 1080.0)   # a wider-than-content monitor
	var scale_x := window_size.x / content_size.x
	var scale_y := window_size.y / content_size.y
	var scale := scale_x if scale_x < scale_y else scale_y   # "keep" aspect: the smaller axis wins
	var letterbox := (window_size - content_size * scale) * 0.5
	var c := Vector2i(12, 5)
	var screen := WorldView2D.px_at_coord(c) * scale + letterbox
	var recovered := (screen - letterbox) / scale
	assert_eq(WorldView2D.coord_at_px(recovered), c, "round-trips through a stretched, letterboxed screen")

# --- framing ---

func test_tile_flat_to_flat_is_the_neighbour_spacing() -> void:
	var step := WorldView2D.px_at_coord(Vector2i(1, 0)) - WorldView2D.px_at_coord(Vector2i(0, 0))
	assert_almost_eq(step.length(), WorldView2D.TILE_FLAT_TO_FLAT_PX, 0.001,
			"a hex's width across flats is the distance between neighbouring centres")

func test_centre_px_is_the_projected_bounds_centre() -> void:
	var coords: Array = [Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 2)]
	var lo := Vector2(0.0, 0.0)
	var hi := Vector2(4.0 * WorldView2D.TILE_PX, 2.0 * WorldView2D.TILE_PX * 0.87)
	assert_almost_eq(WorldView2D.centre_px(coords), (lo + hi) / 2.0, Vector2(0.001, 0.001))

func test_centre_px_of_nothing_is_the_origin() -> void:
	assert_eq(WorldView2D.centre_px([]), Vector2.ZERO)

func test_frame_tiles_centres_the_sub_area_at_the_asked_tile_size() -> void:
	var camera := Camera2D.new()
	var view := WorldView2D.new(camera)
	var coords: Array = [Vector2i(0, 0), Vector2i(25, 0), Vector2i(0, 9), Vector2i(25, 9)]
	view.frame_tiles(coords, 20.0)
	assert_eq(camera.position, WorldView2D.centre_px(coords), "centred on the sub-area")
	assert_almost_eq(view.on_screen_tile_px(), 20.0, 0.0001, "a tile reads 20 px on screen")
	camera.free()

func test_frame_tiles_with_no_tiles_keeps_the_centre() -> void:
	var camera := Camera2D.new()
	camera.position = CAMERA_POSITION
	var view := WorldView2D.new(camera)
	view.frame_tiles([], 30.0)
	assert_eq(camera.position, CAMERA_POSITION, "centre unchanged")
	assert_almost_eq(view.on_screen_tile_px(), 30.0, 0.0001, "scale set")
	camera.free()

## Main's opening view: CAMERA_TILE_PX through frame_tile is the 2x zoom on the
## focus tile it always opened at, so the player sees no difference.
func test_opening_frame_matches_the_original_camera() -> void:
	var camera := Camera2D.new()
	var view := WorldView2D.new(camera)
	view.frame_tile(Main.CAMERA_FOCUS_COORD, Main.CAMERA_TILE_PX)
	assert_eq(camera.position, WorldView2D.px_at_coord(Main.CAMERA_FOCUS_COORD), "focus tile")
	assert_almost_eq(camera.zoom, Vector2(2.0, 2.0), Vector2(0.0001, 0.0001), "2x zoom")
	camera.free()

func test_capture_and_restore_framing_is_exact() -> void:
	var camera := Camera2D.new()
	camera.position = CAMERA_POSITION
	camera.zoom = CAMERA_ZOOM
	var view := WorldView2D.new(camera)
	var saved := view.capture_framing()
	view.frame_tiles([Vector2i(3, 3)], 14.0)
	view.restore_framing(saved)
	assert_eq(camera.position, CAMERA_POSITION, "position restored")
	assert_eq(camera.zoom, CAMERA_ZOOM, "zoom restored")
	camera.free()

func test_a_view_without_a_camera_frames_nothing_and_does_not_crash() -> void:
	var view := WorldView2D.new()
	view.frame_tiles([Vector2i(1, 1)], 40.0)
	view.restore_framing(view.capture_framing())
	assert_eq(view.on_screen_tile_px(), WorldView2D.TILE_FLAT_TO_FLAT_PX, "1:1 with no camera")

func test_the_2d_view_is_a_world_view() -> void:
	assert_true(WorldView2D.new() is WorldView)

# --- the --renderer= launch option ---

func test_renderer_defaults_to_2d() -> void:
	assert_eq(WorldView.renderer_from_args(PackedStringArray()), WorldView.RENDERER_2D)
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--skip-menu"])), WorldView.RENDERER_2D)

func test_renderer_reads_the_launch_option() -> void:
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer=3d"])), WorldView.RENDERER_3D)
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer=2d"])), WorldView.RENDERER_2D)
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer=3D"])), WorldView.RENDERER_3D,
			"case-insensitive")

func test_an_unknown_renderer_falls_back_to_the_default() -> void:
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer=vulkan"])), WorldView.DEFAULT_RENDERER)
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer="])), WorldView.DEFAULT_RENDERER)

func test_the_last_renderer_option_wins() -> void:
	assert_eq(WorldView.renderer_from_args(PackedStringArray(["--renderer=3d", "--renderer=2d"])),
			WorldView.RENDERER_2D)

# --- view intents from the InputRouter (C45) ---------------------------------

func test_a_2d_pan_moves_the_ground_with_the_finger() -> void:
	var camera := Camera2D.new()
	camera.position = CAMERA_POSITION
	camera.zoom = Vector2(2.0, 2.0)
	var view := WorldView2D.new(camera)
	view.pan_by(Vector2(40.0, -20.0))
	assert_eq(camera.position, CAMERA_POSITION - Vector2(20.0, -10.0),
			"40 screen px at 2x is 20 world px, opposite the drag")
	camera.free()

func test_a_2d_pinch_zooms_inside_the_touch_limits() -> void:
	var camera := Camera2D.new()
	var view := WorldView2D.new(camera)
	view.frame_tiles([], 24.0)
	view.zoom_by(2.0, Vector2.ZERO)
	assert_almost_eq(view.on_screen_tile_px(), 48.0, 1e-4)
	view.zoom_by(100.0, Vector2.ZERO)
	assert_almost_eq(view.on_screen_tile_px(), WorldView2D.TOUCH_TILE_PX_MAX, 1e-4)
	view.zoom_by(0.0001, Vector2.ZERO)
	assert_almost_eq(view.on_screen_tile_px(), WorldView2D.TOUCH_TILE_PX_MIN, 1e-4)
	camera.free()

func test_2d_has_no_rotation_or_tilt_and_a_cameraless_view_ignores_intents() -> void:
	var camera := Camera2D.new()
	camera.position = CAMERA_POSITION
	camera.zoom = CAMERA_ZOOM
	var view := WorldView2D.new(camera)
	view.rotate_by(1.0)
	view.tilt_by(30.0)
	assert_eq(camera.position, CAMERA_POSITION)
	assert_eq(camera.zoom, CAMERA_ZOOM)
	assert_eq(camera.rotation, 0.0)
	camera.free()
	var bare := WorldView2D.new()
	bare.pan_by(Vector2.ONE)
	bare.zoom_by(2.0, Vector2.ZERO)
	assert_eq(bare.on_screen_tile_px(), WorldView2D.TILE_FLAT_TO_FLAT_PX)

# --- segment-zoom thresholds through the seam (C56) ---

func test_the_2d_view_keeps_the_prd_thresholds() -> void:
	var view := WorldView2D.new()
	assert_eq(view.segment_zoom_activate_px(), float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX))
	assert_eq(view.segment_zoom_deactivate_px(), float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX))
