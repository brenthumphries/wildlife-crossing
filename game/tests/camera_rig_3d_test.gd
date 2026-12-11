## Tests for CameraRig3D: the orbit camera's named limits as pure functions,
## the gesture maths, and its mouse, trackpad and touch input (C53).
extends GutTest

const C := preload("res://scripts/systems/simulation_constants.gd")
const VIEWPORT_SIZE := Vector2i(1280, 720)

func _rig_in_viewport() -> CameraRig3D:
	var vp := SubViewport.new()
	vp.size = VIEWPORT_SIZE
	vp.own_world_3d = true
	add_child_autofree(vp)
	var rig := CameraRig3D.new()
	vp.add_child(rig)
	return rig

func _touch(index: int, at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = pressed
	return e

func _drag(index: int, at: Vector2) -> InputEventScreenDrag:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = at
	return e

func _button(index: MouseButton, pressed: bool, at := Vector2(640, 360)) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = index
	e.pressed = pressed
	e.position = at
	return e

func _motion(relative: Vector2, at := Vector2(640, 360)) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.relative = relative
	e.position = at
	return e

# --- limits ------------------------------------------------------------------

func test_the_limits_are_ordered() -> void:
	assert_lt(C.CAMERA_PITCH_MIN_DEG, C.CAMERA_PITCH_DEFAULT_DEG)
	assert_lt(C.CAMERA_PITCH_DEFAULT_DEG, C.CAMERA_PITCH_MAX_DEG)
	assert_lt(C.CAMERA_PITCH_MAX_DEG, 90.0, "short of straight down, where look_at has no up")
	assert_lt(C.CAMERA_DISTANCE_MIN, C.CAMERA_DISTANCE_MAX)
	assert_gt(C.CAMERA_DISTANCE_MIN, C.HEX_SKIRT, "never inside a prism")

func test_the_shallowest_tilt_never_shows_the_horizon() -> void:
	assert_gt(CameraRig3D.top_edge_below_horizon_deg(C.CAMERA_PITCH_MIN_DEG), 0.0)

func test_every_screen_corner_ray_reaches_the_ground_at_the_shallowest_tilt() -> void:
	var rig := _rig_in_viewport()
	rig.set_pitch(C.CAMERA_PITCH_MIN_DEG)
	rig.set_distance(C.CAMERA_DISTANCE_MAX)
	for corner in [Vector2(0, 0), Vector2(VIEWPORT_SIZE.x, 0), Vector2(0, VIEWPORT_SIZE.y),
			Vector2(VIEWPORT_SIZE)]:
		assert_true(WorldView3D.ray_reaches_ground(rig.camera.project_ray_origin(corner),
				rig.camera.project_ray_normal(corner)), str(corner))

func test_pitch_is_clamped_to_the_named_limits() -> void:
	assert_eq(CameraRig3D.clamp_pitch(0.0), C.CAMERA_PITCH_MIN_DEG)
	assert_eq(CameraRig3D.clamp_pitch(90.0), C.CAMERA_PITCH_MAX_DEG)
	assert_eq(CameraRig3D.clamp_pitch(50.0), 50.0)

func test_distance_is_clamped_to_the_named_limits() -> void:
	assert_eq(CameraRig3D.clamp_distance(0.0), C.CAMERA_DISTANCE_MIN)
	assert_eq(CameraRig3D.clamp_distance(1e6), C.CAMERA_DISTANCE_MAX)
	assert_eq(CameraRig3D.clamp_distance(40.0), 40.0)

func test_the_pivot_is_kept_over_the_area_plus_margin_and_on_the_ground() -> void:
	var area := Rect2(0.0, 0.0, 100.0, 50.0)
	var m := C.CAMERA_PIVOT_MARGIN
	assert_eq(CameraRig3D.clamp_pivot(Vector3(-50.0, 3.0, 500.0), area), Vector3(-m, 0.0, 50.0 + m))
	assert_eq(CameraRig3D.clamp_pivot(Vector3(20.0, 0.0, 20.0), area), Vector3(20.0, 0.0, 20.0))

func test_an_empty_area_leaves_the_pivot_free() -> void:
	assert_eq(CameraRig3D.clamp_pivot(Vector3(-900.0, 2.0, 900.0), Rect2()), Vector3(-900.0, 0.0, 900.0))

func test_the_rig_never_leaves_its_limits_through_setters() -> void:
	var rig := _rig_in_viewport()
	rig.set_bounds(Rect2(0.0, 0.0, 10.0, 10.0))
	rig.set_pitch(-30.0)
	rig.set_distance(-5.0)
	rig.set_pivot(Vector3(1e4, 0.0, -1e4))
	rig.zoom_notches(100.0)
	assert_eq(rig.pitch_deg, C.CAMERA_PITCH_MIN_DEG)
	assert_eq(rig.distance, C.CAMERA_DISTANCE_MIN)
	assert_eq(rig.pivot, Vector3(10.0 + C.CAMERA_PIVOT_MARGIN, 0.0, -C.CAMERA_PIVOT_MARGIN))
	rig.zoom_notches(-100.0)
	assert_eq(rig.distance, C.CAMERA_DISTANCE_MAX)

func test_yaw_wraps_instead_of_growing() -> void:
	var rig := _rig_in_viewport()
	rig.set_yaw(TAU * 3.0 + 0.5)
	assert_almost_eq(rig.yaw, 0.5, 1e-5)

# --- boom and pan maths ------------------------------------------------------

func test_the_boom_is_as_long_as_the_distance_and_as_steep_as_the_pitch() -> void:
	var offset := CameraRig3D.boom_offset(1.1, 50.0, 30.0)
	assert_almost_eq(offset.length(), 30.0, 1e-4)
	assert_almost_eq(rad_to_deg(asin(offset.y / offset.length())), 50.0, 1e-3)

func test_at_yaw_zero_the_camera_sits_south_and_looks_north() -> void:
	var offset := CameraRig3D.boom_offset(0.0, 45.0, 10.0)
	assert_almost_eq(offset.x, 0.0, 1e-5)
	assert_gt(offset.z, 0.0)

func test_the_camera_looks_at_the_pivot() -> void:
	var rig := _rig_in_viewport()
	rig.set_pivot(Vector3(12.0, 0.0, 7.0))
	var forward := -rig.camera.global_transform.basis.z
	var to_pivot := (rig.pivot - rig.camera.global_position).normalized()
	assert_almost_eq(forward.dot(to_pivot), 1.0, 1e-4)

func test_dragging_right_moves_the_pivot_left_at_yaw_zero() -> void:
	var d := CameraRig3D.drag_pan_delta(Vector2(100, 0), 0.0, 90.0, 20.0, 720.0)
	assert_lt(d.x, 0.0)
	assert_almost_eq(d.z, 0.0, 1e-5)

func test_dragging_down_moves_the_pivot_away_from_the_camera() -> void:
	var d := CameraRig3D.drag_pan_delta(Vector2(0, 100), 0.0, 60.0, 20.0, 720.0)
	assert_lt(d.z, 0.0, "north, away from a camera on the south side")

func test_a_drag_follows_the_rotation() -> void:
	var d := CameraRig3D.drag_pan_delta(Vector2(100, 0), PI * 0.5, 90.0, 20.0, 720.0)
	assert_almost_eq(d.x, 0.0, 1e-4)
	assert_gt(d.z, 0.0)

func test_a_top_down_drag_moves_the_ground_one_for_one_with_the_pointer() -> void:
	var px := 100.0
	var d := CameraRig3D.drag_pan_delta(Vector2(px, 0), 0.0, 90.0, 20.0, 720.0)
	assert_almost_eq(absf(d.x), px * CameraRig3D.ground_units_per_px(20.0, 720.0), 1e-4)

func test_a_tilted_drag_is_stretched_by_the_foreshortening() -> void:
	var flat := CameraRig3D.drag_pan_delta(Vector2(0, 100), 0.0, 90.0, 20.0, 720.0)
	var tilted := CameraRig3D.drag_pan_delta(Vector2(0, 100), 0.0, 30.0, 20.0, 720.0)
	assert_almost_eq(tilted.length() / flat.length(), 2.0, 1e-3)

func test_edge_scroll_directions() -> void:
	var size := Vector2(1000, 600)
	var m := C.CAMERA_EDGE_SCROLL_MARGIN_PX
	assert_eq(CameraRig3D.edge_scroll_direction(Vector2(500, 300), size, m), Vector2.ZERO, "middle")
	assert_eq(CameraRig3D.edge_scroll_direction(Vector2(2, 300), size, m), Vector2(-1, 0), "left")
	assert_eq(CameraRig3D.edge_scroll_direction(Vector2(999, 599), size, m), Vector2(1, 1), "bottom right")
	assert_eq(CameraRig3D.edge_scroll_direction(Vector2(500, 1), size, m), Vector2(0, -1), "top")
	assert_eq(CameraRig3D.edge_scroll_direction(Vector2(-5, 300), size, m), Vector2.ZERO, "outside")

func test_two_finger_pinch_twist_and_drag() -> void:
	var a := Vector2(400, 300)
	var b := Vector2(600, 300)
	var pinch := CameraRig3D.two_finger_delta(a, b, a - Vector2(100, 0), b + Vector2(100, 0))
	assert_almost_eq(float(pinch["scale"]), 2.0, 1e-5, "spread doubles")
	assert_almost_eq(float(pinch["twist"]), 0.0, 1e-5)
	assert_eq(pinch["mid_delta"], Vector2.ZERO)
	var twist := CameraRig3D.two_finger_delta(a, b, Vector2(500, 200), Vector2(500, 400))
	assert_almost_eq(float(twist["twist"]), PI * 0.5, 1e-5, "a quarter turn clockwise")
	assert_almost_eq(float(twist["scale"]), 1.0, 1e-5)
	var drag := CameraRig3D.two_finger_delta(a, b, a + Vector2(0, 40), b + Vector2(0, 40))
	assert_eq(drag["mid_delta"], Vector2(0, 40))
	assert_almost_eq(float(drag["scale"]), 1.0, 1e-5)

func test_two_fingers_on_one_spot_do_not_divide_by_zero() -> void:
	var g := CameraRig3D.two_finger_delta(Vector2.ONE, Vector2.ONE, Vector2.ONE, Vector2(5, 5))
	assert_eq(float(g["scale"]), 1.0)

# --- input -------------------------------------------------------------------

func test_the_wheel_zooms_in_and_out() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(50.0)
	rig._unhandled_input(_button(MOUSE_BUTTON_WHEEL_UP, true))
	assert_almost_eq(rig.distance, 50.0 / C.CAMERA_ZOOM_STEP, 1e-4)
	rig._unhandled_input(_button(MOUSE_BUTTON_WHEEL_DOWN, true))
	assert_almost_eq(rig.distance, 50.0, 1e-4)

func test_a_trackpad_pinch_zooms() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(50.0)
	var e := InputEventMagnifyGesture.new()
	e.factor = C.CAMERA_ZOOM_STEP
	rig._unhandled_input(e)
	assert_almost_eq(rig.distance, 50.0 / C.CAMERA_ZOOM_STEP, 1e-3)

func test_a_trackpad_two_finger_scroll_zooms() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(50.0)
	var e := InputEventPanGesture.new()
	e.delta = Vector2(0, -4)
	rig._unhandled_input(e)
	assert_lt(rig.distance, 50.0, "scrolling up zooms in, as the wheel does")

func test_a_left_drag_pans_only_past_the_threshold() -> void:
	var rig := _rig_in_viewport()
	rig.set_pivot(Vector3(10.0, 0.0, 10.0))
	var start := Vector2(640, 360)
	rig._unhandled_input(_button(MOUSE_BUTTON_LEFT, true, start))
	rig._unhandled_input(_motion(Vector2(2, 0), start + Vector2(2, 0)))
	assert_eq(rig.pivot, Vector3(10.0, 0.0, 10.0), "a click's wobble is not a pan")
	rig._unhandled_input(_motion(Vector2(30, 0), start + Vector2(32, 0)))
	assert_lt(rig.pivot.x, 10.0)
	rig._unhandled_input(_button(MOUSE_BUTTON_LEFT, false, start + Vector2(32, 0)))
	var after := rig.pivot
	rig._unhandled_input(_motion(Vector2(30, 0), start))
	assert_eq(rig.pivot, after, "released")

func test_a_right_drag_rotates_and_a_middle_drag_tilts() -> void:
	var rig := _rig_in_viewport()
	rig._unhandled_input(_button(MOUSE_BUTTON_RIGHT, true))
	rig._unhandled_input(_motion(Vector2(100, 0)))
	assert_almost_eq(rig.yaw, -deg_to_rad(100.0 * C.CAMERA_DRAG_ROTATE_DEG_PER_PX), 1e-5)
	rig._unhandled_input(_button(MOUSE_BUTTON_RIGHT, false))
	rig.set_pitch(50.0)
	rig._unhandled_input(_button(MOUSE_BUTTON_MIDDLE, true))
	rig._unhandled_input(_motion(Vector2(0, 20)))
	assert_almost_eq(rig.pitch_deg, 50.0 + 20.0 * C.CAMERA_DRAG_TILT_DEG_PER_PX, 1e-4)

# Touch reaches the rig through InputRouter and the WorldView seam (C45). The
# view is held here: a signal connection does not keep a RefCounted alive.
var _view: WorldView3D

func _routed(rig: CameraRig3D) -> InputRouter:
	var router := InputRouter.new(false)
	var view := WorldView3D.new(rig)
	_view = view
	router.panned.connect(view.pan_by)
	router.zoomed.connect(view.zoom_by)
	router.rotated.connect(view.rotate_by)
	router.tilted.connect(view.tilt_by)
	return router

func test_one_finger_pans() -> void:
	var rig := _rig_in_viewport()
	rig.set_pivot(Vector3(10.0, 0.0, 10.0))
	var router := _routed(rig)
	router.feed(_touch(0, Vector2(600, 300), true), 0)
	router.feed(_drag(0, Vector2(700, 300)), 16)
	assert_lt(rig.pivot.x, 10.0)

func test_two_fingers_pinch_to_zoom() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(60.0)
	var router := _routed(rig)
	router.feed(_touch(0, Vector2(500, 360), true), 0)
	router.feed(_touch(1, Vector2(700, 360), true), 0)
	router.feed(_drag(1, Vector2(900, 360)), 16)   # spread 200 -> 400
	assert_almost_eq(rig.distance, 30.0, 1e-3)

func test_two_fingers_twist_to_rotate() -> void:
	var rig := _rig_in_viewport()
	var router := _routed(rig)
	router.feed(_touch(0, Vector2(600, 360), true), 0)
	router.feed(_touch(1, Vector2(700, 360), true), 0)
	router.feed(_drag(1, Vector2(600, 460)), 16)   # a quarter turn about finger 0
	assert_almost_eq(rig.yaw, PI * 0.5, 1e-4)

func test_two_fingers_dragged_down_together_tilt() -> void:
	var rig := _rig_in_viewport()
	rig.set_pitch(50.0)
	var router := _routed(rig)
	router.feed(_touch(0, Vector2(500, 300), true), 0)
	router.feed(_touch(1, Vector2(700, 300), true), 0)
	router.feed(_drag(0, Vector2(500, 340)), 16)
	router.feed(_drag(1, Vector2(700, 340)), 32)
	assert_gt(rig.pitch_deg, 50.0)

func test_the_rig_itself_ignores_touch() -> void:
	var rig := _rig_in_viewport()
	rig.set_pivot(Vector3(10.0, 0.0, 10.0))
	rig._unhandled_input(_touch(0, Vector2(600, 300), true))
	rig._unhandled_input(_drag(0, Vector2(700, 300)))
	assert_eq(rig.pivot, Vector3(10.0, 0.0, 10.0), "the router owns touch; no double pan")

func test_emulated_mouse_events_from_touch_are_ignored() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(50.0)
	var e := _button(MOUSE_BUTTON_WHEEL_UP, true)
	e.device = InputEvent.DEVICE_ID_EMULATION
	rig._unhandled_input(e)
	assert_eq(rig.distance, 50.0)

func test_disabled_input_does_nothing() -> void:
	var rig := _rig_in_viewport()
	rig.set_distance(50.0)
	rig.input_enabled = false
	rig._unhandled_input(_button(MOUSE_BUTTON_WHEEL_UP, true))
	assert_eq(rig.distance, 50.0)
