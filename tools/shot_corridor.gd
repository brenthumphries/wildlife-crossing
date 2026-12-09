## Screenshot the corridor world map and its fly-in (C50). Needs a window.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_corridor.gd -- --out=docs/plan/sprint/shots/C50
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
## Fly-in stills, as fractions of the fly-in's time.
const FLY_STEPS := [0.25, 0.5, 0.75, 1.0]
const BOW_VALLEY := 7
const LOCKED_PROBE := 8

var _out_dir := "docs/plan/sprint/shots/C50"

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
	main.sim.time.set_speed(0.0)
	main._open_world_select()
	var ws: WorldSelectController = main._world_select
	await _frames(5)
	await _shot("corridor-overview")
	ws.select_sub_area(LOCKED_PROBE)
	await _frames(40)
	await _shot("corridor-locked-peace-river-focus")
	ws.select_sub_area(BOW_VALLEY)
	for step: float in FLY_STEPS:
		ws.advance_fly(WorldSelectController.FLY_IN_SECONDS * 0.25)
		await _frames(30)
		await _shot("flyin-%d" % roundi(step * 100.0))
	print("C50 final mode %d zoom %.3f" % [ws.mode, ws.zoom])
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir).simplify_path()
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C50 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
