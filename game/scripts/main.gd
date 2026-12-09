## Phase 1 playable root. Loads the Bow Valley tutorial sub-area, runs the
## Simulation, shows placeholder visuals, and lets the player build an overpass
## via build mode (press B for the tutorial segment, or open the
## crossing-location-selection map with M and confirm a segment there — both
## converge on the same build-mode flow). Demonstrates the core loop: watch
## animals risk the road, build the crossing, watch them cross safely.
class_name Main
extends Node2D

const TUTORIAL_SUB_AREA := 7
const TUTORIAL_SEGMENT := "s7_trans_canada_bow_a"
## v0.1.0 scope (roadmap Phase 2, 2026-07-29; infrastructure.json
## `available_in_v1`): overpass is the only crossing type shipped, so build
## mode has no type selector yet. Add one when underpass/corridor ship.
const BUILD_CROSSING_TYPE := "overpass"
## The hint id (hints.json) that opening the map or build mode dismisses.
const FIRST_STEP_HINT_ID := "first_step"
## A tile on the tutorial highway: a sample point for tests. The opening view frames the whole
## play area instead (`_frame_play_area`), because the loaded sub-area is not centred on it.
const CAMERA_FOCUS_COORD := Vector2i(13, 6)
## The largest a tile reads on screen in the opening view, flat-to-flat. 48 px is
## the 2D view's 24 px tile at the 2x camera zoom it has always opened at.
const CAMERA_TILE_PX := 48.0
## The smallest the opening view makes a tile: where the play area does not fit, the view stays
## readable and centred on it rather than shrinking it to a speck. 24 px is the 2D view's 1x.
const CAMERA_TILE_PX_MIN := 24.0
const WORLD_SELECT_SCENE := preload("res://scenes/ui/WorldSelectMap.tscn")
const CROSSING_CUE := preload("res://assets/audio/crossing_chime.wav")
## The milestone celebration reuses the crossing chime, a fifth higher (no new audio asset).
const MILESTONE_CHIME_PITCH := 1.5
## In-game shortcut to the credits/attributions overlay. Reachable from the
## title screen too; duplicated here so the licence notices are never more than
## one keypress away from wherever the player actually is (ADR 0017).
const CREDITS_KEY := KEY_F1
## Quick save / quick load (architecture §7). Keyboard shortcuts rather than
## menu items because v0.1.0 has no pause menu — the Phase 4 UI supersedes
## these. They exist now so the save round-trip is reachable in an actual build
## instead of living only in the test suite.
const QUICKSAVE_KEY := KEY_F5
const QUICKLOAD_KEY := KEY_F9
## Signal Chase, the radio-telemetry minigame (minigame-ideas Batch 2 item 2).
## A keyboard shortcut for the same reason as the credits: v0.1.0 has no menu
## to hang it from. F2 is free; F1/F5/F9/B/M/Enter/Escape are taken.
const TELEMETRY_KEY := KEY_F2
## Snowpack Survey, the wolverine den-site minigame (minigame-ideas Batch 2
## item 5). Same reasoning: a shortcut until there is a menu. F3 is free.
const SNOWPACK_KEY := KEY_F3
## The Info panel, where information products are bought and read (roadmap Phase 3,
## decision logged 2026-10-16). `I` rather than F4: a Mac laptop needs fn for F-keys.
const INFO_KEY := KEY_I
## CanvasLayer order, lowest first. A later-added layer at the same index gets
## input first, so the map (added lazily, after the HUD) swallowed every click
## meant for the HUD's "Got it" button; the HUD sits above the map instead. Its
## other controls ignore the mouse, so clicks still reach the map. The modals
## stay above the HUD, in their old relative order.
const MAP_LAYER := 1
const HUD_LAYER := 2
const CREDITS_LAYER := 3
const TELEMETRY_LAYER := 4
const SNOWPACK_LAYER := 5
const INFO_LAYER := 6
const PAUSE_LAYER := 7

var sim: Simulation
## The 2D renderer, or null when the 3D one was chosen.
var _renderer: WorldRenderer
## The 3D renderer (`--renderer=3d`), or null in 2D.
var _renderer_3d: WorldRenderer3D
## The player's world camera (2D view). Only `_view` touches it after setup.
var _camera: Camera2D
## The orbit camera (3D view). Only `_view` frames it; Main gates its input.
var _rig: CameraRig3D
## The one seam to the world view (ADR 0023): tile positions, picking and
## framing all go through it. The world-select controller frames it at segment
## zoom and hands the player's framing back unchanged on the way out (ADR 0021).
var _view: WorldView
## Which renderer `--renderer=` asked for (WorldView.RENDERER_*), read once in `_ready`.
var renderer_choice := WorldView.DEFAULT_RENDERER
## Set before Main enters the tree to pick a renderer without a launch option
## (the boot test does). Empty reads `--renderer=` as usual.
var renderer_override := ""
var _world_select: WorldSelectController
var _overlay: ConnectivityOverlay
var _confirm_panel: ConfirmPanel
var _cue_player: AudioStreamPlayer
var _milestone_player: AudioStreamPlayer
var _debug: Node
var _crossed_pending := 0
var _coalesce_timer := 0.0

## Build-review B4: the current in-progress span selection, or null when the
## player is not in build mode. Nothing is written to `sim.infrastructure`
## until confirm succeeds — see `build_mode.gd`.
var _build_mode: BuildMode = null
## Build-review C1: the on-screen message channel + crossing-cue flash,
## mirroring `_log()` so player feedback is visible in a windowed export.
var _hud: Hud
var _credits: CreditsScreen
var _telemetry: TelemetryMinigame
var _snowpack: SnowpackMinigame
var _info_panel: InformationPanel
var _pause_menu: PauseMenu
## The speed the pause menu found, so Resume puts it back.
var _speed_before_menu := TimeController.SPEED_1X
## What the device needs from the layout (C46): compact, touch and safe-area insets.
var _layout := PhoneLayout.Profile.new()
## The framing `_frame_play_area` last set. While the camera still matches it the player has not
## moved it, so a window change may frame again.
var _auto_framing: Dictionary = {}
var _toolbar: Toolbar
var _hint_coach: HintCoach
## The one input router (C45): touch, and the mouse's left button and motion,
## become select / inspect / pan / zoom / rotate / tilt / cancel intents here,
## and this node sends each to whichever screen owns input. Not an autoload:
## only Main and, through Main, the world-select screen ever feed it.
var _router: InputRouter

func _ready() -> void:
	_debug = get_node_or_null("/root/Debug")
	# Idempotent; covers launching Main directly (the title screen applies it in a normal boot).
	WindowFloor.apply(get_window())
	sim = Simulation.new()
	sim.name = "Simulation"
	add_child(sim)
	sim.load_world(TUTORIAL_SUB_AREA, _registries(), randi())

	# The one place the renderer choice is read (ADR 0023: 3D behind a flag,
	# 2D the default until parity).
	renderer_choice = renderer_override if not renderer_override.is_empty() \
			else WorldView.renderer_from_args(LaunchArgs.user_args())

	if PerfProbe.enabled():
		add_child(PerfProbe.new())

	_overlay = ConnectivityOverlay.new()
	_overlay.setup(sim.world, sim.graph, _sub_area_segments(TUTORIAL_SUB_AREA))
	if renderer_choice == WorldView.RENDERER_3D:
		_build_3d_view()
	else:
		_build_2d_view()
	_build_input_router()

	_cue_player = AudioStreamPlayer.new()
	_cue_player.stream = CROSSING_CUE
	add_child(_cue_player)

	_milestone_player = AudioStreamPlayer.new()
	_milestone_player.stream = CROSSING_CUE
	_milestone_player.pitch_scale = MILESTONE_CHIME_PITCH
	add_child(_milestone_player)

	# Screen-space, so it survives camera pan/zoom — same reason WorldSelectMap
	# and ConfirmPanel live under a CanvasLayer rather than as plain children.
	var hud_layer := CanvasLayer.new()
	hud_layer.layer = HUD_LAYER
	add_child(hud_layer)
	_hud = Hud.new()
	hud_layer.add_child(_hud)
	_hud.set_budget(sim.economy.budget)
	_hud.setup_milestones(_registries()["milestones"])

	# Same layer as the HUD (bottom-left vs the HUD's top-left); the toolbar hides
	# itself under every overlay, see `_update_toolbar`.
	_toolbar = Toolbar.new()
	hud_layer.add_child(_toolbar)
	_toolbar.add_crossing_pressed.connect(_on_toolbar_add_crossing_pressed)
	_toolbar.info_pressed.connect(_on_toolbar_info_pressed)

	# Own CanvasLayer above the HUD's: the credits overlay is a modal that must
	# cover the message channel and build readout, not sit beside them.
	var credits_layer := CanvasLayer.new()
	credits_layer.layer = CREDITS_LAYER
	add_child(credits_layer)
	_credits = CreditsScreen.new()
	credits_layer.add_child(_credits)

	# Same arrangement as the credits: its own CanvasLayer above the HUD, and
	# modal while open (see `_unhandled_input`).
	var telemetry_layer := CanvasLayer.new()
	telemetry_layer.layer = TELEMETRY_LAYER
	add_child(telemetry_layer)
	_telemetry = TelemetryMinigame.new()
	telemetry_layer.add_child(_telemetry)

	var snowpack_layer := CanvasLayer.new()
	snowpack_layer.layer = SNOWPACK_LAYER
	add_child(snowpack_layer)
	_snowpack = SnowpackMinigame.new()
	snowpack_layer.add_child(_snowpack)

	var info_layer := CanvasLayer.new()
	info_layer.layer = INFO_LAYER
	add_child(info_layer)
	_info_panel = InformationPanel.new()
	info_layer.add_child(_info_panel)
	_info_panel.setup(sim.information, sim.economy, sim.active_sub_area_id)

	# The pause menu is the on-screen twin of the F-keys and the text-size keys, above every other
	# screen, and modal like them.
	var pause_layer := CanvasLayer.new()
	pause_layer.layer = PAUSE_LAYER
	add_child(pause_layer)
	_pause_menu = PauseMenu.new()
	pause_layer.add_child(_pause_menu)
	_pause_menu.action_pressed.connect(_on_pause_menu_action_pressed)
	_pause_menu.closed.connect(_on_pause_menu_closed)
	_hud.menu_pressed.connect(_open_pause_menu)
	_hud.build_confirm_pressed.connect(_on_hud_build_confirm_pressed)
	_hud.build_cancel_pressed.connect(_on_hud_build_cancel_pressed)

	# Speed changes (from the HUD or a loaded save) all land here; the sim owns the speed.
	_hud.time_speed_selected.connect(_on_hud_time_speed_selected)
	sim.time.time_speed_changed.connect(_hud.set_time_speed)
	_hud.set_time_speed(sim.time_scale)

	_hint_coach = HintCoach.new()
	_hint_coach.hint_shown.connect(_on_hint_coach_hint_shown)
	_hint_coach.hint_cleared.connect(_hud.clear_hint)
	_hud.hint_dismissed.connect(_hint_coach.dismiss)
	_overlay.overlay_shown.connect(_hint_coach.notify.bind(HintCoach.EVENT_OVERLAY_SHOWN))

	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.crossing_completed.connect(_on_crossing_completed)
		bus.animal_crossed.connect(_on_animal_crossed)
		bus.budget_changed.connect(_on_budget_changed)
		bus.season_changed.connect(_on_event_bus_season_changed)
		bus.donation_received.connect(_on_donation_received)
		bus.milestone_reached.connect(_on_milestone_reached)

	_apply_layout()
	get_window().size_changed.connect(_apply_layout)
	# Framed through the view, after the layout knows the insets: the hex basis is sheared, so
	# raw `coord * TILE_PX` frames the wrong place (fixed 2026-07-19).
	_frame_play_area()

	# "Tutorial loaded" is asserted verbatim by tools/smoke_boot.sh — keep it
	# leading this line.
	if _layout.touch:
		_log("Tutorial loaded. Tap Menu, then Tutorial crossing, to build the Bow Valley overpass. " \
				+ "Tap Add crossing for the world map, Info for information. Menu saves and loads.")
	else:
		_log("Tutorial loaded. Press B to build the Bow Valley overpass. " \
				+ "Press M for the world map. Press F1 for credits. " \
				+ "F2 for Signal Chase, F3 for Snowpack Survey. I for information. F5 saves, F9 loads.")

	# Continue from the title screen: the menu leaves the chosen slot here.
	if not SaveManager.pending_load_path.is_empty():
		var pending := SaveManager.pending_load_path
		SaveManager.pending_load_path = ""
		_load_from(pending)
	else:
		_hint_coach.notify(HintCoach.EVENT_GAME_STARTED)

## The 2D view: the placeholder circle renderer, the overlay over it, a Camera2D.
func _build_2d_view() -> void:
	_renderer = WorldRenderer.new()
	_renderer.sim = sim
	add_child(_renderer)
	add_child(_overlay)   # draws over the renderer; hidden until segment mode
	_camera = Camera2D.new()
	add_child(_camera)
	_view = WorldView2D.new(_camera)

## The 3D view (`--renderer=3d`): hex prisms and agents under an orbit camera
## kept over the loaded sub-area. The UI's CanvasLayers draw over it unchanged.
func _build_3d_view() -> void:
	_renderer_3d = WorldRenderer3D.new()
	_renderer_3d.name = "World3D"
	_renderer_3d.sim = sim
	add_child(_renderer_3d)
	_rig = CameraRig3D.new()
	_rig.name = "CameraRig3D"
	add_child(_rig)
	_view = WorldView3D.new(_rig, _renderer_3d.terrain)
	(_view as WorldView3D).bound_to(sim.world.all_coords())
	# The connectivity overlay keeps its signals, state and cached scores (they
	# drive hints and the heat), but its 2D drawing is parked under a hidden
	# layer; WorldOverlays3D draws the heat on the terrain.
	_renderer_3d.connectivity_overlay = _overlay
	var parked := CanvasLayer.new()
	parked.name = "Overlay2DParked"
	parked.visible = false
	add_child(parked)
	parked.add_child(_overlay)

## Create the input router and connect its intents.
func _build_input_router() -> void:
	_router = InputRouter.new()
	_router.selected.connect(_on_input_router_selected)
	_router.inspected.connect(_on_input_router_inspected)
	_router.panned.connect(_on_input_router_panned)
	_router.zoomed.connect(_on_input_router_zoomed)
	_router.rotated.connect(_on_input_router_rotated)
	_router.tilted.connect(_on_input_router_tilted)
	_router.cancelled.connect(_on_input_router_cancelled)

## The input router, for tests and for later items' on-screen controls.
func input_router() -> InputRouter:
	return _router

## Feed `event` to the router now. The world-select screen calls this for the
## touches it receives, since it stops them before `_unhandled_input`.
func _route_touch(event: InputEvent) -> void:
	_router.feed(event, Time.get_ticks_msec())

## Where the player is pointing: the mouse, or after a finger the last
## long-press (a finger leaves no hover behind it).
func _pointer_position() -> Vector2:
	if _router != null and _router.last_input_was_touch:
		return _router.last_inspect_position
	return get_viewport().get_mouse_position()

## A tap or click. On the map a tap picks a road or pins a card (its clicks
## reach it directly); in build mode it toggles the tile under it.
func _on_input_router_selected(screen_position: Vector2, from_touch: bool) -> void:
	if _modal_open():
		return
	if _selection_active():
		if from_touch:
			_world_select.tap_at(screen_position)
		return
	if _build_mode != null:
		_try_toggle_build_tile(screen_position)

## A long-press (the mouse's hover is read each frame in `_process`, as before).
## On the map it shows the road's highlight and label or a card's summary; in
## build mode `_pointer_position` now answers this point, so the tile preview
## and running cost show for it.
func _on_input_router_inspected(screen_position: Vector2, from_touch: bool) -> void:
	if not from_touch or _modal_open():
		return
	if _selection_active():
		_world_select.inspect_at(screen_position)

func _on_input_router_panned(screen_delta: Vector2) -> void:
	if _modal_open():
		return
	if _selection_active():
		_world_select.end_touch_inspect()
		return
	_view.pan_by(screen_delta)

func _on_input_router_zoomed(factor: float, screen_centre: Vector2) -> void:
	if _modal_open():
		return
	if _selection_active():
		_world_select.zoom_by_factor(factor)
		return
	_view.zoom_by(factor, screen_centre)

func _on_input_router_rotated(radians: float) -> void:
	if not _modal_open() and not _selection_active():
		_view.rotate_by(radians)

func _on_input_router_tilted(screen_dy: float) -> void:
	if not _modal_open() and not _selection_active():
		_view.tilt_by(screen_dy)

## A two-finger tap backs out, as Escape does: the map first, then build mode.
func _on_input_router_cancelled() -> void:
	if _modal_open():
		return
	if _selection_active():
		_world_select.exit_selection_mode()
	elif _build_mode != null:
		_cancel_build()

## The world view in use, 2D or 3D.
func world_view() -> WorldView:
	return _view

## Set `property` on whichever renderer is drawing (both carry the same
## build-preview and hover properties).
func _set_on_renderer(property: StringName, value: Variant) -> void:
	if _renderer != null:
		_renderer.set(property, value)
	if _renderer_3d != null:
		_renderer_3d.set(property, value)

func _registries() -> Dictionary:
	var r := get_node_or_null("/root/SpeciesRegistry")
	return {
		"tiles": r.tiles, "species": r.species, "infrastructure": r.infrastructure,
		"segments": r.segments, "biome_groups": r.biome_groups, "milestones": r.milestones,
	}

## The registry's segment records belonging to one sub-area.
func _sub_area_segments(sub_area_id: int) -> Array:
	var out: Array = []
	for seg: Dictionary in _registries()["segments"].values():
		if int(seg.get("sub_area_id", -1)) == sub_area_id:
			out.append(seg)
	return out

func _unhandled_input(event: InputEvent) -> void:
	# Text size works everywhere, so it is checked before the modal guards: the
	# Info panel, credits and minigames each pass keys they do not own through.
	if event is InputEventKey and event.pressed and not event.echo \
			and _apply_text_size_key(event):
		get_viewport().set_input_as_handled()
		return
	# The credits overlay is modal. Swallow everything while it is up rather
	# than relying on _unhandled_input ordering between it and this node —
	# otherwise Escape would cancel a build behind the screen the player is
	# actually looking at, and clicks would fall through to segment picking.
	if _credits != null and _credits.is_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_credits.close()
		get_viewport().set_input_as_handled()
		return
	# The minigame is modal in exactly the same way. It handles its own keys
	# in its `_unhandled_input` (which runs before this node's); anything it
	# did not claim is swallowed here rather than reaching build mode.
	if _telemetry != null and _telemetry.is_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_telemetry.close()
		get_viewport().set_input_as_handled()
		return
	if _snowpack != null and _snowpack.is_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_snowpack.close()
		get_viewport().set_input_as_handled()
		return
	if _pause_menu != null and _pause_menu.is_open:
		if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			_pause_menu.close()
		get_viewport().set_input_as_handled()
		return
	# Time keys work under the Info panel and in build mode, but after the guards
	# above: the minigames own Space and the digits while they are open.
	if event is InputEventKey and event.pressed and not event.echo \
			and not event.ctrl_pressed and not event.meta_pressed and not event.alt_pressed \
			and _hud.handle_time_key(event.keycode):
		get_viewport().set_input_as_handled()
		return
	if _info_panel != null and _info_panel.is_open:
		if event is InputEventKey and event.pressed \
				and (event.keycode == KEY_ESCAPE or event.keycode == INFO_KEY):
			_info_panel.close()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and event.keycode == CREDITS_KEY:
		_credits.open()
	elif event is InputEventKey and event.pressed and not event.echo \
			and event.keycode == INFO_KEY:
		_open_info_panel()
	elif event is InputEventKey and event.pressed and event.keycode == TELEMETRY_KEY:
		_telemetry.start(randi())
	elif event is InputEventKey and event.pressed and event.keycode == SNOWPACK_KEY:
		_snowpack.start(randi())
	elif event is InputEventKey and event.pressed and event.keycode == QUICKSAVE_KEY:
		_quick_save()
	elif event is InputEventKey and event.pressed and event.keycode == QUICKLOAD_KEY:
		_quick_load()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_B:
		_enter_build_mode(TUTORIAL_SEGMENT, TUTORIAL_SUB_AREA)
	elif event is InputEventKey and event.pressed and event.keycode == KEY_M:
		_try_open_world_select()
	elif event is InputEventKey and event.pressed \
			and (event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER):
		if _build_mode != null:
			_confirm_build()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if _build_mode != null:
			_cancel_build()
	else:
		# Touch and the left button go through the router; its `selected` intent
		# toggles a build tile on release, and only if the press did not drag.
		# Segment picking arrives via the world-select controller's
		# `segment_clicked`, not here: that screen consumes its own clicks.
		_router.feed(event, Time.get_ticks_msec())

# --- text size ---------------------------------------------------------------

## Step the text size for a Ctrl+= / Ctrl+- / Ctrl+0 press, save it and say so on
## the HUD. Returns true if the key was a text-size shortcut (even at the end of
## the range, where the step does not move).
func _apply_text_size_key(event: InputEventKey) -> bool:
	return _apply_text_size_action(GameSettings.text_size_action(event.keycode, event.ctrl_pressed))

## Step the text size by `action`, save it and say so on the HUD. The keys and the pause menu's
## buttons both come here. Returns false for NONE.
func _apply_text_size_action(action: GameSettings.TextSizeAction) -> bool:
	match action:
		GameSettings.TextSizeAction.LARGER:
			TextScale.step_up()
		GameSettings.TextSizeAction.SMALLER:
			TextScale.step_down()
		GameSettings.TextSizeAction.RESET:
			TextScale.set_step(GameSettings.RESET_STEP)
		_:
			return false
	GameSettings.new().save_text_scale_step(TextScale.step())
	_hud.show_message(GameSettings.text_size_label(TextScale.factor()))
	return true

# --- save / load (architecture §7, ADR 0005/0014) ---------------------------

## Fold the simulation's mutable state into GameState and write the slot. The
## simulation owns the population records and completed crossings; GameState
## owns the clock, economy and progression — `to_dict()` only sees the whole
## §14 shape once both halves are in it.
func _quick_save() -> void:
	var error := _save_to(SaveManager.slot_path(SaveManager.QUICKSAVE_SLOT))
	if error == "no_game_state":
		return
	if error.is_empty():
		_log("Game saved.")
	else:
		_log("Save failed — " + error)

## Autosave on each season change. Writes only the autosave slot, so the player's
## quick save is never overwritten; a failed write is a HUD message, not a crash.
func _autosave() -> void:
	var error := _save_to(SaveManager.autosave_path())
	if error == "no_game_state":
		return
	if error.is_empty():
		_log("Autosaved.")
	else:
		_log("Autosave failed — " + error)

## Save to the lifecycle slot when the OS pauses, unfocuses or closes the app.
## Synchronous on purpose: the process may be suspended or killed right after.
func _notification(what: int) -> void:
	if SaveManager.is_lifecycle_notification(what) and sim != null:
		_lifecycle_save()

## Write the lifecycle slot; quiet on success, logged on failure.
func _lifecycle_save() -> void:
	var error := _save_to(SaveManager.lifecycle_path())
	if not error.is_empty() and error != "no_game_state":
		_log("Lifecycle save failed — " + error)

## Fold the simulation into GameState and write it to `path`. Returns SaveManager's
## error string ("" on success), or "no_game_state" when there is no GameState.
func _save_to(path: String) -> String:
	var game_state := get_node_or_null("/root/GameState")
	if game_state == null:
		return "no_game_state"
	var world_state: Dictionary = sim.save_state()
	game_state.active_sub_area_id = int(world_state["active_sub_area_id"])
	game_state.patches = world_state["patches"]
	game_state.crossings = world_state["crossings"]
	game_state.milestones = world_state["milestones"]
	var information_state: Dictionary = world_state["information"]
	game_state.information["areas_revealed"] = information_state["areas_revealed"]
	game_state.information["products_by_area"] = information_state["products_by_area"]
	var economy_state: Dictionary = world_state["economy"]
	game_state.budget = int(economy_state["budget"])
	game_state.last_donation = int(economy_state["last_donation"])
	game_state.time_speed = float(world_state["time_speed"])
	var clock_state: Dictionary = world_state["clock"]
	game_state.year = int(clock_state["year"])
	game_state.season = String(clock_state["season"])
	game_state.day_of_season = int(clock_state["day_of_season"])
	return SaveManager.save(game_state.to_dict(), path)

## Read the slot, apply it to GameState, then rebuild the simulation from it.
## Nothing is mutated until the file has parsed and migrated cleanly, so a
## corrupt save leaves the running game exactly as it was.
func _quick_load() -> void:
	_load_from(SaveManager.slot_path(SaveManager.QUICKSAVE_SLOT))

## Load the save at `path` (quick load, or Continue from the title screen).
func _load_from(path: String) -> void:
	var game_state := get_node_or_null("/root/GameState")
	if game_state == null:
		return
	var data: Dictionary = SaveManager.load_save(path)
	if data.is_empty():
		_log("No save to load.")
		return
	if not game_state.from_dict(data):
		_log("That save can't be read by this version of the game.")
		return
	if _build_mode != null:
		_exit_build_mode()   # the span being placed belongs to the world being replaced
	_reset_crossing_window()   # crossings counted in the old world must not show in the first cue
	sim.restore_state({
		"active_sub_area_id": game_state.active_sub_area_id,
		"patches": game_state.patches,
		"crossings": game_state.crossings,
		"economy": { "budget": game_state.budget, "last_donation": game_state.last_donation },
		"information": game_state.information,
		"milestones": game_state.milestones,
		"time_speed": game_state.time_speed,
		"clock": { "year": game_state.year, "season": game_state.season, "day_of_season": game_state.day_of_season },
	}, _registries(), randi())
	# `restore_state` builds a fresh WorldData and ConnectivityGraph, so anything
	# holding the previous pair is now pointing at a dead world. The renderer
	# reads `sim.world` every frame and needs nothing; the overlay cached both at
	# setup and has to be re-pointed.
	_overlay.setup(sim.world, sim.graph, _sub_area_segments(sim.active_sub_area_id))
	if _view is WorldView3D:
		(_view as WorldView3D).bound_to(sim.world.all_coords())   # the 3D renderer rebuilds itself
	_frame_play_area()
	# `restore` announces nothing, so refresh the HUD's ledger labels by hand.
	_hud.set_budget(sim.economy.budget)
	_hud.set_last_donation(sim.economy.last_donation)
	_info_panel.setup(sim.information, sim.economy, sim.active_sub_area_id)   # new world, new manager
	_log("Game loaded.")

## How forgiving segment picking is: a click within this many hex steps of a
## segment's tiles selects it (helps hit 1-wide river/road corridors).
const SEGMENT_PICK_RADIUS := 1

## Segment-mode click: pick the segment under the cursor and open the
## confirmation panel. Real per-segment hit-testing over the loaded sub-area's
## authored map — the click maps to a world point through the camera the player
## sees, the point to a tile, the tile to a segment.
##
## Reached from `WorldSelectController.segment_clicked`. Roadmap Phase 2,
## decision logged 2026-08-06 stops all map-screen clicks; that now applies to
## world view only, because at segment zoom (ADR 0021) the map is the live world
## and shares this camera's coordinate space.
func _try_select_segment(screen_position: Vector2) -> void:
	if _world_select == null or _world_select.mode != WorldSelectController.Mode.SEGMENT:
		return
	if _confirm_panel.is_open:
		return
	var seg: Dictionary = _pick_segment_at(screen_position)
	if seg.is_empty():
		return
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.segment_selected.emit(String(seg["id"]), int(seg["sub_area_id"]))
	_confirm_panel.open(seg, sim.economy.budget, _cheapest_crossing_tile_cost(),
			_crossings_on_segment(String(seg["id"])))

## Completed crossings on `segment_id`, counted from InfrastructureManager.
func _crossings_on_segment(segment_id: String) -> int:
	var count := 0
	for crossing: Dictionary in sim.infrastructure.crossings():
		if String(crossing["segment_id"]) == segment_id:
			count += 1
	return count

## The cost of one tile of the cheapest crossing type shipped in v0.1.0
## (`available_in_v1`), read from the registry. The confirm panel's gate asks
## "can the player afford any crossing at all", so one tile of the cheapest.
func _cheapest_crossing_tile_cost() -> int:
	var cheapest := -1
	for record: Dictionary in _registries()["infrastructure"].values():
		if not bool(record.get("available_in_v1", false)):
			continue
		var cost := int(record["cost_per_tile"])
		if cheapest < 0 or cost < cheapest:
			cheapest = cost
	return maxi(cheapest, 0)

## Resolve a screen position to a segment of the loaded sub-area, or {}.
## Picking is scoped to the rendered (loaded) sub-area, and resolved through the
## world view, so it is the tile the player is looking at.
func _pick_segment_at(screen_position: Vector2) -> Dictionary:
	var segs: Array = _sub_area_segments(sim.active_sub_area_id)
	if segs.is_empty():
		return {}
	var id: String = SegmentPicker.segment_at_screen_point(
			segs, _view, screen_position, SEGMENT_PICK_RADIUS, sim.active_sub_area_id)
	if id.is_empty():
		return {}
	return _registries()["segments"].get(id, {})

## True for an impassable or hazardous tile of the loaded world (PRD rule 8).
func _is_dangerous_tile(coord: Vector2i) -> bool:
	return sim.world.is_impassable(coord) or sim.world.is_hazardous(coord)

func _on_hover_highlight_changed(tiles: Array) -> void:
	var hover: Array[Vector2i] = []
	hover.assign(tiles)
	_set_on_renderer(&"segment_hover_tiles", hover)

## The construction step: confirm hands over the exact (segment, sub_area).
func _on_confirm_panel_confirmed(segment_id: String, sub_area_id: int) -> void:
	_world_select.exit_selection_mode(false)   # hand-off to construction, not a cancel
	if sub_area_id != sim.active_sub_area_id:
		# v0.1.0 scope decision (roadmap Phase 2, 2026-07-29): this build ships
		# Bow Valley only. Confirming outside it is refused, not broken — the
		# UI should never route here since only sub-area 7 starts unlocked.
		_log("Sub-area %d is locked — v0.1.0 is scoped to Bow Valley (sub-area %d) only." \
				% [sub_area_id, TUTORIAL_SUB_AREA])
		return
	_enter_build_mode(segment_id, sub_area_id)

# --- build mode (build-review B4, ADR 0016) ---------------------------------

## Enter build mode over `segment_id`: the player now clicks individual
## dangerous tiles of the segment to assemble a span, sees a live ghost
## preview and running cost, and confirms with Enter or cancels with Escape.
## Reachable two ways — the KEY_B tutorial shortcut (always targets the Bow
## Valley segment) and the confirm-panel hand-off (targets whatever segment
## was selected on the world map) — both converge here.
func _enter_build_mode(segment_id: String, _sub_area_id: int) -> void:
	if _build_mode != null:
		return
	if _world_select != null and _world_select.mode != WorldSelectController.Mode.INACTIVE:
		return   # selection mode owns input until it hands off via confirm
	var seg: Dictionary = _registries()["segments"].get(segment_id, {})
	if seg.is_empty():
		return
	var infra_record: Dictionary = _registries()["infrastructure"].get(BUILD_CROSSING_TYPE, {})
	_build_mode = BuildMode.new()
	_build_mode.setup(sim.world, sim.infrastructure, seg, BUILD_CROSSING_TYPE,
			int(infra_record.get("cost_per_tile", 0)))
	_set_on_renderer(&"build_mode", _build_mode)
	_set_on_renderer(&"information", sim.information)
	_set_on_renderer(&"hotspot_area_id", sim.active_sub_area_id)
	_update_build_status_label()
	_hint_coach.dismiss_if_current(FIRST_STEP_HINT_ID)
	_hint_coach.notify(HintCoach.EVENT_BUILD_MODE_OPENED)
	if _layout.touch:
		_log("Build mode — tap tiles across the corridor, then Confirm or Cancel.")
	else:
		_log("Build mode — click tiles across the corridor. Enter to confirm, Escape to cancel.")

func _try_toggle_build_tile(screen_position: Vector2) -> void:
	var coord: Vector2i = _view.screen_to_tile(screen_position)
	_build_mode.toggle(coord)
	_update_build_status_label()

## Confirm attempts completion with the exact predicate `try_complete()` will
## itself enforce (`BuildMode.is_valid()` wraps the same ADR 0016 static
## check), so a "valid" preview can never be refused here. An invalid
## selection is refused in place — build mode stays open — with the reason
## surfaced in both the log and the status label.
func _confirm_build() -> void:
	if not _build_mode.is_valid():
		var reason := _build_mode.rejection_reason()
		_log("Can't build yet — " + reason)
		_update_build_status_label()
		return
	var cost: int = _build_mode.running_cost()
	if not sim.economy.can_afford(cost):
		# Refused in place, like an invalid span: build mode stays open so the
		# player can trim the selection.
		_log("Can't build yet — $%d short (costs $%d, budget $%d)." \
				% [cost - sim.economy.budget, cost, sim.economy.budget])
		_update_build_status_label()
		return
	if sim.build_crossing(_build_mode.segment_id, _build_mode.crossing_type, _build_mode.chosen_tiles()):
		_log("Overpass complete — the highway is now a safe crossing.")
	_exit_build_mode()

func _cancel_build() -> void:
	_log("Build cancelled.")
	_exit_build_mode()

func _exit_build_mode() -> void:
	_build_mode = null
	_set_on_renderer(&"build_mode", null)
	_set_on_renderer(&"information", null)
	_hud.clear_build_status()

## Refresh the cost/status readout — called on every hover move and toggle
## so the running cost is never stale (ADR 0016 "Negative": the UI must
## surface running cost so the bill is never a surprise).
func _update_build_status_label() -> void:
	if _build_mode == null:
		return
	var text := "Build %s — %d tile(s) selected, $%d — budget $%d" % [
			_build_mode.crossing_type, _build_mode.chosen_count(), _build_mode.running_cost(),
			sim.economy.budget]
	if _build_mode.chosen_count() > 0 and not _build_mode.is_valid():
		text += "  (%s)" % _build_mode.rejection_reason()
	_hud.set_build_status(text)

## The M key and the toolbar's Add crossing button: open selection unless a
## build is already in progress.
func _try_open_world_select() -> void:
	if _build_mode == null:
		_open_world_select()

## Fit every screen to the device (C46) and again whenever the window changes size: the dp-based
## canvas, the compact layout below the breakpoint, the safe-area insets, the 44 pt touch targets.
## Centre the play area (the loaded sub-area) in the visible rect: the viewport less the
## safe-area insets. Runs at load, after a sub-area change and, until the player has moved the
## camera, when the window or insets change (a phone settles its size after the first frame).
func _frame_play_area() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var insets := _layout.insets
	var visible := Rect2(Vector2(insets.left, insets.top),
			viewport_size - Vector2(insets.left + insets.right, insets.top + insets.bottom))
	_view.frame_play_area(sim.world.all_coords(), visible, viewport_size,
			CAMERA_TILE_PX_MIN, CAMERA_TILE_PX)
	_auto_framing = _view.capture_framing()

func _apply_layout() -> void:
	_layout = PhoneLayout.apply(get_window())
	_hud.set_layout(_layout)
	_toolbar.set_layout(_layout)
	_info_panel.set_layout(_layout)
	_telemetry.set_layout(_layout)
	_snowpack.set_layout(_layout)
	_pause_menu.set_layout(_layout)
	if _confirm_panel != null:
		_confirm_panel.set_layout(_layout)
	if _world_select != null:
		_world_select.set_layout(_layout)
	if _layout.touch:
		PhoneLayout.enforce_touch_targets(self)
	if _view != null and not _auto_framing.is_empty() and _view.capture_framing() == _auto_framing:
		_frame_play_area()   # untouched since it was framed: follow the new window

## What the device needs from the layout right now, for tests.
func layout_profile() -> PhoneLayout.Profile:
	return _layout

## The on-screen twin of every keyboard shortcut, by shortcut name, for tests. Each is a Button
## that does what its key does.
func shortcut_twins() -> Dictionary:
	var twins: Dictionary = {}
	var speeds: Dictionary = _hud.speed_buttons()
	twins["Space"] = speeds[TimeController.PAUSED]
	twins["1"] = speeds[TimeController.SPEED_1X]
	twins["2"] = speeds[TimeController.SPEED_2X]
	twins["3"] = speeds[TimeController.SPEED_4X]
	twins["F1"] = _pause_menu.buttons()["credits"]
	twins["F2"] = _pause_menu.buttons()["telemetry"]
	twins["F3"] = _pause_menu.buttons()["snowpack"]
	twins["F5"] = _pause_menu.buttons()["save"]
	twins["F9"] = _pause_menu.buttons()["load"]
	twins["B"] = _pause_menu.buttons()["tutorial"]
	twins["M"] = _toolbar.add_crossing_button()
	twins["I"] = _toolbar.info_button()
	twins["Enter"] = _hud.build_buttons()[0]
	twins["Escape"] = _hud.build_buttons()[1]
	twins["Ctrl+="] = _pause_menu.buttons()["text_larger"]
	twins["Ctrl+-"] = _pause_menu.buttons()["text_smaller"]
	twins["Ctrl+0"] = _pause_menu.buttons()["text_reset"]
	return twins

## The Menu button's action: pause the clock and open the pause menu.
func _open_pause_menu() -> void:
	if _pause_menu.is_open or _modal_open():
		return
	_speed_before_menu = sim.time_scale
	sim.time.set_speed(TimeController.PAUSED)
	_pause_menu.open()

func _on_pause_menu_closed() -> void:
	sim.time.set_speed(_speed_before_menu)

func _on_hud_build_confirm_pressed() -> void:
	if _build_mode != null:
		_confirm_build()

func _on_hud_build_cancel_pressed() -> void:
	if _build_mode != null:
		_cancel_build()

## A pause-menu entry. Text size keeps the menu open so the change shows; everything else closes
## it first, so the clock resumes and the result (a toast, a screen) is what the player sees.
func _on_pause_menu_action_pressed(action: String) -> void:
	match action:
		"text_larger":
			_apply_text_size_action(GameSettings.TextSizeAction.LARGER)
			return
		"text_smaller":
			_apply_text_size_action(GameSettings.TextSizeAction.SMALLER)
			return
		"text_reset":
			_apply_text_size_action(GameSettings.TextSizeAction.RESET)
			return
	_pause_menu.close()
	match action:
		"save":
			_quick_save()
		"load":
			_quick_load()
		"credits":
			_credits.open()
		"telemetry":
			_telemetry.start(randi())
		"snowpack":
			_snowpack.start(randi())
		"tutorial":
			_enter_build_mode(TUTORIAL_SEGMENT, TUTORIAL_SUB_AREA)

## The I key and the toolbar's Info button.
func _open_info_panel() -> void:
	_info_panel.open()

## A speed picked on the HUD row or with a time key; pausing touches nothing else.
func _on_hud_time_speed_selected(multiplier: float) -> void:
	sim.time.set_speed(multiplier)

func _on_toolbar_add_crossing_pressed() -> void:
	_try_open_world_select()

func _on_toolbar_info_pressed() -> void:
	_open_info_panel()

## True while any modal overlay (credits, a minigame, the Info panel) is open.
func _modal_open() -> bool:
	return (_credits != null and _credits.is_open) \
			or (_telemetry != null and _telemetry.is_open) \
			or (_snowpack != null and _snowpack.is_open) \
			or (_info_panel != null and _info_panel.is_open) \
			or (_pause_menu != null and _pause_menu.is_open)

func _selection_active() -> bool:
	return _world_select != null and _world_select.mode != WorldSelectController.Mode.INACTIVE

func _update_toolbar() -> void:
	_toolbar.update_visibility(_modal_open(), _selection_active())

## Open the crossing-location-selection map (lazily instanced on first use).
## Reached from the M key and the toolbar's Add crossing button (PRD rule 1).
func _open_world_select() -> void:
	_hint_coach.dismiss_if_current(FIRST_STEP_HINT_ID)
	if _world_select == null:
		_world_select = WORLD_SELECT_SCENE.instantiate()
		var layer := CanvasLayer.new()
		layer.layer = MAP_LAYER
		layer.add_child(_world_select)
		add_child(layer)
		_overlay.attach(_world_select)
		_world_select.attach_world_view(_view, _sub_area_tiles)
		_world_select.attach_corridor_map(CorridorMap.load_file())
		_world_select.attach_reserved_zones(_hud.top_zone_rects)
		_world_select.segment_clicked.connect(_try_select_segment)
		_world_select.attach_hover_picker(_pick_segment_at, _is_dangerous_tile)
		_world_select.attach_summary_source(_registries()["segments"], _crossings_in_sub_area)
		_world_select.hover_highlight_changed.connect(_on_hover_highlight_changed)
		_world_select.attach_touch_router(_route_touch)
		_confirm_panel = ConfirmPanel.new()
		_confirm_panel.attach(_world_select)
		_confirm_panel.attach_reserved_zones(_confirm_panel_reserved_zones)
		_confirm_panel.confirmed.connect(_on_confirm_panel_confirmed)
		layer.add_child(_confirm_panel)
		_world_select.set_layout(_layout)
		_confirm_panel.set_layout(_layout)
		if _layout.touch:
			PhoneLayout.enforce_touch_targets(layer)
	if _world_select.mode == WorldSelectController.Mode.INACTIVE:
		_world_select.enter_selection_mode()
		if _layout.touch:
			_log("Crossing location selection — pinch to zoom in, then tap a road to cross.")
		else:
			_log("Crossing location selection — zoom in to pick a road to cross, Escape to exit.")

## The rectangles the confirm panel stays clear of: the HUD's clock and budget
## panels and the map header zone, in screen pixels.
func _confirm_panel_reserved_zones() -> Array[Rect2]:
	var zones: Array[Rect2] = _hud.top_zone_rects()
	zones.append(_world_select.header_zone_rect())
	return zones

## Completed crossings in one sub-area, for the world-select hover summary.
func _crossings_in_sub_area(sub_area_id: int) -> int:
	var count := 0
	for c: Dictionary in sim.infrastructure.crossings():
		if int(c["sub_area_id"]) == sub_area_id:
			count += 1
	return count

## The tiles of a sub-area, for the world-select view to frame. Only the loaded
## sub-area exists as a live world — v0.1.0 is Bow Valley only, the one sub-area
## that starts unlocked — so every id frames the loaded world.
func _sub_area_tiles(_sub_area_id: int) -> Array:
	return sim.world.all_coords()

func _on_animal_crossed(_crossing_id: String, _species_id: String) -> void:
	_crossed_pending += 1
	# A fixed window: only the first pending crossing starts the clock. Resetting
	# it on every crossing made this a trailing debounce that never fired under
	# steady crossings (ATT-173).
	if _coalesce_timer <= 0.0:
		_coalesce_timer = SimulationConstants.CROSSING_FEEDBACK_COALESCE_SECONDS

## Advance the crossing-cue window by `delta` real seconds. Returns the count to
## announce when the window ends (and clears it), else 0.
func _advance_crossing_window(delta: float) -> int:
	if _coalesce_timer <= 0.0:
		return 0
	_coalesce_timer -= delta
	if _coalesce_timer > 0.0:
		return 0
	_coalesce_timer = 0.0
	var count := _crossed_pending
	_crossed_pending = 0
	return count

## Drop any pending crossing count, e.g. when the world is replaced by a load.
func _reset_crossing_window() -> void:
	_crossed_pending = 0
	_coalesce_timer = 0.0

func _on_budget_changed(new_balance: int) -> void:
	_hud.set_budget(new_balance)

func _on_donation_received(amount: int, _breakdown: Dictionary) -> void:
	_hud.set_last_donation(amount)
	_hint_coach.notify(HintCoach.EVENT_DONATION_RECEIVED)

func _on_crossing_completed(_segment_id: String, _crossing_type: String, _sub_area_id: int) -> void:
	_hint_coach.notify(HintCoach.EVENT_CROSSING_COMPLETED)

## A milestone fired: banner and a higher-pitched chime. Both are fire-and-forget, so input and the clock are untouched.
func _on_milestone_reached(milestone_id: String, is_capstone: bool) -> void:
	_hud.celebrate_milestone(milestone_id, is_capstone)
	_milestone_player.play()

func _on_hint_coach_hint_shown(_hint_id: String, text: String) -> void:
	_hud.show_hint(text)

func _on_event_bus_season_changed(_new_season: String) -> void:
	_sync_calendar()
	_autosave()

## Push the sim clock to the HUD calendar. Cheap enough to call every frame,
## which is how a day passing, or a load, reaches it.
func _sync_calendar() -> void:
	_hud.set_clock(sim.seasons.year, sim.seasons.season, sim.seasons.day_of_season)

func _process(delta: float) -> void:
	_update_toolbar()
	if _rig != null:
		# The camera keys and edge scroll stop under a modal or the map screen.
		_rig.input_enabled = not _modal_open() and not _selection_active()
		# A phone has no hovering mouse: its pointer rests at (0, 0), which reads as an edge.
		_rig.edge_scroll_enabled = not _router.last_input_was_touch and not OS.has_feature("mobile")
	if _modal_open():
		_router.reset()   # a modal swallows the release; never long-press under it
	else:
		_router.tick(Time.get_ticks_msec())
	_sync_calendar()
	_hud.set_milestones_reached(sim.milestones.reached, sim.milestones.capstone_reached)
	var crossed := _advance_crossing_window(delta)
	if crossed > 0:
		# The coalesced crossing cue: visual + audio together, once per
		# 2s window (Phase 1 exit criterion; wildlife-overpass-crossing PRD).
		_log("+%d crossed safely" % crossed)
		_cue_player.play()
		if _hud:
			_hud.show_crossing_cue(crossed)
	if _build_mode != null:
		_set_on_renderer(&"build_hover", _view.screen_to_tile(_pointer_position()))
		_update_build_status_label()

func _log(msg: String) -> void:
	if _debug:
		_debug.info(msg)
	if _hud:
		_hud.show_message(msg)
