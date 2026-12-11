## Screenshot Main on a desktop window (C46): the same shots on any branch, so a before and an
## after can be compared byte for byte. It names no class added by C46. Needs a window (a GPU).
##
##   godot --path game -s ../tools/shot_desktop.gd -- --out=/tmp/desktop-after
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const WINDOW_SIZE := Vector2i(1680, 945)
const FIXED_SEED := 46

var _out_dir := "/tmp/desktop"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	DisplayServer.window_set_size(WINDOW_SIZE)
	seed(FIXED_SEED)
	var main: Main = load(MAIN_SCENE).instantiate()
	root.add_child(main)
	await _frames(SETTLE_FRAMES)
	main.sim.time.set_speed(0.0)
	await _shot("play")
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _frames(SETTLE_FRAMES)
	await _shot("build")
	main._cancel_build()
	main._info_panel.open()
	await _frames(SETTLE_FRAMES)
	await _shot("info")
	main._info_panel.close()
	main._open_world_select()
	await _frames(SETTLE_FRAMES)
	await _shot("map")
	var spot: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	main._confirm_panel.open(spot, main.sim.economy.budget, 1, 0)
	await _frames(SETTLE_FRAMES)
	await _shot("confirm")
	quit()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame

func _shot(shot_name: String) -> void:
	await _frames(2)
	var image := root.get_texture().get_image()
	image.save_png("%s/%s.png" % [_out_dir, shot_name])
	print("shot %s %dx%d" % [shot_name, image.get_width(), image.get_height()])
