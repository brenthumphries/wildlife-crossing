## Screenshot the 3D overlays (C55): heat, segment hover, build preview and hotspot rings, each at three tilts on Bow Valley. Needs a window.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_3d_overlays.gd -- --out=docs/plan/sprint/shots/C55
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const FRAMING_TILE_PX := 46.0
const HOTSPOT_DEATHS := 3

var _out_dir := "docs/plan/sprint/shots/C55"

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
	var view: WorldView3D = main.world_view()
	var rig: CameraRig3D = view.rig
	var r: WorldRenderer3D = main.get_node("World3D")
	rig.input_enabled = false
	main.sim.time.set_speed(0.0)
	var seg: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	var span: Array[Vector2i] = []
	for pair: Array in seg["tiles"]:
		span.append(Vector2i(int(pair[0]), int(pair[1])))
	var mid := span[span.size() / 2]
	view.frame_tile(mid, FRAMING_TILE_PX)
	rig.set_yaw(0.0)
	var c := SimulationConstants
	var poses := [["min", c.CAMERA_PITCH_MIN_DEG], ["default", c.CAMERA_PITCH_DEFAULT_DEG],
			["max", c.CAMERA_PITCH_MAX_DEG]]
	# 1. connectivity heat, framed on the whole sub-area
	main._overlay.activate()
	view.frame_tiles(main.sim.world.all_coords(), 14.0)
	await _frames(3)
	print("C55 heat cells: ", r.overlays.shown("Heat").size(), " active ", main._overlay.active)
	for pose: Array in poses:
		rig.set_pitch(pose[1])
		await _shot("heat-tilt-%s" % pose[0])
	main._overlay.deactivate()
	view.frame_tile(mid, FRAMING_TILE_PX)
	# 2. segment hover
	r.segment_hover_tiles = span
	for pose: Array in poses:
		rig.set_pitch(pose[1])
		await _shot("segment-hover-tilt-%s" % pose[0])
	r.segment_hover_tiles = [] as Array[Vector2i]
	# 3 + 4. build preview with hotspot rings
	main.sim.economy.budget = 1000000
	main.sim.information.purchase(InformationManager.CORRIDOR_STUDY, Main.TUTORIAL_SUB_AREA)
	for t in span:
		for i in HOTSPOT_DEATHS:
			main.sim.information.record_death(t)
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	main._build_mode.toggle(span[0])
	main._build_mode.toggle(span[1])
	await _frames(2)
	rig.input_enabled = false
	for pose: Array in poses:
		rig.set_pitch(pose[1])
		# Build hover follows the pointer; pin it to a span tile for the shot.
		r.set_process(true)
		await _frames(SETTLE_FRAMES)
		r.build_hover = span[mini(2, span.size() - 1)]
		await _shot("build-preview-tilt-%s" % pose[0])
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C55 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
