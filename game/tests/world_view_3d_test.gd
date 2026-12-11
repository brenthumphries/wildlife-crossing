## Tests for WorldView3D: the 3D hex geometry, ray picking resolved to axial
## coordinates, and framing through the seam (ADR 0023 step 5, C53).
extends GutTest

const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
const VIEWPORT_SIZE := Vector2i(1280, 720)

func _grid() -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for q in range(-6, 30):
		for r in range(-4, 22):
			coords.append(Vector2i(q, r))
	return coords

## A rig drawing into a fixed-size SubViewport, so screen maths is exact.
func _rig_in_viewport() -> CameraRig3D:
	var vp := SubViewport.new()
	vp.size = VIEWPORT_SIZE
	vp.own_world_3d = true
	add_child_autofree(vp)
	var rig := CameraRig3D.new()
	vp.add_child(rig)
	return rig

# --- geometry ----------------------------------------------------------------

func test_tile_centre_round_trips_across_the_grid() -> void:
	for c in _grid():
		assert_eq(WorldView3D.coord_at_ground(WorldView3D.tile_centre(c)), c, str(c))

func test_tile_centres_sit_on_the_ground_plane() -> void:
	assert_eq(WorldView3D.tile_centre(Vector2i(7, 3)).y, 0.0)

func test_every_neighbour_is_one_flat_to_flat_away() -> void:
	var centre := WorldView3D.tile_centre(Vector2i(4, 4))
	for n in HexGrid.neighbors(Vector2i(4, 4)):
		assert_almost_eq(centre.distance_to(WorldView3D.tile_centre(n)), HEX, 1e-4, str(n))

func test_rows_are_pointy_top_root_three_over_two_apart() -> void:
	var a := WorldView3D.tile_centre(Vector2i(0, 0))
	var b := WorldView3D.tile_centre(Vector2i(0, 1))
	assert_almost_eq(b.z - a.z, HEX * sqrt(3.0) / 2.0, 1e-5)
	assert_almost_eq(b.x - a.x, HEX * 0.5, 1e-5)

func test_points_inside_a_hex_resolve_to_it_up_to_its_corners() -> void:
	# 95% of the way to each corner of a pointy-top hex is still inside it,
	# which naive rounding of q and r gets wrong near the slanted edges.
	var c := Vector2i(5, 3)
	var centre := WorldView3D.tile_centre(c)
	var radius := HEX / sqrt(3.0)
	for k in 6:
		var angle := deg_to_rad(30.0 + 60.0 * k)
		var p := centre + Vector3(cos(angle), 0.0, sin(angle)) * radius * 0.95
		assert_eq(WorldView3D.coord_at_ground(p), c, "corner %d" % k)

func test_points_just_past_a_flat_side_resolve_to_the_neighbour() -> void:
	var c := Vector2i(5, 3)
	var p := WorldView3D.tile_centre(c) + Vector3(HEX * 0.51, 0.0, 0.0)
	assert_eq(WorldView3D.coord_at_ground(p), c + Vector2i(1, 0))

# --- ray picking (pure) ------------------------------------------------------

func test_a_ray_from_above_lands_on_the_tile_below() -> void:
	var c := Vector2i(12, 7)
	var target := WorldView3D.tile_centre(c)
	var origin := target + Vector3(-9.0, 30.0, 14.0)
	assert_eq(WorldView3D.tile_under_ray(origin, (target - origin).normalized(), Vector2i(-1, -1)), c)

func test_ray_ground_point_is_on_the_plane_and_on_the_ray() -> void:
	var origin := Vector3(3.0, 10.0, -2.0)
	var dir := Vector3(0.3, -0.8, 0.5).normalized()
	var p := WorldView3D.ray_ground_point(origin, dir)
	assert_almost_eq(p.y, 0.0, 1e-5)
	assert_almost_eq((p - origin).normalized().dot(dir), 1.0, 1e-5)

func test_a_level_or_rising_ray_returns_the_fallback() -> void:
	var fallback := Vector2i(3, 3)
	var origin := Vector3(0.0, 10.0, 0.0)
	assert_eq(WorldView3D.tile_under_ray(origin, Vector3(1, 0, 0), fallback), fallback, "level")
	assert_eq(WorldView3D.tile_under_ray(origin, Vector3(0, 1, 0), fallback), fallback, "rising")
	assert_eq(WorldView3D.tile_under_ray(Vector3(0, -1, 0), Vector3(0, -1, 0), fallback), fallback,
			"from below the ground")

# --- framing maths -----------------------------------------------------------

func test_tile_px_and_distance_are_inverse() -> void:
	for px in [4.0, 12.0, 16.0, 48.0, 120.0]:
		var d := WorldView3D.distance_for_tile_px(px, 900.0, SimulationConstants.CAMERA_FOV_DEG)
		assert_almost_eq(WorldView3D.tile_px_at_distance(d, 900.0, SimulationConstants.CAMERA_FOV_DEG),
				px, 1e-3)

func test_a_closer_camera_shows_a_bigger_tile() -> void:
	var fov := SimulationConstants.CAMERA_FOV_DEG
	assert_gt(WorldView3D.tile_px_at_distance(10.0, 900.0, fov),
			WorldView3D.tile_px_at_distance(20.0, 900.0, fov))

func test_ground_bounds_span_the_tile_centres() -> void:
	var coords := [Vector2i(0, 0), Vector2i(4, 0), Vector2i(0, 2)]
	var b := WorldView3D.ground_bounds(coords)
	assert_almost_eq(b.position.x, 0.0, 1e-5)
	assert_almost_eq(b.end.x, HEX * 4.0, 1e-5)
	assert_almost_eq(b.end.y, HEX * sqrt(3.0), 1e-4)
	assert_eq(WorldView3D.ground_bounds([]), Rect2())

# --- the seam ----------------------------------------------------------------

func test_the_3d_view_is_a_world_view() -> void:
	assert_true(WorldView3D.new() is WorldView)

func test_a_view_without_a_rig_frames_nothing_and_does_not_crash() -> void:
	var view := WorldView3D.new()
	view.frame_tiles([Vector2i(1, 1)], 48.0)
	view.restore_framing({})
	assert_eq(view.capture_framing(), {})
	assert_eq(view.screen_to_tile(Vector2(10, 10)), Vector2i.ZERO)
	assert_gt(view.on_screen_tile_px(), 0.0)

func test_frame_tiles_centres_the_tiles_at_the_asked_size() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	var coords := [Vector2i(2, 2), Vector2i(10, 2), Vector2i(2, 8), Vector2i(10, 8)]
	view.frame_tiles(coords, 48.0)
	var centre := WorldView3D.ground_bounds(coords).get_center()
	assert_almost_eq(rig.pivot.x, centre.x, 1e-4)
	assert_almost_eq(rig.pivot.z, centre.y, 1e-4)
	assert_almost_eq(view.on_screen_tile_px(), 48.0, 1e-3)

func test_frame_tiles_with_no_tiles_keeps_the_centre() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tile(Vector2i(6, 4), 48.0)
	var pivot := rig.pivot
	view.frame_tiles([], 30.0)
	assert_eq(rig.pivot, pivot)
	assert_almost_eq(view.on_screen_tile_px(), 30.0, 1e-3)

func test_framing_outside_the_zoom_limits_is_clamped() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tiles([], 0.5)
	assert_eq(rig.distance, SimulationConstants.CAMERA_DISTANCE_MAX)
	view.frame_tiles([], 5000.0)
	assert_eq(rig.distance, SimulationConstants.CAMERA_DISTANCE_MIN)

func test_capture_and_restore_framing_is_exact() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tile(Vector2i(6, 4), 40.0)
	rig.set_yaw(0.7)
	rig.set_pitch(61.0)
	var saved := view.capture_framing()
	var camera_at := rig.camera.global_transform
	view.frame_tile(Vector2i(20, 15), 12.0)
	rig.set_yaw(-1.2)
	rig.set_pitch(40.0)
	view.restore_framing(saved)
	assert_eq(view.capture_framing(), saved)
	assert_true(rig.camera.global_transform.is_equal_approx(camera_at), "camera back where it was")

## The seam end to end: a tile drawn at a screen point is the tile picked
## there, under rotation and at every tilt the limits allow.
func test_screen_to_tile_picks_the_tile_drawn_there_at_any_yaw_and_tilt() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	var c := SimulationConstants
	view.frame_tile(Vector2i(10, 10), 40.0)
	var probes := [Vector2i(10, 10), Vector2i(13, 9), Vector2i(7, 12), Vector2i(11, 7)]
	for pitch in [c.CAMERA_PITCH_MIN_DEG, c.CAMERA_PITCH_DEFAULT_DEG, c.CAMERA_PITCH_MAX_DEG]:
		for yaw in [0.0, 0.9, -2.4]:
			rig.set_pitch(pitch)
			rig.set_yaw(yaw)
			for t: Vector2i in probes:
				var screen := rig.camera.unproject_position(view.tile_to_world(t))
				assert_eq(view.screen_to_tile(screen), t, "tile %s pitch %s yaw %s" % [t, pitch, yaw])

func test_the_screen_centre_picks_the_pivot_tile() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tile(Vector2i(9, 5), 48.0)
	assert_eq(view.screen_to_tile(Vector2(VIEWPORT_SIZE) * 0.5), Vector2i(9, 5))

func test_bound_to_keeps_the_pivot_over_the_sub_area() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.bound_to([Vector2i(0, 0), Vector2i(10, 0), Vector2i(0, 6)])
	rig.set_pivot(Vector3(-500.0, 0.0, 900.0))
	var b := WorldView3D.ground_bounds([Vector2i(0, 0), Vector2i(10, 0), Vector2i(0, 6)]) \
			.grow(SimulationConstants.CAMERA_PIVOT_MARGIN)
	assert_almost_eq(rig.pivot.x, b.position.x, 1e-4)
	assert_almost_eq(rig.pivot.z, b.end.y, 1e-4)

# --- the segment-zoom measure at the focus (C56, ADR 0023 "Zoom thresholds") ---

## The tile at the pivot, projected: its flat-to-flat width across the screen.
func _projected_focus_tile_px(rig: CameraRig3D) -> float:
	var right := rig.camera.global_basis.x
	right.y = 0.0
	right = right.normalized() * HEX * 0.5
	return rig.camera.unproject_position(rig.pivot - right).distance_to(
			rig.camera.unproject_position(rig.pivot + right))

func test_the_tile_size_is_the_projected_tile_at_the_focus_at_any_tilt_and_turn() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tile(Vector2i(8, 6), 20.0)
	for pitch: float in [SimulationConstants.CAMERA_PITCH_MIN_DEG, SimulationConstants.CAMERA_PITCH_DEFAULT_DEG,
			SimulationConstants.CAMERA_PITCH_MAX_DEG]:
		for yaw: float in [0.0, 0.9, -2.3]:
			rig.set_pitch(pitch)
			rig.set_yaw(yaw)
			assert_almost_eq(view.on_screen_tile_px(), _projected_focus_tile_px(rig), 0.05,
					"pitch %.0f yaw %.1f" % [pitch, yaw])

func test_a_camera_lifted_by_terrain_is_measured_and_framed_at_its_true_distance() -> void:
	var rig := _rig_in_viewport()
	var heights := TerrainHeights.new()
	var view := WorldView3D.new(rig, heights)
	rig.set_pitch(SimulationConstants.CAMERA_PITCH_MIN_DEG)
	var boom := WorldView3D.distance_for_tile_px(20.0, VIEWPORT_SIZE.y, SimulationConstants.CAMERA_FOV_DEG)
	# A ridge behind the focus, under where the camera would hang, taller than the camera.
	var behind := boom * cos(deg_to_rad(SimulationConstants.CAMERA_PITCH_MIN_DEG))
	var ridge_height := boom * sin(deg_to_rad(SimulationConstants.CAMERA_PITCH_MIN_DEG)) + 12.0
	# Broad enough that the shortened boom still hangs over it.
	for dq in range(-12, 13):
		for dz in range(-15, 6):
			heights.set_top(WorldView3D.coord_at_ground(Vector3(dq * HEX, 0.0, behind + dz * HEX)), ridge_height)
	view.frame_tiles([Vector2i.ZERO], 20.0)
	assert_gt(view.focus_distance(), rig.distance + 0.01, "precondition: the ridge lifted the camera")
	assert_almost_eq(view.on_screen_tile_px(), _projected_focus_tile_px(rig), 0.05,
			"the measure follows the lifted camera")
	assert_almost_eq(view.on_screen_tile_px(), 20.0, 0.5, "and framing still lands on the size asked for")

func test_the_3d_view_uses_its_retuned_thresholds() -> void:
	var view := WorldView3D.new()
	assert_eq(view.segment_zoom_activate_px(), float(SimulationConstants.SEGMENT_ZOOM_3D_ACTIVATE_PX))
	assert_eq(view.segment_zoom_deactivate_px(), float(SimulationConstants.SEGMENT_ZOOM_3D_DEACTIVATE_PX))
	assert_gt(view.segment_zoom_activate_px(), view.segment_zoom_deactivate_px(), "a hysteresis band")
	assert_true(WorldView3D.distance_for_tile_px(view.segment_zoom_deactivate_px(), 720.0,
			SimulationConstants.CAMERA_FOV_DEG) < SimulationConstants.CAMERA_DISTANCE_MAX,
			"the boom can zoom out past the deactivate size on a 720 px screen")
