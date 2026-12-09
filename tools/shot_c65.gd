## Shots of the four 3D legibility items (C65): chosen tiles, segment hover, connectivity heat and the built overpass, in each season. Needs a window.
##
##   godot --path game -s ../tools/shot_c65.gd -- --tag=before --out=docs/plan/sprint/shots/C65
## Files are `<tag>-<item>-<season>-<framing>.png`; framing is `near` (46 px tiles) or `wide` (14 px).
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 10
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const NEAR_TILE_PX := 46.0
const SEGMENT_TILE_PX := 24.0
const WIDE_TILE_PX := 14.0
const SEASONS := ["spring", "summer", "fall", "winter"]

var _out_dir := "docs/plan/sprint/shots/C65"
var _tag := "after"
var _main: Main
var _view: WorldView
var _span: Array[Vector2i] = []

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--tag="):
			_tag = arg.substr("--tag=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	_main = load(MAIN_SCENE).instantiate()
	_main.renderer_override = WorldView.RENDERER_3D
	root.add_child(_main)
	await _frames(SETTLE_FRAMES)
	_view = _main.world_view()
	_main.sim.time.set_speed(0.0)
	(_view as WorldView3D).rig.input_enabled = false
	var seg: Dictionary = _main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	for pair: Array in seg["tiles"]:
		_span.append(Vector2i(int(pair[0]), int(pair[1])))
	_main.sim.economy.budget = 1000000
	_main._hud.set_budget(1000000)
	# Chosen tiles, with a real hover over the next tile.
	_view.frame_tile(_span[_span.size() / 2], NEAR_TILE_PX)
	_main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _frames(2)
	for i in 3:
		_main._on_input_router_selected(_screen_of(_span[i]), false)
	await _hover_with_pointer(_span[3])
	await _each_season("chosen", "near")
	_view.frame_tile(_span[_span.size() / 2], SEGMENT_TILE_PX)
	await _hover_with_pointer(_span[3])
	await _each_season("chosen", "mid")
	# Finish the build, for the overpass.
	for t: Vector2i in _span:
		if not _main._build_mode.is_chosen(t):
			_main._build_mode.toggle(t)
	_main._confirm_build()
	await _frames(3)
	_view.frame_tile(_span[_span.size() / 2], NEAR_TILE_PX)
	await _each_season("overpass", "near")
	_view.frame_tile(_span[_span.size() / 2], SEGMENT_TILE_PX)
	await _each_season("overpass", "mid")
	# Segment hover.
	_view.frame_tile(_span[_span.size() / 2], SEGMENT_TILE_PX)
	_main._on_hover_highlight_changed(_span)
	await _each_season("segment", "mid")
	_view.frame_tiles(_main.sim.world.all_coords(), WIDE_TILE_PX)
	await _each_season("segment", "wide")
	_main._on_hover_highlight_changed([])
	# Connectivity heat.
	_main._overlay.activate()
	_view.frame_tile(_span[_span.size() / 2], SEGMENT_TILE_PX)
	await _each_season("heat", "mid")
	_view.frame_tiles(_main.sim.world.all_coords(), WIDE_TILE_PX)
	await _each_season("heat", "wide")
	quit(0)

## Move the real pointer over `coord` and let Main's own hover path set the marker.
func _hover_with_pointer(coord: Vector2i) -> void:
	var pos := _screen_of(coord)
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	Input.warp_mouse(pos)
	Input.parse_input_event(ev)
	root.warp_mouse(pos)
	await _frames(3)
	var r: WorldRenderer3D = _main.get_node("World3D")
	print("HOVER pointer -> ", r.build_hover, " wanted ", coord)

func _each_season(item: String, framing: String) -> void:
	var r: WorldRenderer3D = _main.get_node("World3D")
	for s: String in SEASONS:
		_main.sim.world.apply_season(s)
		r.set_season(s, false)
		r.refresh_colors()
		await _shot("%s-%s-%s-%s" % [_tag, item, s, framing])

func _screen_of(coord: Vector2i) -> Vector2:
	return (_view as WorldView3D).rig.camera.unproject_position(_view.tile_to_world(coord))

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join("%s.png" % shot_name))

func _frames(n: int) -> void:
	for i in n:
		await process_frame
