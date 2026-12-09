## Tests for WorldSelectController: selection-mode lifecycle, world→segment
## zoom hysteresis, locked sub-area gating, unlock reflection, and Escape exit
## (crossing-location-selection PRD P0; roadmap Phase 2; ADR 0013).
##
## Since C56 the controller reads its thresholds and its tile size through the
## WorldView seam (ADR 0023), so these tests drive it through `SeamDouble`, a
## view that answers in on-screen tile sizes and records its framing. Nothing
## here depends on a 2D or 3D projection. The threshold tests run once with the
## 2D values (16/12 px) and once with the 3D values (20/15 px at the focus).
extends GutTest

## The 2D values, which every test not about thresholds uses.
const ACTIVATE_PX := float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX)
const DEACTIVATE_PX := float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)
## [activate, deactivate] for each view the thresholds must hold in.
const PROFILES := [
	[float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX), float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)],
	[float(SimulationConstants.SEGMENT_ZOOM_3D_ACTIVATE_PX), float(SimulationConstants.SEGMENT_ZOOM_3D_DEACTIVATE_PX)],
]

## A WorldView that knows only on-screen tile sizes: what it was asked to frame,
## what it shows (the request times `scale`, held inside `min_px`..`max_px`, as
## a 3D boom is held inside its limits), and its own thresholds.
class SeamDouble extends WorldView:
	var activate := float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX)
	var deactivate := float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)
	var scale := 1.0
	var min_px := 0.0
	var max_px := INF
	var shown_px := 48.0
	var centre_tiles: Array = []
	var frames := 0

	func tile_to_world(c: Vector2i) -> Vector3:
		return Vector3(c.x, c.y, 0.0)

	func screen_to_tile(screen_position: Vector2) -> Vector2i:
		return Vector2i(screen_position)

	func frame_tiles(coords: Array, on_screen_tile_px: float) -> void:
		frames += 1
		shown_px = clampf(on_screen_tile_px * scale, min_px, max_px)
		if not coords.is_empty():
			centre_tiles = coords.duplicate()

	func on_screen_tile_px() -> float:
		return shown_px

	func capture_framing() -> Dictionary:
		return { "px": shown_px, "tiles": centre_tiles.duplicate() }

	func restore_framing(framing: Dictionary) -> void:
		shown_px = framing["px"]
		centre_tiles = framing["tiles"].duplicate()

	func segment_zoom_activate_px() -> float:
		return activate

	func segment_zoom_deactivate_px() -> float:
		return deactivate

const SUB_AREAS := {
	7: { "id": 7, "name": "Central Canadian Rockies", "starts_unlocked": true,
		"card_image": "res://assets/sprites/world_map_bow_valley.png" },
	8: { "id": 8, "name": "Peace River Break", "starts_unlocked": false },
	9: { "id": 9, "name": "Muskwa–Kechika", "starts_unlocked": false, "card_image": null },
}

var _c: WorldSelectController
var _events: Array = []
var _view: SeamDouble

func before_each() -> void:
	_c = WorldSelectController.new()
	_c.setup(SUB_AREAS)
	_events = []
	_c.selection_mode_entered.connect(func() -> void: _events.append("entered"))
	_c.selection_mode_exited.connect(func() -> void: _events.append("exited"))
	_c.segment_mode_entered.connect(
			func(id: int) -> void: _events.append("segment_on:%d" % id))
	_c.segment_mode_exited.connect(func() -> void: _events.append("segment_off"))
	_c.zoom_blocked.connect(func(id: int) -> void: _events.append("blocked:%d" % id))
	_c.sub_area_focused.connect(func(id: int) -> void: _events.append("focused:%d" % id))
	_attach_view()

func after_each() -> void:
	_c.free()

# Zoom so the on-screen tile size equals `px` (flat-to-flat).
func _zoom_to_px(px: float) -> void:
	_c.set_zoom(px / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)

# A fresh controller whose view uses `profile`'s [activate, deactivate] thresholds.
func _use_profile(profile: Array) -> void:
	_c.free()
	before_each()
	_view.activate = profile[0]
	_view.deactivate = profile[1]

# --- lifecycle ---

func test_starts_inactive() -> void:
	assert_eq(_c.mode, WorldSelectController.Mode.INACTIVE)

func test_enter_selection_mode_opens_world_view() -> void:
	_c.enter_selection_mode()
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "opens at world view")
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MIN, "resets to full-Y2Y zoom")
	assert_has(_events, "entered")

func test_enter_is_idempotent_while_active() -> void:
	_c.enter_selection_mode()
	_c.enter_selection_mode()
	assert_eq(_events.count("entered"), 1, "re-entering while active is a no-op")

func test_exit_when_inactive_is_a_noop() -> void:
	_c.exit_selection_mode()
	assert_eq(_events.size(), 0)

func test_exit_from_segment_mode_leaves_entirely() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c.exit_selection_mode()
	assert_eq(_c.mode, WorldSelectController.Mode.INACTIVE)
	assert_has(_events, "segment_off", "segment mode is torn down on exit")
	assert_has(_events, "exited")

func test_escape_key_exits_selection_mode() -> void:
	_c.enter_selection_mode()
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	_c._unhandled_input(ev)
	assert_eq(_c.mode, WorldSelectController.Mode.INACTIVE, "Escape exits from any state")

# --- lock state from data ---

func test_setup_derives_lock_state_from_starts_unlocked() -> void:
	assert_true(_c.is_sub_area_unlocked(7), "tutorial sub-area starts unlocked")
	assert_false(_c.is_sub_area_unlocked(8))
	assert_false(_c.is_sub_area_unlocked(99), "unknown ids are locked")

func test_default_focus_is_first_unlocked_sub_area() -> void:
	assert_eq(_c.focused_sub_area_id, 7)

# --- card art (roadmap decision logged 2026-09-15, data-schemas.md §4) ---

func test_card_image_path_returns_the_configured_resource_path() -> void:
	assert_eq(_c.card_image_path(7), "res://assets/sprites/world_map_bow_valley.png")

func test_card_image_path_is_empty_for_explicit_json_null() -> void:
	assert_eq(_c.card_image_path(9), "", "JSON null must not stringify to \"<null>\"")

func test_card_image_path_is_empty_for_unknown_sub_area() -> void:
	assert_eq(_c.card_image_path(99), "")

func test_bow_valley_card_art_resolves_to_a_loadable_texture() -> void:
	var texture: Texture2D = load(_c.card_image_path(7))
	assert_not_null(texture, "world_map_bow_valley.png must be importable at its data path")

# --- card art is loaded ahead of drawing (ATT-180) ---
#
# A texture loaded for the first time inside `_draw` rendered solid white in a
# windowed run, so setup() loads it and `_draw` only reads the cache.

func test_unlocked_card_art_is_ready_before_the_first_draw() -> void:
	var texture: Texture2D = _c.card_texture(7)
	assert_not_null(texture, "setup() must have loaded sub-area 7's art")
	assert_eq(texture.get_size(), Vector2(1376.0, 768.0))
	var image: Image = texture.get_image()
	var first: Color = image.get_pixel(0, 0)
	var varied := false
	for point: Vector2i in [Vector2i(700, 400), Vector2i(1300, 700), Vector2i(100, 600)]:
		if image.get_pixelv(point) != first:
			varied = true
	assert_true(varied, "the card art must be a picture, not one flat colour")

func test_cards_without_art_have_no_texture() -> void:
	assert_null(_c.card_texture(8), "no card_image key")
	assert_null(_c.card_texture(9), "JSON null card_image")
	assert_null(_c.card_texture(99), "unknown sub-area")

func test_locked_tint_dims_the_art_and_unlocked_leaves_it_alone() -> void:
	var locked: Color = WorldSelectController._faded(WorldSelectController.COLOR_LOCKED, 1.0)
	var unlocked: Color = WorldSelectController._faded(Color.WHITE, 1.0)
	assert_eq(unlocked, Color.WHITE)
	assert_lt(locked.r, 0.5, "locked art is darkened")
	assert_eq(locked.r, locked.g, "and desaturated")

# --- lock state from registry-parsed data (regression, 2026-09-02) ---
#
# SUB_AREAS above is hand-built with int keys. Production data arrives through
# SpeciesRegistry, where `JSON.parse_string` returns every number as a float —
# the difference the windowed build walk of 2026-09-02 found and which 237 green
# tests could not see. These feed real registry output through `setup()`.

const REGISTRY_SCRIPT := preload("res://scripts/systems/species_registry.gd")

func _controller_from_real_data() -> WorldSelectController:
	var reg := REGISTRY_SCRIPT.new()
	reg.load_all()
	var c := WorldSelectController.new()
	c.setup(reg.sub_areas)
	reg.free()
	return c

func test_registry_data_unlocks_the_tutorial_sub_area() -> void:
	var c := _controller_from_real_data()
	assert_true(c.is_sub_area_unlocked(7),
			"sub-area 7 is unlocked from res://data/ — every card drew locked " \
			+ "while the registry keyed sub_areas by float")
	assert_eq(c.focused_sub_area_id, 7,
			"focus lands on the unlocked sub-area rather than falling to ids[0]")
	c.free()

func test_registry_data_leaves_the_other_sub_areas_locked() -> void:
	var c := _controller_from_real_data()
	assert_false(c.is_sub_area_unlocked(1), "sub-area 1 stays locked")
	assert_false(c.is_sub_area_unlocked(12), "sub-area 12 stays locked")
	c.free()

func test_registry_data_gives_bow_valley_its_card_art() -> void:
	var c := _controller_from_real_data()
	assert_eq(c.card_image_path(7), "res://assets/sprites/world_map_bow_valley.png")
	assert_eq(c.card_image_path(1), "", "sub-areas without art still stringify JSON null to \"\"")
	c.free()

# --- zoom hysteresis (PRD: activate at the upper value, deactivate below the lower) ---
# Each runs with the 2D thresholds and with the 3D ones, read through the seam.

func test_zoom_to_activate_threshold_enters_segment_mode(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[0])
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT)
	assert_has(_events, "segment_on:7")

func test_below_activate_threshold_stays_in_world_mode(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[0] - 0.1)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD)

func test_world_mode_does_not_activate_inside_hysteresis_band(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px((p[0] + p[1]) / 2.0)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD,
			"the band never activates on the way in")

func test_segment_mode_survives_hysteresis_band(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[0])
	_zoom_to_px((p[0] + p[1]) / 2.0)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT,
			"the band never deactivates on the way out")
	assert_does_not_have(_events, "segment_off")

func test_below_deactivate_threshold_exits_segment_mode(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[0])
	_zoom_to_px(p[1] - 0.1)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD)
	assert_has(_events, "segment_off")

func test_zoom_is_clamped_to_global_limits() -> void:
	_c.enter_selection_mode()
	_c.set_zoom(99.0)
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MAX)
	_c.set_zoom(0.0001)
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MIN)

func test_set_zoom_is_ignored_while_inactive() -> void:
	_c.set_zoom(1.0)
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MIN, "no zoom outside selection mode")

func test_without_a_view_the_2d_constants_apply() -> void:
	var bare := WorldSelectController.new()
	bare.setup(SUB_AREAS)
	assert_eq(bare.activate_px(), ACTIVATE_PX)
	assert_eq(bare.deactivate_px(), DEACTIVATE_PX)
	bare.enter_selection_mode()
	bare.set_zoom(ACTIVATE_PX / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
	assert_eq(bare.mode, WorldSelectController.Mode.SEGMENT)
	assert_almost_eq(bare.tile_px(), ACTIVATE_PX, 0.001, "and the zoom is the measure")
	bare.free()

# --- the measure comes through the seam (C56, ADR 0023 "Zoom thresholds") ---

func test_thresholds_are_the_views_own() -> void:
	_use_profile(PROFILES[1])
	assert_eq(_c.activate_px(), PROFILES[1][0])
	assert_eq(_c.deactivate_px(), PROFILES[1][1])
	_c.enter_selection_mode()
	_zoom_to_px(PROFILES[0][0])
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD,
			"the 2D activate size sits inside the 3D band: not yet segment mode")

func test_segment_mode_reads_the_tile_the_view_shows_not_the_zoom() -> void:
	_view.scale = 0.8   # the view shows a tile smaller than asked, as a lifted camera would
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	assert_almost_eq(_c.tile_px(), ACTIVATE_PX * 0.8, 0.001, "tile_px is the view's measure")
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "the tile on screen is under the threshold")
	_zoom_to_px(ACTIVATE_PX / 0.8)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "on screen at the threshold: segment mode")

func test_a_view_held_at_its_limit_is_judged_by_what_it_shows() -> void:
	_view.min_px = DEACTIVATE_PX + 1.0   # a boom that cannot pull back past the band
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_zoom_to_px(DEACTIVATE_PX + 0.5)
	assert_almost_eq(_c.tile_px(), DEACTIVATE_PX + 1.0, 0.001, "tile_px is what the view shows")
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "still above the floor on screen")
	_zoom_to_px(DEACTIVATE_PX - 0.1)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD,
			"asking for less than the floor still leaves, and the cards come back")
	_assert_player_camera_restored()

func test_the_header_reads_the_measured_size() -> void:
	_view.scale = 0.8
	_c.enter_selection_mode()
	_zoom_to_px(30.0)
	assert_string_contains(_c._header_text(), "(24.0 px/tile)")

# --- locked sub-area gating (PRD rule 5) ---

func test_locked_sub_area_blocks_zoom_at_boundary(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_c.set_focused_sub_area(8)
	_zoom_to_px(p[0])
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "segment mode unreachable")
	assert_lte(_c.tile_px(), p[1], "zoom clamped at the sub-area boundary")
	assert_almost_eq(_c.locked_max_tile_px(), p[1], 0.001, "the boundary is the view's deactivate size")
	assert_has(_events, "blocked:8")

func test_unlocking_allows_segment_mode() -> void:
	_c.enter_selection_mode()
	_c.set_focused_sub_area(8)
	_c.unlock_sub_area(8)
	_zoom_to_px(ACTIVATE_PX)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT)
	assert_has(_events, "segment_on:8")

func test_focusing_a_locked_area_at_segment_zoom_exits_segment_mode(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[0])
	_c.set_focused_sub_area(9)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD)
	assert_has(_events, "segment_off")
	assert_lte(_c.tile_px(), p[1], "zoom re-clamped against the locked focus")

func test_focus_change_emits_and_ignores_unknown_ids() -> void:
	_c.enter_selection_mode()
	_c.set_focused_sub_area(8)
	assert_has(_events, "focused:8")
	_c.set_focused_sub_area(99)
	assert_eq(_c.focused_sub_area_id, 8, "unknown sub-area ids are ignored")

# --- look-only map screen (roadmap Phase 2, decision logged 2026-08-06) ---
#
# Regression cover for the blind world-map click found by the 2026-08-04 build
# review. The scene used to be MOUSE_FILTER_IGNORE, so clicks fell through to
# Main._try_select_segment() and resolved against the world camera hidden under
# the opaque card grid. World view still swallows clicks; segment mode (ADR 0021)
# hands a left click to its owner as `segment_clicked`, resolved on the live camera.

func _mouse_button(button: int) -> InputEventMouseButton:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = true
	return ev

func test_world_select_map_scene_stops_mouse_events() -> void:
	var scene: PackedScene = load("res://scenes/ui/WorldSelectMap.tscn")
	assert_not_null(scene, "WorldSelectMap.tscn loads")
	var node: Control = scene.instantiate()
	assert_eq(node.mouse_filter, Control.MOUSE_FILTER_STOP,
			"the map screen must consume its own clicks — MOUSE_FILTER_IGNORE " \
			+ "lets them fall through to the world camera underneath")
	node.free()

func test_left_click_in_segment_mode_emits_segment_clicked() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "precondition: segment mode")
	var clicks: Array = []
	_c.segment_clicked.connect(func(at: Vector2) -> void: clicks.append(at))
	var ev := _mouse_button(MOUSE_BUTTON_LEFT)
	ev.position = Vector2(300.0, 200.0)
	_c._gui_input(ev)
	assert_eq(clicks, [Vector2(300.0, 200.0)], "the click is handed to the owner, in screen pixels")
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "a click does not change mode")

func test_left_click_in_world_view_is_swallowed() -> void:
	_c.enter_selection_mode()
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "precondition: world view")
	var clicks: Array = []
	_c.segment_clicked.connect(func(at: Vector2) -> void: clicks.append(at))
	var before: int = _events.size()
	_c._gui_input(_mouse_button(MOUSE_BUTTON_LEFT))
	assert_eq(clicks.size(), 0, "world view is look-only: no pick is requested")
	assert_eq(_events.size(), before, "and nothing else happens")

func test_right_click_in_segment_mode_is_swallowed() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	var clicks: Array = []
	_c.segment_clicked.connect(func(at: Vector2) -> void: clicks.append(at))
	_c._gui_input(_mouse_button(MOUSE_BUTTON_RIGHT))
	assert_eq(clicks.size(), 0, "only the left button picks")

func test_scroll_wheel_still_zooms_through_gui_input() -> void:
	_c.enter_selection_mode()
	var start: float = _c.zoom
	_c._gui_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	assert_gt(_c.zoom, start, "wheel-up still zooms in after the mouse_filter change")
	var zoomed: float = _c.zoom
	_c._gui_input(_mouse_button(MOUSE_BUTTON_WHEEL_DOWN))
	assert_lt(_c.zoom, zoomed, "wheel-down still zooms out")

# --- trackpad zoom (V16, 2026-10-18) ---
#
# A Mac trackpad reports two-finger scroll as a pan gesture and pinch as a magnify
# gesture, never as wheel buttons. Godot's macOS pan delta.y is positive for
# scroll-down, so a negative delta zooms in, matching WHEEL_UP. Synthetic events
# prove the mapping, not the hardware; the real trackpad is checked by hand.

const PAN_STEP := WorldSelectController.PAN_DELTA_PER_STEP
const MAGNIFY_STEP := WorldSelectController.ZOOM_STEP * 1.01   # a hair over one step, clear of float rounding

func _pan(delta_y: float) -> InputEventPanGesture:
	var ev := InputEventPanGesture.new()
	ev.delta = Vector2(0.0, delta_y)
	return ev

func _magnify(factor: float) -> InputEventMagnifyGesture:
	var ev := InputEventMagnifyGesture.new()
	ev.factor = factor
	return ev

# Enter selection mode at a zoom with room to move both ways, in world or segment mode.
func _enter_mid_zoom(segment: bool) -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX if segment else DEACTIVATE_PX - 4.0)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT if segment else WorldSelectController.Mode.WORLD,
			"precondition: starting mode")

func test_pan_up_zooms_in_like_wheel_up_in_both_modes() -> void:
	for segment: bool in [false, true]:
		_c.free()
		before_each()
		_enter_mid_zoom(segment)
		var start: float = _c.zoom
		_c._gui_input(_pan(-PAN_STEP))
		assert_almost_eq(_c.zoom, start * WorldSelectController.ZOOM_STEP, 0.0001,
				"one step of upward pan zooms in by ZOOM_STEP (segment=%s)" % segment)

func test_pan_down_zooms_out_like_wheel_down_in_both_modes() -> void:
	for segment: bool in [false, true]:
		_c.free()
		before_each()
		_enter_mid_zoom(segment)
		var start: float = _c.zoom
		_c._gui_input(_pan(PAN_STEP))
		assert_almost_eq(_c.zoom, start / WorldSelectController.ZOOM_STEP, 0.0001,
				"one step of downward pan zooms out by ZOOM_STEP (segment=%s)" % segment)

func test_small_pan_deltas_accumulate_into_whole_steps() -> void:
	_enter_mid_zoom(true)
	var start: float = _c.zoom
	var slice := PAN_STEP / 4.0
	for _i: int in 3:
		_c._gui_input(_pan(-slice))
	assert_eq(_c.zoom, start, "three quarters of a step moves nothing")
	_c._gui_input(_pan(-slice))
	assert_almost_eq(_c.zoom, start * WorldSelectController.ZOOM_STEP, 0.0001,
			"the fourth slice completes one step")
	for _i: int in 4:
		_c._gui_input(_pan(-slice))
	assert_almost_eq(_c.zoom, start * pow(WorldSelectController.ZOOM_STEP, 2.0), 0.0001,
			"four more slices make exactly one more step")

func test_one_large_swipe_is_a_few_steps_not_dozens() -> void:
	_enter_mid_zoom(false)
	var start: float = _c.zoom
	var total_delta := 0.0
	while total_delta < 3.0 * PAN_STEP:   # 3 steps of travel, streamed as tiny events
		_c._gui_input(_pan(-0.1))
		total_delta += 0.1
	var steps := roundi(log(_c.zoom / start) / log(WorldSelectController.ZOOM_STEP))
	assert_between(steps, 2, 3, "about three steps for three steps of travel")

func test_pan_that_reverses_drops_the_leftover_of_the_old_direction() -> void:
	_enter_mid_zoom(true)
	var start: float = _c.zoom
	_c._gui_input(_pan(-PAN_STEP * 0.75))
	_c._gui_input(_pan(PAN_STEP * 0.5))
	assert_eq(_c.zoom, start, "half a step the other way is still only half a step")

func test_pan_steps_function_is_pure_and_signed() -> void:
	assert_eq(WorldSelectController.pan_zoom_steps(0.0), 0)
	assert_eq(WorldSelectController.pan_zoom_steps(-PAN_STEP), 1, "negative delta zooms in")
	assert_eq(WorldSelectController.pan_zoom_steps(PAN_STEP), -1, "positive delta zooms out")
	assert_eq(WorldSelectController.pan_zoom_steps(-PAN_STEP * 2.9), 2, "part-steps truncate")
	assert_eq(WorldSelectController.pan_zoom_steps(PAN_STEP * 2.9), -2)

func test_magnify_above_one_zooms_in_in_both_modes() -> void:
	for segment: bool in [false, true]:
		_c.free()
		before_each()
		_enter_mid_zoom(segment)
		var start: float = _c.zoom
		_c._gui_input(_magnify(MAGNIFY_STEP))
		assert_almost_eq(_c.zoom, start * WorldSelectController.ZOOM_STEP, 0.0001,
				"fingers apart zoom in (segment=%s)" % segment)

func test_magnify_below_one_zooms_out_in_both_modes() -> void:
	for segment: bool in [false, true]:
		_c.free()
		before_each()
		_enter_mid_zoom(segment)
		var start: float = _c.zoom
		_c._gui_input(_magnify(1.0 / MAGNIFY_STEP))
		assert_almost_eq(_c.zoom, start / WorldSelectController.ZOOM_STEP, 0.0001,
				"fingers together zoom out (segment=%s)" % segment)

func test_small_magnify_factors_accumulate_and_a_factor_of_one_does_nothing() -> void:
	_enter_mid_zoom(true)
	var start: float = _c.zoom
	_c._gui_input(_magnify(1.0))
	assert_eq(_c.zoom, start, "factor 1.0 is no gesture")
	for _i: int in 5:
		_c._gui_input(_magnify(1.04))   # 1.04^5 is about 1.22, just short of one step
	assert_eq(_c.zoom, start, "a pinch short of one step moves nothing")
	_c._gui_input(_magnify(1.04))       # 1.04^6 is about 1.27
	assert_almost_eq(_c.zoom, start * WorldSelectController.ZOOM_STEP, 0.0001)

func test_gestures_are_ignored_while_inactive() -> void:
	var start: float = _c.zoom
	_c._gui_input(_pan(-PAN_STEP * 5.0))
	_c._gui_input(_magnify(MAGNIFY_STEP * 2.0))
	assert_eq(_c.mode, WorldSelectController.Mode.INACTIVE)
	assert_eq(_c.zoom, start, "an inactive controller never zooms")
	_c.enter_selection_mode()
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MIN, "and holds no stale gesture travel after entering")
	_c._gui_input(_pan(PAN_STEP * 0.5))
	assert_eq(_c.zoom, WorldSelectController.ZOOM_MIN)

func test_gesture_zoom_drives_the_camera_in_segment_mode() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c._gui_input(_pan(-PAN_STEP))
	assert_almost_eq(_view.on_screen_tile_px(), _c.requested_tile_px(), 0.001, "pan zoom reaches the world")
	_c._gui_input(_magnify(MAGNIFY_STEP))
	assert_almost_eq(_view.on_screen_tile_px(), _c.requested_tile_px(), 0.001, "pinch zoom reaches the world")

func test_wheel_still_zooms_by_one_step_after_gestures() -> void:
	_enter_mid_zoom(false)
	_c._gui_input(_pan(-PAN_STEP * 0.5))   # leaves half a step pending
	var start: float = _c.zoom
	_c._gui_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	assert_almost_eq(_c.zoom, start * WorldSelectController.ZOOM_STEP, 0.0001)

# --- live world at segment zoom (ADR 0021) ---
#
# Segment mode used to draw an opaque card grid over the world. Now the cards
# fade out across the hysteresis band, the controller frames the world view so
# the live world shows at the controller's own tile size, and leaving puts back
# the framing the player had. The "camera" here is the seam double's framing.

## The player's own framing before world select: a tile size and a centre.
const PLAYER_TILE_PX := 48.0
const PLAYER_TILES: Array = [Vector2i(3, 3)]
## A sub-area's tiles, offset by its id so each id frames somewhere different.
const SUB_AREA_TILES: Array[Vector2i] = [Vector2i(10, 4), Vector2i(20, 4), Vector2i(10, 8), Vector2i(20, 8)]

func _attach_view() -> void:
	_view = SeamDouble.new()
	_view.shown_px = PLAYER_TILE_PX
	_view.centre_tiles = PLAYER_TILES.duplicate()
	_c.attach_world_view(_view, _sub_area_tiles)

func _sub_area_tiles(id: int) -> Array:
	var tiles: Array = []
	for t in SUB_AREA_TILES:
		tiles.append(t + Vector2i(id, 0))
	return tiles

func _assert_player_camera_restored() -> void:
	assert_eq(_view.shown_px, PLAYER_TILE_PX, "player's tile size restored")
	assert_eq(_view.centre_tiles, PLAYER_TILES, "player's centre restored")

func test_segment_mode_draws_no_backdrop_or_cards() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "precondition: segment mode")
	assert_eq(_c.world_reveal(), 1.0, "the live world is fully revealed")
	assert_eq(_c.card_layer_alpha(), 0.0, "no opaque backdrop and no card grid")

func test_world_view_draws_the_cards_fully_opaque() -> void:
	_c.enter_selection_mode()
	assert_eq(_c.card_layer_alpha(), 1.0, "full-Y2Y view is the card grid")
	assert_eq(_c.world_reveal(), 0.0)

func test_cards_give_way_across_the_hysteresis_band(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_zoom_to_px(p[1])
	assert_eq(_c.card_layer_alpha(), 1.0, "band start: still all cards")
	_zoom_to_px((p[0] + p[1]) / 2.0)
	assert_almost_eq(_c.card_layer_alpha(), 0.5, 0.001, "mid-band: half faded")
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "still world mode inside the band")
	_zoom_to_px(p[0])
	assert_eq(_c.card_layer_alpha(), 0.0, "band end: the live world only")

func test_crossing_the_band_raises_no_prompt_or_extra_event(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	_events.clear()
	var band: float = p[0] - p[1]
	for f: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
		_zoom_to_px(p[1] + band * f)
	assert_eq(_events, ["segment_on:7"],
			"the only thing between world view and segment mode is the mode change itself")

func test_locked_focus_never_reveals_the_world() -> void:
	_c.enter_selection_mode()
	_c.set_focused_sub_area(8)
	_zoom_to_px(ACTIVATE_PX)
	assert_eq(_c.world_reveal(), 0.0, "clamped at the boundary, the cards stay up")
	assert_eq(_c.card_layer_alpha(), 1.0)
	_assert_player_camera_restored()

func test_card_layer_is_not_drawn_while_inactive() -> void:
	assert_eq(_c.card_layer_alpha(), 0.0)

func test_segment_zoom_drives_the_world_camera() -> void:
	_c.enter_selection_mode()
	_assert_player_camera_restored()   # world view leaves the camera alone
	assert_eq(_view.frames, 0, "and does not frame it at all")
	_zoom_to_px(ACTIVATE_PX)
	assert_almost_eq(_view.on_screen_tile_px(), _c.tile_px(), 0.001,
			"on-screen tile size matches the controller's tile_px")
	assert_eq(_view.centre_tiles, _sub_area_tiles(7), "centred on the focused sub-area")
	_c.zoom_in()
	assert_almost_eq(_view.on_screen_tile_px(), ACTIVATE_PX * WorldSelectController.ZOOM_STEP, 0.001,
			"follows further zoom")

func test_camera_is_driven_inside_the_band_as_the_cards_fade() -> void:
	_c.enter_selection_mode()
	_zoom_to_px((ACTIVATE_PX + DEACTIVATE_PX) / 2.0)
	assert_almost_eq(_view.on_screen_tile_px(), (ACTIVATE_PX + DEACTIVATE_PX) / 2.0, 0.001,
			"the world behind the fading cards is already at the controller's scale")

func test_zooming_out_of_segment_mode_restores_the_player_camera() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_zoom_to_px(DEACTIVATE_PX - 0.1)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "precondition: back to world view")
	_assert_player_camera_restored()

func test_escape_restores_the_player_camera() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c.zoom_in()
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	_c._unhandled_input(ev)
	_assert_player_camera_restored()

func test_confirm_hand_off_restores_the_player_camera() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c.exit_selection_mode(false)   # the confirm → construction path
	_assert_player_camera_restored()

func test_focusing_a_locked_area_restores_the_player_camera() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c.set_focused_sub_area(9)
	_assert_player_camera_restored()

func test_camera_restore_is_exact_after_a_second_visit() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_zoom_to_px(DEACTIVATE_PX - 0.1)
	_zoom_to_px(ACTIVATE_PX)
	_c.exit_selection_mode()
	_assert_player_camera_restored()   # the driven framing is never saved as the player's

func test_scroll_wheel_zoom_drives_the_camera_in_segment_mode() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	_c._gui_input(_mouse_button(MOUSE_BUTTON_WHEEL_UP))
	assert_almost_eq(_view.on_screen_tile_px(), ACTIVATE_PX * WorldSelectController.ZOOM_STEP, 0.001,
			"wheel zoom reaches the world")

# --- the real views behind the seam ---
# The same controller over WorldView2D and WorldView3D, asked only through the
# seam: the tile the view reports is the tile the thresholds read, and the
# player's framing comes back exactly.

func _real_view_round_trip(view: WorldView) -> void:
	var player := view.capture_framing()
	_c.attach_world_view(view, _sub_area_tiles)
	_c.enter_selection_mode()
	_zoom_to_px(view.segment_zoom_activate_px())
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "segment mode at the view's own threshold")
	assert_almost_eq(view.on_screen_tile_px(), view.segment_zoom_activate_px(), 0.01,
			"the view shows the tile the threshold measured")
	_zoom_to_px((view.segment_zoom_activate_px() + view.segment_zoom_deactivate_px()) / 2.0)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "held inside the band")
	_zoom_to_px(view.segment_zoom_deactivate_px() - 0.1)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "released below it")
	assert_eq(view.capture_framing(), player, "the player's framing is back")

func test_the_2d_view_behind_the_seam() -> void:
	var camera := Camera2D.new()
	camera.zoom = Vector2(2.0, 2.0)
	_real_view_round_trip(WorldView2D.new(camera))
	camera.free()

func test_the_3d_view_behind_the_seam() -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(1280, 720)
	vp.own_world_3d = true
	add_child_autofree(vp)
	var rig := CameraRig3D.new()
	vp.add_child(rig)
	rig.set_pitch(SimulationConstants.CAMERA_PITCH_MIN_DEG)
	_real_view_round_trip(WorldView3D.new(rig))

# --- touch: a pinch drives the same thresholds (C56) ---

func _pinch_until(mode: WorldSelectController.Mode, factor: float) -> Array[float]:
	var seen: Array[float] = []
	for _i: int in 40:
		_c.zoom_by_factor(factor)
		seen.append(_c.tile_px())
		if _c.mode == mode:
			break
	return seen

func test_a_pinch_crosses_the_views_thresholds_with_hysteresis(p = use_parameters(PROFILES)) -> void:
	_use_profile(p)
	_c.enter_selection_mode()
	var spread := WorldSelectController.ZOOM_STEP * 1.01
	var going_in := _pinch_until(WorldSelectController.Mode.SEGMENT, spread)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "pinching out reaches segment mode")
	assert_gte(going_in.back(), p[0], "at or above the activate size")
	assert_lt(going_in[going_in.size() - 2], p[0], "and not one step before it")
	var going_out := _pinch_until(WorldSelectController.Mode.WORLD, 1.0 / spread)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "pinching in leaves it")
	assert_lt(going_out.back(), p[1], "only below the deactivate size")
	assert_gte(going_out[going_out.size() - 2], p[1], "never inside the band")

# --- segment hover highlight (PRD rules 8-9) ---

const HOVER_ROAD := { "id": "road", "tiles": [[0, 0], [1, 0]] }
const HOVER_MEADOW := { "id": "meadow", "tiles": [[5, 5], [6, 5]] }
const HOVER_DANGEROUS_TILES: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0)]

# Hover over `HOVER_ROAD` at x < 100, `HOVER_MEADOW` at x < 200, else nothing.
func _attach_hover_picker() -> void:
	_c.attach_hover_picker(
			func(at: Vector2) -> Dictionary:
				if at.x < 100.0:
					return HOVER_ROAD
				return HOVER_MEADOW if at.x < 200.0 else {},
			func(coord: Vector2i) -> bool: return HOVER_DANGEROUS_TILES.has(coord))

func _enter_segment_mode_with_picker() -> void:
	_attach_hover_picker()
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)

func _motion(at: Vector2) -> InputEventMouseMotion:
	var ev := InputEventMouseMotion.new()
	ev.position = at
	return ev

func test_hover_highlights_dangerous_only() -> void:
	_enter_segment_mode_with_picker()
	var changes: Array = []
	_c.hover_highlight_changed.connect(func(tiles: Array) -> void: changes.append(tiles.size()))
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	assert_eq(_c.hover_tiles, HOVER_DANGEROUS_TILES, "a dangerous segment's tiles are highlighted")
	_c._gui_input(_motion(Vector2(150.0, 0.0)))
	assert_eq(_c.hover_tiles.size(), 0, "a segment of plain terrain highlights nothing")
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	_c._gui_input(_motion(Vector2(300.0, 0.0)))
	assert_eq(_c.hover_tiles.size(), 0, "no segment under the cursor highlights nothing")
	assert_eq(changes, [2, 0, 2, 0], "the signal fires on change only")

func test_hover_does_nothing_in_world_view() -> void:
	_attach_hover_picker()
	_c.enter_selection_mode()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	assert_eq(_c.hover_tiles.size(), 0, "world view has no segment highlight")

func test_hover_clears_on_leaving_segment_mode() -> void:
	_enter_segment_mode_with_picker()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	_zoom_to_px(DEACTIVATE_PX - 1.0)
	assert_eq(_c.mode, WorldSelectController.Mode.WORLD, "precondition: left segment mode")
	assert_eq(_c.hover_tiles.size(), 0, "the highlight clears on exit from segment mode")

func test_hover_clears_on_escape() -> void:
	_enter_segment_mode_with_picker()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	_c._unhandled_input(ev)
	assert_eq(_c.hover_tiles.size(), 0, "Escape clears the highlight")

# --- hover tooltip (cached connectivity label) ---

const TOOLTIP_LABEL := "High fragmentation"

func _attach_label_source() -> Array:
	var reads: Array = []
	_c.attach_hover_label(func(segment_id: String) -> String:
		reads.append(segment_id)
		return TOOLTIP_LABEL)
	return reads

func test_tooltip_label_shows_for_highlighted_segment() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	assert_eq(_c.hover_label, TOOLTIP_LABEL)

func test_tooltip_absent_when_nothing_highlighted() -> void:
	_enter_segment_mode_with_picker()
	var reads := _attach_label_source()
	_c._gui_input(_motion(Vector2(150.0, 0.0)))
	assert_eq(_c.hover_label, "", "plain terrain has no tooltip")
	_c._gui_input(_motion(Vector2(300.0, 0.0)))
	assert_eq(_c.hover_label, "", "no segment has no tooltip")
	assert_eq(reads.size(), 0, "the label source is only read for a highlighted segment")

func test_tooltip_absent_without_label_source_or_score() -> void:
	_enter_segment_mode_with_picker()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	assert_eq(_c.hover_label, "", "no label source attached")
	_c.attach_hover_label(func(_id: String) -> String: return "")
	_c._gui_input(_motion(Vector2(60.0, 0.0)))
	assert_eq(_c.hover_label, "", "an unscored segment shows no tooltip")

func test_tooltip_reads_label_for_the_segment_id() -> void:
	_enter_segment_mode_with_picker()
	var reads := _attach_label_source()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	assert_eq(reads, ["road"])

func test_tooltip_clears_with_the_highlight() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	_c._gui_input(_motion(Vector2(300.0, 0.0)))
	assert_eq(_c.hover_label, "", "moving off the segment drops the tooltip")
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	_zoom_to_px(DEACTIVATE_PX - 1.0)
	assert_eq(_c.hover_label, "", "leaving segment mode drops the tooltip")
	_enter_segment_mode_again()
	_c._gui_input(_motion(Vector2(50.0, 0.0)))
	var ev := InputEventKey.new()
	ev.keycode = KEY_ESCAPE
	ev.pressed = true
	_c._unhandled_input(ev)
	assert_eq(_c.hover_label, "", "Escape drops the tooltip")

func _enter_segment_mode_again() -> void:
	_zoom_to_px(ACTIVATE_PX)

func test_tooltip_uses_text_scale_sizes() -> void:
	assert_eq(WorldSelectController.tooltip_font_size(), TextScale.size(TextScale.SMALL))
	TextScale.set_step(TextScale.STEPS.size() - 1)
	assert_eq(WorldSelectController.tooltip_font_size(), TextScale.size(TextScale.SMALL),
			"follows the live step")
	assert_gt(WorldSelectController.tooltip_font_size(), TextScale.SMALL)
	TextScale.set_step(0)

func test_tooltip_rect_follows_cursor_and_stays_on_screen() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c.size = Vector2(400.0, 300.0)
	var text := Vector2(100.0, 20.0)
	assert_eq(_c.tooltip_rect(text), Rect2(), "no label, no rect")
	_c._gui_input(_motion(Vector2(50.0, 40.0)))
	var rect := _c.tooltip_rect(text)
	assert_eq(rect.position, Vector2(50.0, 40.0) + WorldSelectController.TOOLTIP_OFFSET)
	assert_eq(rect.size, text + WorldSelectController.TOOLTIP_PADDING * 2.0)
	_c._gui_input(_motion(Vector2(95.0, 290.0)))
	rect = _c.tooltip_rect(text)
	assert_true(Rect2(Vector2.ZERO, _c.size).encloses(rect), "clamped inside the control")

func test_hover_colour_is_distinct_from_overlay_and_ghosts() -> void:
	var taken: Array[Color] = [
		ConnectivityOverlay.COLOR_FRAGMENTED, ConnectivityOverlay.COLOR_CONNECTED,
		WorldRenderer.COLOR_BUILD_CHOSEN, WorldRenderer.COLOR_BUILD_HOVER_VALID,
		WorldRenderer.COLOR_BUILD_HOVER_INVALID, WorldRenderer.COLOR_HOTSPOT,
		WorldRenderer.COLOR_COMPLETED_CROSSING]
	for other: Color in taken:
		assert_false(WorldRenderer.COLOR_SEGMENT_HOVER.is_equal_approx(other))

# --- hover summary and text scale (C30) ---

const SEGMENTS := {
	"s7_a": { "id": "s7_a", "sub_area_id": 7 },
	"s7_b": { "id": "s7_b", "sub_area_id": 7 },
	"s8_a": { "id": "s8_a", "sub_area_id": 8 },
}

func _attach_summary() -> void:
	_c.attach_summary_source(SEGMENTS, func(id: int) -> int: return 1 if id == 7 else 0)

func after_all() -> void:
	TextScale.set_step(0)

func test_summary_for_unlocked_sub_area_counts_segments_and_crossings() -> void:
	_attach_summary()
	assert_eq(_c.summary_text(7),
			"Central Canadian Rockies\n2 segments · 1 existing crossing")

func test_summary_for_locked_sub_area_shows_name_and_locked_note() -> void:
	_attach_summary()
	var text := _c.summary_text(8)
	assert_true(text.begins_with("Peace River Break\n"), "name leads")
	assert_string_contains(text, "Locked")
	assert_false(text.contains("segment"), "a locked area reveals no counts")

func test_summary_without_a_source_counts_zero() -> void:
	assert_eq(_c.summary_text(7), "Central Canadian Rockies\n0 segments · 0 existing crossings")

func test_card_at_finds_the_card_under_the_cursor() -> void:
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	var rect: Rect2 = _c._card_layout()["rects"][8]
	assert_eq(_c.card_at(rect.get_center()), 8)
	assert_eq(_c.card_at(Vector2(1.0, 1.0)), 0, "off the grid hits nothing")

func test_hover_sets_and_clears_hovered_card() -> void:
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	var rect: Rect2 = _c._card_layout()["rects"][7]
	_c.update_hover(rect.get_center())
	assert_eq(_c._hovered_card_id, 7)
	_c.update_hover(Vector2(1.0, 1.0))
	assert_eq(_c._hovered_card_id, 0)

func test_cards_fit_the_viewport_at_every_text_scale_step() -> void:
	var many := {}
	for id: int in range(1, 13):
		many[id] = { "id": id, "name": "Sub-area number %d with a long name" % id }
	_c.setup(many)
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	for step: int in TextScale.STEPS.size():
		TextScale.set_step(step)
		var bounds := Rect2(Vector2.ZERO, _c.size)
		for rect: Rect2 in _c._card_layout()["rects"].values():
			assert_true(bounds.encloses(rect), "card inside viewport at step %d" % step)

func _real_sub_areas() -> Dictionary:
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/sub_areas.json"))
	var records: Dictionary = {}
	for record: Dictionary in parsed["sub_areas"]:
		records[int(record["id"])] = record
	return records

func test_every_card_name_sits_inside_its_card_at_every_text_scale_step() -> void:
	var records: Dictionary = _real_sub_areas()
	_c.setup(records)
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	var font: Font = ThemeDB.fallback_font
	for step: int in TextScale.STEPS.size():
		TextScale.set_step(step)
		var font_size: int = TextScale.size(TextScale.SMALL)
		var rects: Dictionary = _c._card_layout()["rects"]
		for id: int in rects:
			var rect: Rect2 = rects[id]
			var label: String = String(records[id]["name"])
			var text_width: float = rect.size.x - WorldSelectController.CARD_TEXT_INSET * 2.0
			var full: Vector2 = font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, text_width, font_size, -1)
			var shown: Vector2 = font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, text_width, font_size, WorldSelectController.CARD_MAX_NAME_LINES)
			assert_eq(shown.y, full.y, "'%s' is cut by the line cap at step %d" % [label, step])
			var name_rect := Rect2(rect.position + Vector2.ONE * WorldSelectController.CARD_TEXT_INSET, Vector2(text_width, full.y))
			assert_true(rect.encloses(name_rect), "'%s' name %s spills out of its card %s at step %d" % [label, name_rect, rect, step])
	TextScale.set_step(0)

# --- map header copy (ATT-176) ---

func test_header_world_view_is_exact_approved_copy() -> void:
	_c.enter_selection_mode()
	_c.set_focused_sub_area(7)
	var expected: String = "Central Canadian Rockies — zoom in to pick a road to cross (%.1f px/tile) · Esc to exit" % _c.tile_px()
	assert_eq(_c._header_text(), expected, "world view header copy")

func test_header_segment_mode_is_exact_approved_copy() -> void:
	_enter_mid_zoom(true)
	_c.set_focused_sub_area(7)
	var expected: String = "Central Canadian Rockies — click a road to pick it (%.1f px/tile) · scroll or pinch to zoom · Esc to exit" % _c.tile_px()
	assert_eq(_c._header_text(), expected, "segment mode header copy")

func test_header_names_focused_area_in_both_modes() -> void:
	var name_text: String = "Central Canadian Rockies"
	_c.enter_selection_mode()
	_c.set_focused_sub_area(7)
	var world_header: String = _c._header_text()
	assert_true(world_header.contains(name_text), "world view header names the area")
	assert_true(world_header.contains("zoom in to pick a road"), "world view header says zoom in")
	_c.free()
	before_each()
	_enter_mid_zoom(true)
	_c.set_focused_sub_area(7)
	var segment_header: String = _c._header_text()
	assert_true(segment_header.contains(name_text), "segment mode header names the area")
	assert_true(segment_header.contains("click a road to pick it"), "segment mode header says click a road")

func test_header_keeps_px_tile_readout_and_esc_hint_in_both_modes() -> void:
	_enter_mid_zoom(false)
	var world_header: String = _c._header_text()
	assert_true(world_header.contains("(%.1f px/tile)" % _c.tile_px()), "world view header has the px/tile readout")
	assert_true(world_header.contains("Esc to exit"), "world view header has the Esc hint")
	_c.free()
	before_each()
	_enter_mid_zoom(true)
	var segment_header: String = _c._header_text()
	assert_true(segment_header.contains("(%.1f px/tile)" % _c.tile_px()), "segment header has the px/tile readout")
	assert_true(segment_header.contains("Esc to exit"), "segment header has the Esc hint")

# --- header zone (ATT-168) ---

var HEADER_WINDOW: Vector2i = WindowFixture.content_size()
## Shortest card that still holds a two-line name at the SMALL size.
const MIN_USABLE_CARD_HEIGHT := 40

# A real HUD and the controller in one content-size viewport, so the panels have the
# rectangles the player sees. The controller is wired the way Main wires it.
func _header_rig() -> Hud:
	var window := SubViewport.new()
	window.size = HEADER_WINDOW
	add_child_autofree(window)
	var hud := Hud.new()
	hud.setup_milestones({ "first_crossing_sub1": { "id": "first_crossing_sub1",
			"display_name": "First crossing", "is_capstone": false } })
	hud.set_clock(1, "fall", 3)
	hud.set_last_donation(250)
	window.add_child(hud)
	_c.free()
	_c = WorldSelectController.new()
	_c.setup(SUB_AREAS)
	_c.size = Vector2(HEADER_WINDOW)
	window.add_child(_c)
	autofree(_c)
	_c.attach_reserved_zones(hud.top_zone_rects)
	return hud

func _settle_header_rig(step: int, hud: Hud) -> void:
	TextScale.set_step(step)
	hud.apply_text_scale()
	await get_tree().process_frame
	await get_tree().process_frame

func test_header_zone_clears_both_hud_panels_at_every_text_scale_step() -> void:
	var hud: Hud = _header_rig()
	var view := Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW))
	_c.enter_selection_mode()
	for segment: bool in [false, true]:
		_c.set_zoom((ACTIVATE_PX + 4.0 if segment else 1.0) / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
		assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT if segment else WorldSelectController.Mode.WORLD)
		for step: int in TextScale.STEPS.size():
			await _settle_header_rig(step, hud)
			var zone: Rect2 = _c._card_layout()["header_rect"]
			var label := "step %d, mode %d" % [step, _c.mode]
			assert_false(zone.intersects(hud._clock_panel.get_global_rect()), "header clear of the clock panel, %s" % label)
			assert_false(zone.intersects(hud._resource_panel.get_global_rect()), "header clear of the budget panel, %s" % label)
			assert_true(view.encloses(zone), "header inside the window, %s" % label)
			assert_gt(zone.size.x, 0.0, "header has width, %s" % label)

func test_header_zone_sits_between_the_panels_not_at_a_fixed_position() -> void:
	var hud: Hud = _header_rig()
	_c.enter_selection_mode()
	await _settle_header_rig(0, hud)
	var zone: Rect2 = _c._card_layout()["header_rect"]
	assert_gte(zone.position.x, hud._clock_panel.get_global_rect().end.x, "starts right of the clock panel")
	assert_lte(zone.end.x, hud._resource_panel.get_global_rect().position.x, "ends left of the budget panel")

func test_header_text_wraps_inside_its_zone_at_every_text_scale_step() -> void:
	var hud: Hud = _header_rig()
	_c.enter_selection_mode()
	var font := ThemeDB.fallback_font
	for step: int in TextScale.STEPS.size():
		await _settle_header_rig(step, hud)
		var layout: Dictionary = _c._card_layout()
		var zone: Rect2 = layout["header_rect"]
		var text_h: float = font.get_multiline_string_size(layout["header"], HORIZONTAL_ALIGNMENT_CENTER,
				layout["header_width"], TextScale.size(TextScale.SMALL)).y
		assert_lte(float(layout["header_width"]) + Hud.PANEL_PADDING * 2.0, zone.size.x + 0.01, "text width fits the zone at step %d" % step)
		assert_lte(text_h + Hud.PANEL_PADDING * 2.0, zone.size.y + 0.01, "zone holds the wrapped text at step %d" % step)

func test_cards_fit_the_viewport_below_the_header_zone_at_every_text_scale_step() -> void:
	var hud: Hud = _header_rig()
	var many := {}
	for id: int in range(1, 13):
		many[id] = { "id": id, "name": "Sub-area number %d with a long name" % id }
	_c.setup(many)
	_c.enter_selection_mode()
	var bounds := Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW))
	for step: int in TextScale.STEPS.size():
		await _settle_header_rig(step, hud)
		var layout: Dictionary = _c._card_layout()
		var zone: Rect2 = layout["header_rect"]
		for rect: Rect2 in layout["rects"].values():
			assert_true(bounds.encloses(rect), "card inside viewport at step %d" % step)
			assert_gte(rect.position.y, zone.end.y, "card below the header zone at step %d" % step)

func test_no_card_meets_a_hud_panel_or_the_header_zone_at_every_text_scale_step() -> void:
	var hud: Hud = _header_rig()
	var many := {}
	for id: int in range(1, 13):
		many[id] = { "id": id, "name": "Sub-area number %d with a long name" % id }
	_c.setup(many)
	_c.enter_selection_mode()
	for step: int in TextScale.STEPS.size():
		await _settle_header_rig(step, hud)
		var layout: Dictionary = _c._card_layout()
		var zone: Rect2 = layout["header_rect"]
		var clock: Rect2 = hud._clock_panel.get_global_rect()
		var budget: Rect2 = hud._resource_panel.get_global_rect()
		var card_h: float = (layout["card_size"] as Vector2).y
		gut.p("step %d: card %s" % [step, layout["card_size"]])
		assert_gte(card_h, float(MIN_USABLE_CARD_HEIGHT), "cards stay usable at step %d" % step)
		for rect: Rect2 in layout["rects"].values():
			assert_false(rect.intersects(clock), "card %s meets the clock panel at step %d" % [rect, step])
			assert_false(rect.intersects(budget), "card %s meets the budget panel at step %d" % [rect, step])
			assert_false(rect.intersects(zone), "card %s meets the header zone at step %d" % [rect, step])

# The confirm panel (segment mode, open) must clear the HUD's clock and budget panels and the header zone.
func test_confirm_panel_clears_the_clock_budget_and_header_zone_at_every_text_scale_step() -> void:
	var hud: Hud = _header_rig()
	var confirm := ConfirmPanel.new()
	_c.get_parent().add_child(confirm)
	autofree(confirm)
	confirm.attach(_c)
	confirm.attach_reserved_zones(func() -> Array[Rect2]:
		var zones: Array[Rect2] = hud.top_zone_rects()
		zones.append(_c.header_zone_rect())
		return zones)
	_c.enter_selection_mode()
	_c.set_zoom((ACTIVATE_PX + 4.0) / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
	assert_eq(_c.mode, WorldSelectController.Mode.SEGMENT, "precondition: segment mode")
	confirm.open({ "id": "s7_trans_canada_bow_a", "sub_area_id": 7,
			"label": "Trans-Canada Hwy, Bow Valley sector A",
			"connectivity_note": "Splits two forest patches; a full span reconnects them." }, 9000, 300, 4)
	assert_true(confirm.is_open, "precondition: panel open")
	for step: int in TextScale.STEPS.size():
		await _settle_header_rig(step, hud)
		confirm.apply_text_scale()
		await get_tree().process_frame
		var box: Rect2 = confirm._panel_box.get_global_rect()
		var margin: float = ConfirmPanel.ZONE_MARGIN * 0.5   # half the margin: slack for font differences
		assert_false(box.intersects(hud._clock_panel.get_global_rect().grow(margin)), "confirm panel %s meets the clock panel at step %d" % [box, step])
		assert_false(box.intersects(hud._resource_panel.get_global_rect().grow(margin)), "confirm panel %s meets the budget panel at step %d" % [box, step])
		assert_false(box.intersects(_c.header_zone_rect().grow(margin)), "confirm panel %s meets the header zone at step %d" % [box, step])
		assert_true(Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW)).encloses(box), "confirm panel inside the window at step %d" % step)
		assert_true(Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW)).encloses(confirm._confirm_button.get_global_rect()), "Confirm on screen at step %d" % step)
		assert_true(Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW)).encloses(confirm._cancel_button.get_global_rect()), "Cancel on screen at step %d" % step)
	TextScale.set_step(0)

# With no HUD panels in the way the confirm panel stays centred in the window.
func test_confirm_panel_stays_centred_when_nothing_is_in_the_way() -> void:
	var window := SubViewport.new()
	window.size = HEADER_WINDOW
	add_child_autofree(window)
	var confirm := ConfirmPanel.new()
	window.add_child(confirm)
	confirm.attach_reserved_zones(func() -> Array[Rect2]: return [Rect2(0.0, 0.0, 100.0, 40.0)])
	confirm.open({ "id": "s7_x", "sub_area_id": 7, "label": "Road" }, 9000, 300, 0)
	await get_tree().process_frame
	var box: Rect2 = confirm._panel_box.get_global_rect()
	assert_almost_eq(box.get_center().x, HEADER_WINDOW.x * 0.5, 1.0, "centred horizontally")
	assert_almost_eq(box.get_center().y, HEADER_WINDOW.y * 0.5, 1.0, "centred vertically")

# A clock panel wider than the headless font gives (the real font's case, ATT-184):
# the box must move clear of it, not sit under it.
func test_confirm_panel_clears_a_clock_panel_that_reaches_into_the_centred_box() -> void:
	var window := SubViewport.new()
	window.size = HEADER_WINDOW
	add_child_autofree(window)
	var confirm := ConfirmPanel.new()
	window.add_child(confirm)
	var wide_clock := Rect2(12.0, 12.0, float(HEADER_WINDOW.x) * 0.5, 480.0)
	confirm.attach_reserved_zones(func() -> Array[Rect2]: return [wide_clock])
	confirm.open({ "id": "s7_x", "sub_area_id": 7, "label": "Road" }, 9000, 300, 0)
	await get_tree().process_frame
	var box: Rect2 = confirm._panel_box.get_global_rect()
	assert_false(box.intersects(wide_clock.grow(ConfirmPanel.ZONE_MARGIN * 0.5)), "box %s clear of the wide clock" % box)
	assert_true(Rect2(Vector2.ZERO, Vector2(HEADER_WINDOW)).encloses(box), "box inside the window")

# --- touch (C45): every hover fact has a tap or long-press path ---------------

func _screen_touch(at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var e := InputEventScreenTouch.new()
	e.position = at
	e.pressed = pressed
	return e

func test_a_long_press_shows_the_segment_highlight_and_label() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c.inspect_at(Vector2(50.0, 0.0))
	assert_eq(_c.hover_tiles, HOVER_DANGEROUS_TILES, "highlight, as hover shows it")
	assert_eq(_c.hover_label, TOOLTIP_LABEL, "connectivity label, as hover shows it")
	assert_true(_c.is_touch_inspect())

func test_the_long_press_label_sits_above_the_finger_and_on_screen() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c.size = Vector2(400.0, 300.0)
	var text := Vector2(100.0, 20.0)
	_c.inspect_at(Vector2(60.0, 200.0))
	var rect := _c.tooltip_rect(text)
	assert_almost_eq(rect.end.y, 200.0 - WorldSelectController.TOUCH_TOOLTIP_CLEARANCE, 0.001,
			"wholly above the finger, with room for the fingertip")
	_c.inspect_at(Vector2(10.0, 10.0))
	assert_true(Rect2(Vector2.ZERO, _c.size).encloses(_c.tooltip_rect(text)), "clamped")

func test_a_touch_tooltip_flips_below_the_finger_near_the_top() -> void:
	var box := Vector2(200.0, 96.0)
	var above := WorldSelectController.touch_tooltip_position(Vector2(300.0, 400.0), box)
	assert_almost_eq(above.y + box.y, 400.0 - WorldSelectController.TOUCH_TOOLTIP_CLEARANCE, 0.001)
	var below := WorldSelectController.touch_tooltip_position(Vector2(300.0, 60.0), box)
	assert_almost_eq(below.y, 60.0 + WorldSelectController.TOUCH_TOOLTIP_CLEARANCE, 0.001,
			"no room above: below the finger, never on it")

func test_a_tap_in_segment_mode_picks_the_road_and_drops_the_label() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	var clicks: Array = []
	_c.segment_clicked.connect(func(at: Vector2) -> void: clicks.append(at))
	_c.inspect_at(Vector2(50.0, 0.0))
	_c.tap_at(Vector2(50.0, 0.0))
	assert_eq(clicks, [Vector2(50.0, 0.0)], "as a click does")
	assert_eq(_c.hover_label, "")

func test_a_pinch_or_drag_drops_what_a_finger_put_up() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c.inspect_at(Vector2(50.0, 0.0))
	_c.end_touch_inspect()
	assert_eq(_c.hover_tiles.size(), 0)
	_c.inspect_at(Vector2(50.0, 0.0))
	var before := _c.zoom
	_c.zoom_by_factor(WorldSelectController.ZOOM_STEP * 1.01)
	assert_gt(_c.zoom, before, "a spread zooms in")
	assert_eq(_c.hover_label, "")

func test_mouse_hover_after_a_touch_goes_back_to_the_cursor_offsets() -> void:
	_enter_segment_mode_with_picker()
	_attach_label_source()
	_c.size = Vector2(400.0, 300.0)
	_c.inspect_at(Vector2(50.0, 0.0))
	_c._gui_input(_motion(Vector2(50.0, 40.0)))
	assert_false(_c.is_touch_inspect())
	assert_eq(_c.tooltip_rect(Vector2(10, 10)).position,
			Vector2(50.0, 40.0) + WorldSelectController.TOOLTIP_OFFSET)

func test_a_tap_pins_a_card_summary_and_a_second_tap_takes_it_down() -> void:
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	var rects: Dictionary = _c._card_layout()["rects"]
	var seven: Vector2 = (rects[7] as Rect2).get_center()
	var eight: Vector2 = (rects[8] as Rect2).get_center()
	_c.tap_at(seven)
	assert_eq(_c._hovered_card_id, 7, "the summary tooltip shows")
	_c.tap_at(eight)
	assert_eq(_c._hovered_card_id, 8, "tapping another card moves it")
	_c.tap_at(eight)
	assert_eq(_c._hovered_card_id, 0, "a second tap on the same card dismisses it")
	_c.tap_at(seven)
	_c.tap_at(Vector2(1.0, 1.0))
	assert_eq(_c._hovered_card_id, 0, "a tap off the grid dismisses it")

func test_a_long_press_on_a_card_shows_its_summary() -> void:
	_c.size = Vector2(WindowFixture.content_size())
	_c.enter_selection_mode()
	var rect: Rect2 = _c._card_layout()["rects"][8]
	_c.inspect_at(rect.get_center())
	assert_eq(_c._hovered_card_id, 8)

func test_touches_go_to_the_router_and_emulated_clicks_pick_nothing() -> void:
	_c.enter_selection_mode()
	_zoom_to_px(ACTIVATE_PX)
	var routed: Array = []
	_c.attach_touch_router(func(e: InputEvent) -> void: routed.append(e))
	var clicks: Array = []
	_c.segment_clicked.connect(func(at: Vector2) -> void: clicks.append(at))
	_c._gui_input(_screen_touch(Vector2(300.0, 200.0), true))
	var emulated := _mouse_button(MOUSE_BUTTON_LEFT)
	emulated.position = Vector2(300.0, 200.0)
	emulated.device = InputEvent.DEVICE_ID_EMULATION
	_c._gui_input(emulated)
	assert_eq(routed.size(), 1, "the touch went to the router")
	assert_eq(clicks.size(), 0, "the click emulated from it picked no road")

func test_leaving_selection_clears_touch_inspect() -> void:
	_enter_segment_mode_with_picker()
	_c.inspect_at(Vector2(50.0, 0.0))
	_c.exit_selection_mode()
	assert_false(_c.is_touch_inspect())
