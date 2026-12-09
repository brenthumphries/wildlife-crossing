## Screenshot the re-fitted Bow Valley (C51) in the 2D and 3D views: the whole
## window, then a closer look at Banff, with the derived segments on screen.
## Needs a window.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_bow_valley.gd -- --out=docs/plan/sprint/shots/C51
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const WHOLE_TILE_PX := 14.0
const CLOSE_TILE_PX := 40.0
## Banff townsite and the tutorial segment's span on the derived map (geo_report.json).
const BANFF_AREA: Array[Vector2i] = [Vector2i(55, 37), Vector2i(60, 41)]
const TUTORIAL_AREA: Array[Vector2i] = [Vector2i(33, 17), Vector2i(39, 23)]

var _out_dir := "docs/plan/sprint/shots/C51"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	for mode: Array in [["2d", WorldView.RENDERER_2D], ["3d", WorldView.RENDERER_3D]]:
		var main: Main = load(MAIN_SCENE).instantiate()
		main.renderer_override = mode[1]
		root.add_child(main)
		await _frames(SETTLE_FRAMES)
		main.sim.time.set_speed(0.0)
		var view: WorldView = main.world_view()
		view.frame_tiles(main.sim.world.all_coords(), WHOLE_TILE_PX)
		await _shot("bow_valley_%s_whole" % mode[0])
		view.frame_tiles(BANFF_AREA, CLOSE_TILE_PX)
		await _shot("bow_valley_%s_banff" % mode[0])
		view.frame_tiles(TUTORIAL_AREA, CLOSE_TILE_PX)
		await _shot("bow_valley_%s_castle_lake_louise" % mode[0])
		main.queue_free()
		await _frames(2)
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C51 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
