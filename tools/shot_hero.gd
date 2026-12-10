## Candidate shots for the website's homepage hero: the built Bow Valley overpass in summer, HUD hidden, from several camera angles. Needs a window.
##
##   godot --path game -s ../tools/shot_hero.gd -- --out=<dir> [--ticks=N] [--season=summer] [--hide-span]
## --hide-span hides the gold CrossingSpan layer C65 lays under a built overpass,
## for comparison only: players see it.
## Files are `hero-d<distance>-pitch<deg>-yaw<deg>.png`. Pick one, crop it, and
## save it as website/assets/img/hero-bow-valley-3d.png.
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 12
const WINDOW_SIZE := Vector2i(1600, 1000)
## Camera boom lengths in world units, close to medium (C61's close-up used 16).
const DISTANCES := [10.0, 14.0, 18.0]
## Tile size used only to centre the pivot on the overpass before the boom is set.
const CENTRE_TILE_PX := 40.0
## Camera tilt in degrees; CameraRig3D clamps to its own limits.
const PITCHES := [38.0, 50.0]
## Camera turn about the overpass, in degrees.
const YAWS := [0.0, 60.0, 120.0, 180.0, 240.0, 300.0]
## Simulation ticks after the build, so the animals are spread out and some
## have found the crossing.
const DEFAULT_TICKS := 240

var _out_dir := "hero-shots"
var _ticks := DEFAULT_TICKS
var _season := "summer"
var _hide_span := false
var _main: Main
var _view: WorldView3D

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--ticks="):
			_ticks = int(arg.substr("--ticks=".length()))
		elif arg.begins_with("--season="):
			_season = arg.substr("--season=".length())
		elif arg == "--hide-span":
			_hide_span = true
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	_main = load(MAIN_SCENE).instantiate()
	root.add_child(_main)
	await _frames(SETTLE_FRAMES)
	_view = _main.world_view() as WorldView3D
	_main.sim.time.set_speed(0.0)
	_view.rig.input_enabled = false
	_view.rig.edge_scroll_enabled = false
	var span: Array[Vector2i] = []
	var seg: Dictionary = _main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	for pair: Array in seg["tiles"]:
		span.append(Vector2i(int(pair[0]), int(pair[1])))
	# Build the tutorial overpass the way a player does.
	_main.sim.economy.budget = 1000000
	_main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _frames(2)
	for t: Vector2i in span:
		if not _main._build_mode.is_chosen(t):
			_main._build_mode.toggle(t)
	_main._confirm_build()
	await _frames(3)
	for i in _ticks:
		_main.sim.tick()
	var r: WorldRenderer3D = _main.get_node("World3D")
	_main.sim.world.apply_season(_season)
	r.set_season(_season, false)
	r.refresh_colors()
	_hide_ui(root)
	if _hide_span:
		var span_layer := r.find_child("CrossingSpan", true, false)
		if span_layer != null:
			span_layer.visible = false
		else:
			push_error("CrossingSpan layer not found")
	var centre := span[span.size() / 2]
	for dist: float in DISTANCES:
		for pitch: float in PITCHES:
			for yaw: float in YAWS:
				_view.frame_tile(centre, CENTRE_TILE_PX)
				_view.rig.set_distance(dist)
				_view.rig.set_pitch(pitch)
				_view.rig.set_yaw(deg_to_rad(yaw))
				await _clear_overlays()
				await _shot("hero-d%d-pitch%d-yaw%d" % [int(dist), int(pitch), int(yaw)])
	quit(0)

## Zooming in enters segment mode, which switches the connectivity heat on, and
## the real pointer can leave a segment hovered. Let the mode settle, then turn
## both off so the shot shows the plain world.
func _clear_overlays() -> void:
	await _frames(3)
	_main._overlay.deactivate()
	if _main._world_select != null:
		_main._world_select.clear_hover()
	_main._on_hover_highlight_changed([])

## Hide every CanvasLayer (HUD, hints, toasts, panels) so only the world shows.
func _hide_ui(node: Node) -> void:
	for child in node.get_children():
		if child is CanvasLayer:
			child.visible = false
		_hide_ui(child)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	var dir := _out_dir
	if dir.is_relative_path():
		dir = ProjectSettings.globalize_path("res://").path_join("..").path_join(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join("%s.png" % shot_name))

func _frames(n: int) -> void:
	for i in n:
		await process_frame
