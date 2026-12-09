## Measure draw calls, triangles and frame time for Bow Valley fully dressed in 3D (C58),
## and save an in-game shot. Needs a window. From the repo root:
##   godot --path game -s ../tools/measure_c58.gd -- --out=docs/plan/sprint/shots/C58
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const WINDOW_SIZE := Vector2i(1600, 900)
const SETTLE_FRAMES := 30
const MEASURE_FRAMES := 240
const MAX_WIDTH := 1600
## Boom lengths: a close view and a whole-sub-area view.
const VIEW_DISTANCES := {"near": 40.0, "whole": 150.0}

var _out_dir := "docs/plan/sprint/shots/C58"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var main: Main = load(MAIN_SCENE).instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	root.add_child(main)
	for i in SETTLE_FRAMES:
		await process_frame
	var view: WorldView3D = main.world_view()
	view.rig.input_enabled = false
	main.sim.time.set_speed(0.0)
	print("C58 tiles: %d" % main.sim.world.all_coords().size())
	for key: String in VIEW_DISTANCES:
		view.rig.set_distance(VIEW_DISTANCES[key])
		for i in SETTLE_FRAMES:
			await process_frame
		var start := Time.get_ticks_usec()
		var calls := 0
		var prims := 0
		for i in MEASURE_FRAMES:
			await process_frame
			calls += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			prims += int(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		var ms := (Time.get_ticks_usec() - start) / 1000.0 / MEASURE_FRAMES
		print("C58 %s: %.2f ms/frame, %d draw calls, %d primitives" % [key, ms, calls / MEASURE_FRAMES, prims / MEASURE_FRAMES])
		var image := root.get_texture().get_image()
		if image.get_width() > MAX_WIDTH:
			image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
		var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
		DirAccess.make_dir_recursive_absolute(dir)
		image.save_png(dir.path_join("bow-valley-%s.png" % key))
	quit(0)
