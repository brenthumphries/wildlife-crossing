## Tests for the opening camera, build-mode panning on touch and touch wording (C64).
extends GutTest

const MAIN_SCENE := preload("res://scenes/Main.tscn")
## How far (px) the play area's centre may sit from the visible rect's centre.
const CENTRE_TOLERANCE_PX := 4.0
## name -> [window px, dpi, safe area in px]: a 20:9 phone with a notch, an iPad, and "no device".
const DEVICES: Dictionary = {
	"phone": [Vector2i(2532, 1170), 460.0, Rect2i(132, 0, 2268, 1095)],
	"android": [Vector2i(2400, 1080), 420.0, Rect2i(0, 0, 2400, 1080)],
	"ipad": [Vector2i(2048, 1536), 264.0, Rect2i(0, 0, 2048, 1500)],
}
## Words and keys a touch device must never be told to use.
const DESKTOP_ONLY: Array[String] = [
	"click", "press ", "right-click", "enter", "esc", "escape", "keyboard", "hotkey", "f1", "f2", "f3",
	"f5", "f9", "wasd", "scroll", "hover",
]

func after_each() -> void:
	PhoneLayout.touch_override = -1
	PhoneLayout.dpi_override = 0.0
	PhoneLayout.safe_area_override = Rect2i()
	var window := get_window()
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = Vector2i(1680, 945)
	TextScale.set_step(0)

func _boot(device: String) -> Main:
	var window := get_window()
	if device == "desktop":
		PhoneLayout.touch_override = 0
	else:
		var spec: Array = DEVICES[device]
		PhoneLayout.touch_override = 1
		PhoneLayout.dpi_override = spec[1]
		PhoneLayout.safe_area_override = spec[2]
		window.size = spec[0]
	var main: Main = MAIN_SCENE.instantiate()
	add_child_autofree(main)
	# No mouse hovers on a phone, and the headless pointer at (0, 0) would edge-scroll the 3D camera.
	main.input_router().last_input_was_touch = true
	if device != "desktop":
		main._apply_layout()
	await wait_process_frames(3)
	return main

func _visible_rect(main: Main) -> Rect2:
	var size := main.get_viewport().get_visible_rect().size
	var i := main.layout_profile().insets
	return Rect2(Vector2(i.left, i.top), size - Vector2(i.left + i.right, i.top + i.bottom))

# Where the middle of the play area's bounding box is on screen.
func _play_area_screen_centre(main: Main) -> Vector2:
	var centre := WorldView3D.ground_bounds(main.sim.world.all_coords()).get_center()
	var v3 := main.world_view() as WorldView3D
	return v3.rig.camera.unproject_position(Vector3(centre.x, v3.terrain.smooth_at(centre.x, centre.y), centre.y))

## A rig drawing into a SubViewport of `size`, so screen maths is exact.
func _rig_in_viewport(size: Vector2i) -> CameraRig3D:
	var vp := SubViewport.new()
	vp.size = size
	vp.own_world_3d = true
	add_child_autofree(vp)
	var rig := CameraRig3D.new()
	vp.add_child(rig)
	return rig

# --- opening camera -----------------------------------------------------------

func _check_centred(device: String) -> void:
	var main := await _boot(device)
	var want := _visible_rect(main).get_center()
	var got := _play_area_screen_centre(main)
	assert_lt(got.distance_to(want), CENTRE_TOLERANCE_PX,
			"%s: play area centre %s vs visible centre %s" % [device, got, want])
	var px := main.world_view().on_screen_tile_px()
	assert_gte(px, Main.CAMERA_TILE_PX_MIN - 0.5, "%s: tiles stay readable" % device)

func test_phone_opening_camera_is_centred() -> void:
	await _check_centred("phone")

func test_android_20_9_opening_camera_is_centred() -> void:
	await _check_centred("android")

func test_ipad_opening_camera_is_centred() -> void:
	await _check_centred("ipad")

func test_desktop_opening_camera_is_centred() -> void:
	await _check_centred("desktop")

func test_the_view_with_no_tiles_does_not_move() -> void:
	var rig := _rig_in_viewport(Vector2i(100, 100))
	var view := WorldView3D.new(rig)
	var pivot := rig.pivot
	view.frame_play_area([], Rect2(0, 0, 100, 100), Vector2(100, 100), 24.0, 48.0)
	assert_eq(rig.pivot, pivot)

func test_a_small_play_area_is_not_blown_up_past_the_maximum() -> void:
	var rig := _rig_in_viewport(Vector2i(1600, 900))
	var view := WorldView3D.new(rig)
	view.frame_play_area([Vector2i(0, 0), Vector2i(1, 0)], Rect2(0, 0, 1600, 900),
			Vector2(1600, 900), 24.0, 48.0)
	assert_almost_eq(view.on_screen_tile_px(), 48.0, 1e-2)

func test_the_safe_area_moves_the_centre() -> void:
	var rig := _rig_in_viewport(Vector2i(1000, 600))
	var view := WorldView3D.new(rig)
	var coords: Array = [Vector2i(0, 0), Vector2i(4, 0)]
	view.frame_play_area(coords, Rect2(100, 0, 800, 600), Vector2(1000, 600), 24.0, 48.0)
	var centre := WorldView3D.ground_bounds(coords).get_center()
	var on_screen := rig.camera.unproject_position(Vector3(centre.x, 0.0, centre.y))
	assert_lt(on_screen.distance_to(Vector2(500, 300)), CENTRE_TOLERANCE_PX,
			"centred in the rect right of the notch, not in the whole viewport")

func test_a_window_change_reframes_only_an_untouched_camera() -> void:
	var main := await _boot("phone")
	var view := main.world_view()
	view.pan_by(Vector2(50, 0))
	var moved := view.capture_framing()
	main._apply_layout()
	assert_eq(view.capture_framing(), moved, "a camera the player moved stays put")

# --- build mode pans -----------------------------------------------------------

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

func test_a_pinch_in_build_mode_zooms_and_places_nothing() -> void:
	var main := await _boot("phone")
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	var view := main.world_view()
	var px := view.on_screen_tile_px()
	main._unhandled_input(_touch(0, Vector2(500, 400), true))
	main._unhandled_input(_touch(1, Vector2(600, 400), true))
	main._unhandled_input(_drag(1, Vector2(700, 400)))
	main._unhandled_input(_touch(1, Vector2(700, 400), false))
	main._unhandled_input(_touch(0, Vector2(500, 400), false))
	assert_gt(view.on_screen_tile_px(), px, "spreading zooms in")
	assert_eq(main._build_mode.chosen_count(), 0, "nothing was placed")

func test_a_drag_in_build_mode_pans_and_places_nothing() -> void:
	var main := await _boot("phone")
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	var rig := main.get_node("CameraRig3D") as CameraRig3D
	var start := rig.pivot
	main._unhandled_input(_touch(0, Vector2(800, 400), true))
	main._unhandled_input(_drag(0, Vector2(700, 400)))
	main._unhandled_input(_drag(0, Vector2(600, 380)))
	main._unhandled_input(_touch(0, Vector2(600, 380), false))
	assert_ne(rig.pivot, start, "the pivot moved")
	assert_eq(main._build_mode.chosen_count(), 0, "nothing was placed")

func test_a_hand_that_wobbles_inside_the_slop_still_taps() -> void:
	var main := await _boot("phone")
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	var rig := main.get_node("CameraRig3D") as CameraRig3D
	var start := rig.pivot
	main._unhandled_input(_touch(0, Vector2(800, 400), true))
	main._unhandled_input(_drag(0, Vector2(804, 402)))
	main._unhandled_input(_touch(0, Vector2(804, 402), false))
	assert_eq(rig.pivot, start, "a tap's jitter pans nothing")

# --- touch wording -------------------------------------------------------------

func test_pick_chooses_a_side_and_leaves_plain_text_alone() -> void:
	assert_eq(InputWording.pick("{Click|Tap} here{, or press M,|} now", false), "Click here, or press M, now")
	assert_eq(InputWording.pick("{Click|Tap} here{, or press M,|} now", true), "Tap here now")
	assert_eq(InputWording.pick("plain", true), "plain")
	assert_eq(InputWording.pick("{only desktop}", true), "")
	assert_eq(InputWording.pick("open { never closed", true), "open { never closed")

func _templates() -> Dictionary:
	var out: Dictionary = {
		"credits close": CreditsScreen.CLOSE_HINT,
		"info close": InformationPanel.CLOSE_HINT,
		"build keys": Hud.BUILD_KEYS_TEXT,
		"snowpack controls": SnowpackMinigame.CONTROLS_TEXT,
		"snowpack revealed": SnowpackMinigame.PROFILE_REVEALED_TEXT,
		"telemetry controls": TelemetryMinigame.CONTROLS_TEXT,
		"telemetry done": TelemetryMinigame.ALL_COMMITTED_TEXT,
	}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/hints.json"))
	for record: Dictionary in (parsed as Dictionary)["hints"]:
		out["hint " + String(record["id"])] = String(record["text"])
	return out

func test_no_touch_text_names_a_click_or_a_key() -> void:
	var templates := _templates()
	for label: String in templates:
		var text := InputWording.pick(String(templates[label]), true).to_lower()
		for banned in DESKTOP_ONLY:
			assert_false(text.contains(banned), "%s on touch says '%s': %s" % [label, banned, text])

func test_desktop_text_keeps_its_wording() -> void:
	assert_eq(InputWording.pick(_templates()["hint first_step"], false),
			"Welcome. Click Add crossing, or press M, to open the map and choose where animals should cross.")
	assert_true(InputWording.pick(_templates()["hint build_mode"], false).ends_with("Press Enter to confirm."))
	assert_eq(InputWording.pick(Hud.BUILD_KEYS_TEXT, false), "Enter to confirm · Esc to cancel")

func test_the_hint_coach_speaks_the_input_mode() -> void:
	PhoneLayout.touch_override = 1
	var touch_text := HintCoach.new(GameSettings.new()).text_for("build_mode")
	PhoneLayout.touch_override = 0
	var desktop_text := HintCoach.new(GameSettings.new()).text_for("build_mode")
	assert_true(touch_text.begins_with("Tap tiles"))
	assert_true(desktop_text.begins_with("Click tiles"))
