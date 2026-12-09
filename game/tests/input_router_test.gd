## Tests for InputRouter: gesture classification by time and distance, pinch
## maths, the intents synthetic touch and mouse events produce, no double-firing
## under either emulation setting, and Main acting on them in both renderers (C45).
extends GutTest

const MAIN_SCENE := preload("res://scenes/Main.tscn")
const SLOP := InputRouter.TOUCH_SLOP_PX
const LONG := InputRouter.LONG_PRESS_MS

var _r: InputRouter
var _log: Array = []

func before_each() -> void:
	_r = InputRouter.new(false)
	_log = []
	_r.selected.connect(func(p: Vector2, t: bool) -> void: _log.append(["select", p, t]))
	_r.inspected.connect(func(p: Vector2, t: bool) -> void: _log.append(["inspect", p, t]))
	_r.panned.connect(func(d: Vector2) -> void: _log.append(["pan", d]))
	_r.zoomed.connect(func(f: float, c: Vector2) -> void: _log.append(["zoom", f, c]))
	_r.rotated.connect(func(a: float) -> void: _log.append(["rotate", a]))
	_r.tilted.connect(func(dy: float) -> void: _log.append(["tilt", dy]))
	_r.cancelled.connect(func() -> void: _log.append(["cancel"]))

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

func _click(at: Vector2, pressed: bool, emulated := false) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	if emulated:
		e.device = InputEvent.DEVICE_ID_EMULATION
	return e

func _motion(at: Vector2, emulated := false) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = at
	if emulated:
		e.device = InputEvent.DEVICE_ID_EMULATION
	return e

func _kinds() -> Array:
	var out: Array = []
	for entry: Array in _log:
		out.append(entry[0])
	return out

# --- classification (pure) ---------------------------------------------------

func test_a_short_still_press_is_a_tap() -> void:
	assert_eq(InputRouter.classify_press(0, 0.0), InputRouter.Gesture.TAP)
	assert_eq(InputRouter.classify_press(LONG - 1, SLOP - 0.1), InputRouter.Gesture.TAP)

func test_a_still_press_held_long_enough_is_a_long_press() -> void:
	assert_eq(InputRouter.classify_press(LONG, 0.0), InputRouter.Gesture.LONG_PRESS)
	assert_eq(InputRouter.classify_press(LONG * 4, SLOP - 0.1), InputRouter.Gesture.LONG_PRESS)

func test_travel_past_the_slop_is_a_drag_however_long() -> void:
	assert_eq(InputRouter.classify_press(10, SLOP), InputRouter.Gesture.DRAG)
	assert_eq(InputRouter.classify_press(LONG * 2, SLOP * 3.0), InputRouter.Gesture.DRAG)

func test_the_mouse_uses_the_cameras_tighter_threshold() -> void:
	var mouse_slop := InputRouter.MOUSE_CLICK_SLOP_PX
	assert_eq(mouse_slop, SimulationConstants.CAMERA_DRAG_THRESHOLD_PX)
	assert_lt(mouse_slop, SLOP, "a finger jitters more than a mouse")
	assert_eq(InputRouter.classify_press(0, mouse_slop, mouse_slop), InputRouter.Gesture.DRAG)

func test_the_thresholds_are_sane() -> void:
	assert_gt(InputRouter.LONG_PRESS_MS, InputRouter.TWO_FINGER_TAP_MAX_MS)
	assert_between(InputRouter.LONG_PRESS_MS, 300, 1000)

func test_pinch_scale_twist_and_midpoint() -> void:
	var a := Vector2(400, 300)
	var b := Vector2(600, 300)
	var spread := InputRouter.two_finger_delta(a, b, a - Vector2(100, 0), b + Vector2(100, 0))
	assert_almost_eq(float(spread["scale"]), 2.0, 1e-6, "spread 200 -> 400")
	var closed := InputRouter.two_finger_delta(a, b, a + Vector2(50, 0), b - Vector2(50, 0))
	assert_almost_eq(float(closed["scale"]), 0.5, 1e-6, "closed 200 -> 100")
	var twist := InputRouter.two_finger_delta(a, b, Vector2(500, 200), Vector2(500, 400))
	assert_almost_eq(float(twist["twist"]), PI * 0.5, 1e-6)
	var both := InputRouter.two_finger_delta(a, b, a + Vector2(0, 40), b + Vector2(0, 40))
	assert_eq(both["mid_delta"], Vector2(0, 40))
	var same := InputRouter.two_finger_delta(Vector2.ONE, Vector2.ONE, Vector2.ONE, Vector2(5, 5))
	assert_eq(float(same["scale"]), 1.0, "fingers on one spot do not divide by zero")

# --- touch -------------------------------------------------------------------

func test_a_tap_selects_where_the_finger_lifts() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	_r.feed(_drag(0, Vector2(104, 100)), 40)
	_r.feed(_touch(0, Vector2(104, 100), false), 120)
	assert_eq(_log, [["select", Vector2(104, 100), true]])

func test_holding_still_long_presses_while_the_finger_is_down() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 1000)
	_r.tick(1000 + LONG - 1)
	assert_eq(_log.size(), 0, "not yet")
	_r.tick(1000 + LONG)
	assert_eq(_log, [["inspect", Vector2(100, 100), true]])
	assert_eq(_r.last_inspect_position, Vector2(100, 100))
	_r.feed(_touch(0, Vector2(100, 100), false), 2000)
	assert_eq(_log.size(), 1, "lifting after a long-press selects nothing")

func test_a_long_press_is_found_at_release_without_a_tick() -> void:
	_r.feed(_touch(0, Vector2(10, 10), true), 0)
	_r.feed(_touch(0, Vector2(10, 10), false), LONG + 10)
	assert_eq(_kinds(), ["inspect"])

func test_a_drag_pans_and_keeps_the_ground_under_the_finger() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	_r.feed(_drag(0, Vector2(105, 100)), 16)
	assert_eq(_log.size(), 0, "inside the slop nothing moves")
	_r.feed(_drag(0, Vector2(130, 100)), 32)
	_r.feed(_drag(0, Vector2(150, 110)), 48)
	_r.feed(_touch(0, Vector2(150, 110), false), 64)
	assert_eq(_kinds(), ["pan", "pan"], "no select after a drag")
	var total := (_log[0][1] as Vector2) + (_log[1][1] as Vector2)
	assert_eq(total, Vector2(50, 10), "the pans add up to the whole travel")

func test_a_drag_never_becomes_a_long_press() -> void:
	_r.feed(_touch(0, Vector2(0, 0), true), 0)
	_r.feed(_drag(0, Vector2(40, 0)), 16)
	_r.tick(LONG * 2)
	assert_false(_kinds().has("inspect"))

func test_a_long_press_then_drag_pans() -> void:
	_r.feed(_touch(0, Vector2(0, 0), true), 0)
	_r.tick(LONG)
	_r.feed(_drag(0, Vector2(40, 0)), LONG + 16)
	assert_eq(_kinds(), ["inspect", "pan"])

func test_two_fingers_spreading_zoom_in_about_their_midpoint() -> void:
	_r.feed(_touch(0, Vector2(500, 360), true), 0)
	_r.feed(_touch(1, Vector2(700, 360), true), 10)
	_r.feed(_drag(1, Vector2(900, 360)), 30)
	assert_eq(_kinds(), ["zoom"], "no pan, twist or tilt for a level spread")
	assert_almost_eq(float(_log[0][1]), 2.0, 1e-6)
	assert_eq(_log[0][2], Vector2(700, 360))

func test_two_fingers_closing_zoom_out() -> void:
	_r.feed(_touch(0, Vector2(500, 360), true), 0)
	_r.feed(_touch(1, Vector2(700, 360), true), 10)
	_r.feed(_drag(1, Vector2(600, 360)), 30)
	assert_lt(float(_log[0][1]), 1.0)

func test_two_fingers_twist_and_tilt() -> void:
	_r.feed(_touch(0, Vector2(600, 360), true), 0)
	_r.feed(_touch(1, Vector2(700, 360), true), 0)
	_r.feed(_drag(1, Vector2(600, 460)), 16)
	assert_true(_kinds().has("rotate"))
	_log.clear()
	_r.feed(_drag(0, Vector2(600, 400)), 32)
	_r.feed(_drag(1, Vector2(600, 500)), 48)
	assert_true(_kinds().has("tilt"))

func test_a_second_finger_cancels_the_pending_tap() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	_r.feed(_touch(1, Vector2(300, 100), true), 20)
	_r.feed(_drag(1, Vector2(400, 100)), 40)
	_r.feed(_touch(1, Vector2(400, 100), false), 300)
	_r.feed(_drag(0, Vector2(200, 100)), 320)
	_r.feed(_touch(0, Vector2(200, 100), false), 340)
	assert_false(_kinds().has("select"), "a pinch is not a tap")
	assert_false(_kinds().has("pan"), "the finger left after a pinch does not pan")

func test_a_quick_still_two_finger_tap_cancels() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	_r.feed(_touch(1, Vector2(200, 100), true), 10)
	_r.feed(_touch(0, Vector2(100, 100), false), 80)
	_r.feed(_touch(1, Vector2(200, 100), false), 90)
	assert_eq(_kinds(), ["cancel"])

func test_a_slow_or_moving_two_finger_touch_does_not_cancel() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	_r.feed(_touch(1, Vector2(200, 100), true), 0)
	_r.feed(_touch(0, Vector2(100, 100), false), InputRouter.TWO_FINGER_TAP_MAX_MS + 1)
	_r.feed(_touch(1, Vector2(200, 100), false), InputRouter.TWO_FINGER_TAP_MAX_MS + 2)
	assert_false(_kinds().has("cancel"), "too slow")
	_log.clear()
	_r.feed(_touch(0, Vector2(100, 100), true), 1000)
	_r.feed(_touch(1, Vector2(200, 100), true), 1000)
	_r.feed(_drag(1, Vector2(260, 100)), 1020)
	_r.feed(_touch(0, Vector2(100, 100), false), 1050)
	_r.feed(_touch(1, Vector2(260, 100), false), 1060)
	assert_false(_kinds().has("cancel"), "a pinch is not a cancel")

func test_reset_forgets_a_held_finger() -> void:
	_r.feed(_touch(0, Vector2(0, 0), true), 0)
	_r.reset()
	_r.tick(LONG * 2)
	_r.feed(_drag(0, Vector2(50, 0)), LONG * 2)
	assert_eq(_log.size(), 0)

# --- mouse -------------------------------------------------------------------

func test_a_click_selects_on_release() -> void:
	_r.feed(_click(Vector2(50, 50), true), 0)
	assert_eq(_log.size(), 0, "nothing on press")
	_r.feed(_click(Vector2(52, 50), false), 5000)
	assert_eq(_log, [["select", Vector2(52, 50), false]], "a slow click is still a click, not a long-press")
	assert_false(_r.last_input_was_touch)

func test_a_mouse_drag_past_the_threshold_selects_nothing() -> void:
	_r.feed(_click(Vector2(50, 50), true), 0)
	_r.feed(_motion(Vector2(80, 50)), 10)
	_r.feed(_click(Vector2(51, 50), false), 20)   # dragged away and back
	assert_false(_kinds().has("select"))

func test_mouse_motion_inspects_as_hover() -> void:
	_r.feed(_motion(Vector2(7, 8)), 0)
	assert_eq(_log, [["inspect", Vector2(7, 8), false]])

func test_the_router_leaves_other_buttons_wheels_and_keys_alone() -> void:
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	assert_false(_r.feed(wheel, 0))
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	assert_false(_r.feed(right, 0))
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	assert_false(_r.feed(key, 0))
	assert_eq(_log.size(), 0)

# --- emulation: neither setting double-fires ---------------------------------

## Default (mobile and desktop): mouse is emulated from touch. A tap arrives as
## a touch *and* an emulated click; only one select comes out.
func test_with_mouse_emulated_from_touch_a_tap_selects_once() -> void:
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	assert_false(_r.feed(_click(Vector2(100, 100), true, true), 0))
	_r.feed(_touch(0, Vector2(100, 100), false), 80)
	assert_false(_r.feed(_click(Vector2(100, 100), false, true), 80))
	assert_false(_r.feed(_motion(Vector2(100, 100), true), 80))
	assert_eq(_log, [["select", Vector2(100, 100), true]])
	assert_true(_r.last_input_was_touch, "the emulated mouse does not flip it back")

## Desktop touch testing: touch is emulated from the mouse. A click arrives as
## a real click *and* an emulated touch; only one select comes out.
func test_with_touch_emulated_from_mouse_a_click_selects_once() -> void:
	_r.touch_from_mouse = true
	assert_false(_r.feed(_click(Vector2(100, 100), true), 0))
	_r.feed(_touch(0, Vector2(100, 100), true), 0)
	assert_false(_r.feed(_click(Vector2(100, 100), false), 80))
	_r.feed(_touch(0, Vector2(100, 100), false), 80)
	assert_eq(_log, [["select", Vector2(100, 100), true]])

func test_the_project_settings_never_double_fire() -> void:
	assert_false(ProjectSettings.get_setting("input_devices/pointing/emulate_touch_from_mouse"),
			"desktop keeps its real mouse")
	assert_true(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch"),
			"mobile taps still press GUI buttons")
	assert_false(InputRouter.project_emulates_touch_from_mouse())
	assert_false(InputRouter.new().touch_from_mouse, "the default router reads the project")

# --- Main, through the seam, in both renderers --------------------------------

func _boot(renderer: String) -> Main:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = renderer
	add_child_autofree(main)
	return main

# Records the tiles Main asks build mode to toggle. The tutorial segment's
# tiles do not sit on the real map until C51, so whether a toggle is accepted
# is not this item's to test; which tile a gesture asks for is.
class ToggleSpy extends BuildMode:
	var toggled: Array[Vector2i] = []
	func toggle(coord: Vector2i) -> bool:
		toggled.append(coord)
		return false

func _spy_build_mode(main: Main) -> ToggleSpy:
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	assert_not_null(main._build_mode, "build mode opened")
	var spy := ToggleSpy.new()
	var seg: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	spy.setup(main.sim.world, main.sim.infrastructure, seg, Main.BUILD_CROSSING_TYPE, 0)
	main._build_mode = spy
	return spy

func _check_tap_toggles_and_drag_does_not(renderer: String) -> void:
	var main := _boot(renderer)
	await wait_process_frames(2)
	var spy := _spy_build_mode(main)
	var at := Vector2(420, 300)
	var router := main.input_router()
	router.feed(_touch(0, at, true), 0)
	router.feed(_touch(0, at, false), 60)
	assert_eq(spy.toggled, [main.world_view().screen_to_tile(at)] as Array[Vector2i],
			"%s: a tap toggles the tile under the finger, through the seam" % renderer)
	router.feed(_touch(0, at, true), 1000)
	router.feed(_drag(0, at + Vector2(80, 0)), 1016)
	router.feed(_touch(0, at + Vector2(80, 0), false), 1032)
	assert_eq(spy.toggled.size(), 1, "%s: a drag that starts on a tile does not toggle it" % renderer)
	router.feed(_touch(0, at + Vector2(80, 0), true), 2000)
	router.tick(2000 + LONG)
	router.feed(_touch(0, at + Vector2(80, 0), false), 2000 + LONG + 10)
	assert_eq(spy.toggled.size(), 1, "%s: a long-press does not toggle" % renderer)
	assert_eq(main._pointer_position(), at + Vector2(80, 0),
			"%s: the build preview follows the long-press" % renderer)
	var click := _click(at, true)
	router.feed(click, 3000)
	router.feed(_click(at, false), 3050)
	assert_eq(spy.toggled.size(), 2, "%s: a mouse click still toggles" % renderer)
	assert_eq(main._pointer_position(), main.get_viewport().get_mouse_position(),
			"%s: after the mouse, the preview follows the mouse again" % renderer)

func test_main_2d_a_tap_toggles_a_build_tile_and_a_drag_does_not() -> void:
	await _check_tap_toggles_and_drag_does_not(WorldView.RENDERER_2D)

func test_main_3d_a_tap_toggles_a_build_tile_and_a_drag_does_not() -> void:
	await _check_tap_toggles_and_drag_does_not(WorldView.RENDERER_3D)

func test_main_2d_one_finger_pans_and_a_pinch_zooms() -> void:
	var main := _boot(WorldView.RENDERER_2D)
	await wait_process_frames(2)
	var view := main.world_view() as WorldView2D
	var start := view.camera.position
	var px := view.on_screen_tile_px()
	main._unhandled_input(_touch(0, Vector2(400, 400), true))
	main._unhandled_input(_drag(0, Vector2(500, 400)))
	main._unhandled_input(_touch(0, Vector2(500, 400), false))
	assert_lt(view.camera.position.x, start.x, "dragging right moves the view left")
	var router := main.input_router()
	router.feed(_touch(0, Vector2(500, 400), true), 5000)
	router.feed(_touch(1, Vector2(600, 400), true), 5000)
	router.feed(_drag(1, Vector2(700, 400)), 5016)
	assert_almost_eq(view.on_screen_tile_px(), minf(px * 2.0, WorldView2D.TOUCH_TILE_PX_MAX), 1e-3)

func test_main_3d_pinch_twist_reach_the_rig() -> void:
	var main := _boot(WorldView.RENDERER_3D)
	await wait_process_frames(2)
	var rig := main.get_node("CameraRig3D") as CameraRig3D
	rig.set_distance(60.0)
	var yaw := rig.yaw
	var router := main.input_router()
	router.feed(_touch(0, Vector2(500, 360), true), 0)
	router.feed(_touch(1, Vector2(700, 360), true), 0)
	router.feed(_drag(1, Vector2(900, 360)), 16)
	assert_almost_eq(rig.distance, 30.0, 1e-3)
	router.feed(_drag(1, Vector2(500, 560)), 32)
	assert_ne(rig.yaw, yaw)

func test_main_a_two_finger_tap_cancels_build_mode() -> void:
	var main := _boot(WorldView.RENDERER_2D)
	await wait_process_frames(2)
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	var router := main.input_router()
	router.feed(_touch(0, Vector2(100, 100), true), 0)
	router.feed(_touch(1, Vector2(200, 100), true), 0)
	router.feed(_touch(0, Vector2(100, 100), false), 50)
	router.feed(_touch(1, Vector2(200, 100), false), 60)
	assert_null(main._build_mode)

func test_main_after_a_touch_the_3d_camera_stops_edge_scrolling() -> void:
	var main := _boot(WorldView.RENDERER_3D)
	await wait_process_frames(1)
	var rig := main.get_node("CameraRig3D") as CameraRig3D
	assert_true(rig.edge_scroll_enabled)
	main.input_router().feed(_touch(0, Vector2(2, 2), true), 0)
	await wait_process_frames(1)
	assert_false(rig.edge_scroll_enabled, "the emulated mouse left at a screen edge never scrolls")

func test_main_a_modal_resets_a_held_finger() -> void:
	var main := _boot(WorldView.RENDERER_2D)
	await wait_process_frames(1)
	var router := main.input_router()
	var inspects: Array = []
	router.inspected.connect(func(p: Vector2, t: bool) -> void: inspects.append(p))
	router.feed(_touch(0, Vector2(10, 10), true), Time.get_ticks_msec())
	main._info_panel.open()
	await wait_process_frames(1)
	router.tick(Time.get_ticks_msec() + LONG * 2)
	assert_eq(inspects.size(), 0, "no long-press fires under the Info panel")
	main._info_panel.close()
