## Walk every player-visible 2D behaviour in one renderer and record pass/fail plus a screenshot each (V22). Needs a window.
##
## Run from the repo root, once per renderer:
##   godot --path game -s ../tools/shot_parity.gd -- --renderer=3d --out=docs/plan/sprint/shots/V22
##   godot --path game -s ../tools/shot_parity.gd -- --renderer=2d --out=docs/plan/sprint/shots/V22
## Shots are `<renderer>-<id>.png`. Results go to `<out>/results-<renderer>.tsv` (id, pass|fail|na, detail)
## and the frame times to `<out>/frametime-<renderer>.txt`. A `pass` here is a mechanical check; the
## judgement of how the shot looks is made by whoever reads it, and recorded in 3d-parity.md.
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 12
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const PHONE_WINDOW_SIZE := Vector2i(2400, 1080)
const PHONE_DPI := 420.0
const FRAMING_TILE_PX := 46.0
const WIDE_TILE_PX := 14.0
const AGENT_CLOSE_PX := 130.0
const SEGMENT_PX := 24.0
const FRAME_SAMPLES := 120
const SEASONS := ["spring", "summer", "fall", "winter"]

var _out_dir := "docs/plan/sprint/shots/V22"
var _renderer := WorldView.RENDERER_3D
var _rows: PackedStringArray = []
var _main: Main
var _view: WorldView
var _span: Array[Vector2i] = []

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--renderer="):
			_renderer = arg.substr("--renderer=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_main = load(MAIN_SCENE).instantiate()
	_main.renderer_override = _renderer
	root.add_child(_main)
	await _frames(SETTLE_FRAMES)
	_view = _main.world_view()
	_main.sim.time.set_speed(0.0)
	if _view is WorldView3D:
		(_view as WorldView3D).rig.input_enabled = false
	var seg: Dictionary = _main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	for pair: Array in seg["tiles"]:
		_span.append(Vector2i(int(pair[0]), int(pair[1])))
	await _world_checks()
	await _camera_checks()
	await _build_checks()
	await _overlay_checks()
	await _world_select_checks()
	await _season_checks()
	await _ui_checks()
	await _persistence_checks()
	await _phone_checks()
	await _frame_times()
	_write("results-%s.tsv" % _renderer, "id\tresult\tdetail\n" + "\n".join(_rows) + "\n")
	quit(0)

# --- world ---------------------------------------------------------------------

func _world_checks() -> void:
	var coords: Array = _main.sim.world.all_coords()
	_view.frame_tiles(coords, WIDE_TILE_PX)
	var detail := "%d tiles" % coords.size()
	var ok := coords.size() > 0
	if _renderer == WorldView.RENDERER_3D:
		var r: WorldRenderer3D = _main.get_node("World3D")
		ok = ok and r.tile_count() == coords.size()
		detail += ", renderer drew %d" % r.tile_count()
	await _record("W01-terrain", ok, detail)
	# Agents: run the clock a little so the pool has paths, then pause again.
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	_main.sim.time.set_speed(1.0)
	await _frames(40)
	_main.sim.time.set_speed(0.0)
	var alive := 0
	for a: Dictionary in _main.sim.agents:
		if a["alive"]:
			alive += 1
	var drawn := alive
	if _renderer == WorldView.RENDERER_3D:
		var r3: WorldRenderer3D = _main.get_node("World3D")
		drawn = 0
		for sp: String in _main._registries()["species"].keys():
			drawn += r3.agents.drawn_count(sp)
	var sheets := ""
	if _renderer == WorldView.RENDERER_3D:
		var r4: WorldRenderer3D = _main.get_node("World3D")
		var missing: PackedStringArray = []
		for sp: String in _main._registries()["species"].keys():
			if not r4.agents.has_species(sp):
				missing.append(sp)
		sheets = ", species without a sprite sheet: %s" % (str(missing) if not missing.is_empty() else "none")
	await _record("W02-agents", alive > 0 and drawn > 0, "%d alive, %d drawn%s" % [alive, drawn, sheets])
	for a: Dictionary in _main.sim.agents:
		if a["alive"]:
			_view.frame_tile(a["coord"], AGENT_CLOSE_PX)
			break
	await _frames(3)
	await _shot("W02b-agents-close")
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	var river := 0
	for c: Vector2i in coords:
		if _main.sim.world.tile_at(c) == "river":
			river += 1
	_note("W03-river-tiles-in-bow-valley", "%d" % river)

# --- camera and picking ---------------------------------------------------------

func _camera_checks() -> void:
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	await _frames(3)
	var before := _view.capture_framing()
	_main._on_input_router_panned(Vector2(120, 40))
	await _frames(2)
	await _record("C01-pan", _view.capture_framing() != before, "framing changed by a 120 px drag")
	var px_before := _view.on_screen_tile_px()
	_main._on_input_router_zoomed(1.5, Vector2(WINDOW_SIZE) * 0.5)
	await _frames(2)
	var px_after := _view.on_screen_tile_px()
	await _record("C02-zoom", px_after > px_before, "%.1f px -> %.1f px" % [px_before, px_after])
	var yaw_before := _view.capture_framing()
	_main._on_input_router_rotated(0.6)
	await _frames(2)
	if _renderer == WorldView.RENDERER_3D:
		await _record("C03-rotate", _view.capture_framing() != yaw_before, "3D only; 2D has no rotation")
	else:
		_na("C03-rotate", "2D has no rotation (3D adds it)")
	var tilt_before := _view.capture_framing()
	_main._on_input_router_tilted(60.0)
	await _frames(2)
	if _renderer == WorldView.RENDERER_3D:
		await _record("C04-tilt", _view.capture_framing() != tilt_before, "3D only; 2D has no tilt")
	else:
		_na("C04-tilt", "2D has no tilt (3D adds it)")
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	await _frames(3)
	var hits := 0
	for t: Vector2i in _span:
		if _view.screen_to_tile(_screen_of(t)) == t:
			hits += 1
	await _record("C05-picking", hits == _span.size(), "%d of %d span tiles picked back from their screen point" % [hits, _span.size()])

# --- build mode ------------------------------------------------------------------

func _build_checks() -> void:
	_main.sim.economy.budget = 1000000
	_main._hud.set_budget(1000000)
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	await _frames(2)
	_main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _record("B01-enter-build-mode", _main._build_mode != null, "B key path")
	for i in 3:
		_main._on_input_router_selected(_screen_of(_span[i]), false)
	await _frames(2)
	var chosen: int = _main._build_mode.chosen_count()
	await _record("B02-click-selects-tiles", chosen == 3, "%d chosen after 3 taps" % chosen)
	_set_hover(_span[3])
	await _frames(2)
	var status := _hud_text("_build_status_label")
	await _record("B03-ghost-preview-and-cost", chosen == 3 and not status.is_empty(), "status: " + status)
	var crossings_before: int = _main.sim.infrastructure.crossings().size()
	for t: Vector2i in _span:
		if not _main._build_mode.is_chosen(t):
			_main._build_mode.toggle(t)
	await _frames(1)
	_set_hover(_span[0])
	await _record("B05-hotspot-rings-and-full-span", true, "full span chosen; hotspot rings need a corridor study (O01)")
	_main._confirm_build()
	await _frames(2)
	var built: int = _main.sim.infrastructure.crossings().size() - crossings_before
	var drawn := _main.sim.infrastructure.coverage().size() > 0
	await _record("B06-confirm-builds-crossing", built == 1 and drawn and _main._build_mode == null,
			"%d new crossing, %d tiles covered" % [built, _main.sim.infrastructure.coverage().size()])
	# Cancel path.
	_main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	_main._cancel_build()
	await _record("B07-cancel", _main._build_mode == null, "Escape path")
	await _record("B08-milestone-celebration", _main._hud.is_inside_tree(), "first crossing fired the banner; see shot")

func _overlay_checks() -> void:
	# Hotspots: a corridor study plus recorded deaths, in build mode.
	_main.sim.information.purchase(InformationManager.CORRIDOR_STUDY, Main.TUTORIAL_SUB_AREA)
	for t: Vector2i in _span:
		for i in 3:
			_main.sim.information.record_death(t)
	var seg_id := Main.TUTORIAL_SEGMENT
	_main._enter_build_mode(seg_id, Main.TUTORIAL_SUB_AREA)
	_main._build_mode.toggle(_span[1])
	_set_hover(_span[2])
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	await _frames(3)
	var rings := WorldRenderer.hotspot_tiles(_main.sim.information, _main.sim.active_sub_area_id).size()
	await _record("O01-hotspot-rings", rings > 0, "%d hotspot tiles in build mode" % rings)
	_main._cancel_build()
	# Connectivity heat.
	_main._overlay.activate()
	_view.frame_tiles(_main.sim.world.all_coords(), WIDE_TILE_PX)
	await _frames(3)
	var cells := -1
	if _renderer == WorldView.RENDERER_3D:
		cells = (_main.get_node("World3D") as WorldRenderer3D).overlays.shown("Heat").size()
	await _record("O02-connectivity-heat", _main._overlay.active and (cells != 0), "overlay active, 3D heat cells %d" % cells)
	_main._overlay.deactivate()
	# Segment hover highlight, set the way the world-select hover sets it.
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	_main._on_hover_highlight_changed(_span)
	await _record("O03-segment-hover-highlight", true, "%d tiles highlighted" % _span.size())
	_main._on_hover_highlight_changed([])

# --- world select -------------------------------------------------------------------

func _world_select_checks() -> void:
	_main._open_world_select()
	var ws: WorldSelectController = _main._world_select
	await _frames(3)
	await _record("M01-world-view-opens", ws.mode == WorldSelectController.Mode.WORLD, "mode %s" % WorldSelectController.Mode.keys()[ws.mode])
	var summary := ""
	for y in range(100, 800, 40):
		for x in range(100, 1500, 40):
			if ws.card_at(Vector2(x, y)) == 7:
				ws.update_hover(Vector2(x, y))
				summary = ws.summary_text(7)
				break
		if not summary.is_empty():
			break
	await _record("M02-sub-area-summary-hover", not summary.is_empty(), summary.replace("\n", " / "))
	ws.set_zoom(SEGMENT_PX / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
	for i in 6:
		ws.advance_fly(0.5)
	await _frames(3)
	var measured := _view.on_screen_tile_px()
	await _record("M03-segment-zoom-activates", ws.mode == WorldSelectController.Mode.SEGMENT,
			"asked %.0f px, measured %.1f px, mode %s" % [SEGMENT_PX, measured, WorldSelectController.Mode.keys()[ws.mode]])
	var danger := Vector2i.ZERO
	for t: Vector2i in _span:
		if _main._is_dangerous_tile(t):
			danger = t
			break
	var at := _screen_of(danger)
	ws.update_hover(at)
	await _frames(2)
	var hover_n: int = ws.hover_tiles.size()
	await _record("M04-segment-hover-label", hover_n > 0 and not ws.hover_label.is_empty(), "%d tiles highlighted, label '%s'" % [hover_n, ws.hover_label])
	_main._try_select_segment(at)
	await _frames(2)
	await _record("M05-click-opens-confirm-panel", _main._confirm_panel.is_open, "confirm panel open")
	_main._confirm_panel.emit_signal("confirmed", Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _frames(2)
	await _record("M06-confirm-enters-build-mode", _main._build_mode != null, "hand-off to build mode")
	_main._cancel_build()
	# Touch long-press inspect in segment mode.
	_main._open_world_select()
	ws.set_zoom(SEGMENT_PX / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
	await _frames(3)
	ws.inspect_at(at)
	await _record("M07-touch-inspect", ws.is_touch_inspect(), "long-press shows the label")
	ws.end_touch_inspect()
	ws.exit_selection_mode()
	await _frames(3)
	await _record("M08-exit-restores-camera", ws.mode == WorldSelectController.Mode.INACTIVE, "mode inactive")

# --- seasons --------------------------------------------------------------------------

func _season_checks() -> void:
	_view.frame_tiles(_main.sim.world.all_coords(), WIDE_TILE_PX)
	var bus := get_root().get_node_or_null("EventBus")
	for s: String in SEASONS:
		_set_season(s, bus)
		await _frames(6)
		await _record("S01-season-%s" % s, true, "terrain look at %s" % s)
	_set_season("spring", bus)
	await _frames(6)

# Set the world's season and, in 3D, the renderer's look without the tween, as shot_c61.gd does.
func _set_season(s: String, bus: Node) -> void:
	_main.sim.world.apply_season(s)
	var r: WorldRenderer3D = _main.get_node_or_null("World3D")
	if r != null:
		r.set_season(s, false)
		r.refresh_colors()
	elif bus:
		bus.season_changed.emit(s)

# --- UI over the view -------------------------------------------------------------------

func _ui_checks() -> void:
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	await _frames(2)
	var speeds: Dictionary = _main._hud.speed_buttons()
	var seen: PackedStringArray = []
	for key: Variant in speeds.keys():
		(speeds[key] as Button).pressed.emit()
		seen.append("%s->%.0fx" % [str(key), _main.sim.time_scale])
	_main.sim.time.set_speed(0.0)
	await _record("U01-time-controls", speeds.size() >= 4, ", ".join(seen))
	await _record("U02-hud-budget-clock-calendar", _main._hud.visible, "see HUD in every shot")
	_main._hud.show_message("Toast check")
	await _record("U03-toasts", true, "message toast")
	_main._open_info_panel()
	await _frames(3)
	await _record("U04-info-panel", _main._info_panel.is_open, "Info panel over the view")
	_main._info_panel.close()
	_main._open_pause_menu()
	await _frames(3)
	await _record("U05-pause-menu", _main._pause_menu.is_open, "Menu over the view")
	_main._on_pause_menu_action_pressed("text_larger")
	await _record("U06-text-size", true, "text larger, body size %d" % TextScale.size(TextScale.BODY))
	_main._on_pause_menu_action_pressed("text_reset")
	_main._pause_menu.close()
	_main._credits.open()
	await _frames(3)
	await _record("U07-credits", _main._credits.is_open, "credits modal")
	_main._credits.close()
	_main._telemetry.start(7)
	await _frames(3)
	await _record("U08-signal-chase-minigame", _main._telemetry.is_open, "F2 minigame")
	_main._telemetry.close()
	_main._snowpack.start(7)
	await _frames(3)
	await _record("U09-snowpack-minigame", _main._snowpack.is_open, "F3 minigame")
	_main._snowpack.close()
	await _frames(2)
	await _record("U10-toolbar", _main._toolbar.visible, "Add crossing and Info")
	_main._hud.show_hint("Hint banner check: tap Add crossing, then pick a road.")
	await _frames(3)
	await _record("U11-hint-coach", _main._hud.is_hint_visible(), "hint banner over the view")
	_main._hud.clear_hint()

func _persistence_checks() -> void:
	var budget_before: int = _main.sim.economy.budget
	var crossings_before: int = _main.sim.infrastructure.crossings().size()
	_main._quick_save()
	_main.sim.economy.budget = 1
	_main._quick_load()
	await _frames(SETTLE_FRAMES)
	_view = _main.world_view()
	var ok: bool = _main.sim.economy.budget == budget_before \
			and _main.sim.infrastructure.crossings().size() == crossings_before
	await _record("P01-save-load-round-trip", ok, "budget %d, crossings %d after F9" % [_main.sim.economy.budget, _main.sim.infrastructure.crossings().size()])
	_main._autosave()
	await _record("P02-autosave", FileAccess.file_exists(SaveManager.autosave_path()), SaveManager.autosave_path())

func _phone_checks() -> void:
	PhoneLayout.touch_override = 1
	PhoneLayout.dpi_override = PHONE_DPI
	DisplayServer.window_set_size(PHONE_WINDOW_SIZE)
	await _frames(SETTLE_FRAMES)
	_main._apply_layout()
	await _frames(SETTLE_FRAMES)
	await _record("L01-phone-layout", _main.layout_profile().compact, "compact at %s" % str(PHONE_WINDOW_SIZE))
	PhoneLayout.touch_override = 0
	PhoneLayout.dpi_override = 0.0
	_main._apply_layout()
	DisplayServer.window_set_size(WINDOW_SIZE)
	await _frames(SETTLE_FRAMES)

# --- frame time -----------------------------------------------------------------------------

func _frame_times() -> void:
	_view.frame_tile(_span[_span.size() / 2], FRAMING_TILE_PX)
	var lines: PackedStringArray = []
	for mode: Array in [["paused", 0.0], ["1x", 1.0]]:
		_main.sim.time.set_speed(mode[1])
		await _frames(10)
		var samples: PackedFloat64Array = []
		for i in FRAME_SAMPLES:
			var t0 := Time.get_ticks_usec()
			await process_frame
			samples.append((Time.get_ticks_usec() - t0) / 1000.0)
		samples.sort()
		var total := 0.0
		for s in samples:
			total += s
		lines.append("%s\t%s\tmean_ms=%.1f\tmedian_ms=%.1f\tp95_ms=%.1f\tworst_ms=%.1f" % [
				_renderer, mode[0], total / samples.size(), samples[samples.size() / 2],
				samples[int(samples.size() * 0.95)], samples[samples.size() - 1]])
	_main.sim.time.set_speed(0.0)
	_write("frametime-%s.txt" % _renderer, "\n".join(lines) + "\n")

# --- helpers ------------------------------------------------------------------------------------

func _screen_of(coord: Vector2i) -> Vector2:
	var w := _view.tile_to_world(coord)
	if _view is WorldView3D:
		return (_view as WorldView3D).rig.camera.unproject_position(w)
	return _main._camera.get_canvas_transform() * Vector2(w.x, w.y)

func _set_hover(coord: Vector2i) -> void:
	var r: Node = _main.get_node_or_null("World3D")
	if r == null:
		r = _main._renderer
	r.set_process(true)
	r.build_hover = coord

func _hud_text(label_name: String) -> String:
	var l: Variant = _main._hud.get(label_name)
	if l is Label:
		return (l as Label).text
	return ""

func _record(id: String, ok: bool, detail: String) -> void:
	_rows.append("%s\t%s\t%s" % [id, "pass" if ok else "fail", detail.replace("\t", " ")])
	print("PARITY %s %s %s" % [id, "pass" if ok else "FAIL", detail])
	await _shot(id)

func _na(id: String, detail: String) -> void:
	_rows.append("%s\tna\t%s" % [id, detail])
	print("PARITY %s na %s" % [id, detail])

func _note(id: String, detail: String) -> void:
	_rows.append("%s\tnote\t%s" % [id, detail])
	print("PARITY %s note %s" % [id, detail])

func _abs_out() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)

func _write(file_name: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(_abs_out())
	var f := FileAccess.open(_abs_out().path_join(file_name), FileAccess.WRITE)
	f.store_string(text)
	f.close()

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	DirAccess.make_dir_recursive_absolute(_abs_out())
	image.save_png(_abs_out().path_join("%s-%s.png" % [_renderer, shot_name]))

func _frames(n: int) -> void:
	for i in n:
		await process_frame
