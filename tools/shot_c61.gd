## Screenshots for C61: Bow Valley in each season, wide and close. Needs a window. From the repo root:
##   godot --path game -s ../tools/shot_c61.gd -- --out=docs/plan/sprint/shots/C61
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const WINDOW_SIZE := Vector2i(1600, 900)
const MAX_WIDTH := 1600
const SETTLE_FRAMES := 14
const WIDE_DISTANCE := 42.0
const CLOSE_DISTANCE := 16.0
const SEASONS := ["spring", "summer", "fall", "winter"]

var _out_dir := "docs/plan/sprint/shots/C61"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	var main: Main = load(MAIN_SCENE).instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	root.add_child(main)
	await _frames(SETTLE_FRAMES)
	var rig: CameraRig3D = (main.world_view() as WorldView3D).rig
	rig.input_enabled = false
	var rend := main.get_node("World3D") as WorldRenderer3D
	main.sim.time.set_speed(0.0)
	for view in [["wide", WIDE_DISTANCE], ["close", CLOSE_DISTANCE]]:
		rig.set_distance(view[1])
		for season: String in SEASONS:
			main.sim.world.apply_season(season)
			rend.set_season(season, false)
			rend.refresh_colors()
			await _shot("bow-valley-%s-%s" % [view[0], season])
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C61 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
