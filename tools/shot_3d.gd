## Screenshot the 3D renderer (C53): boots Main with `--renderer=3d`, poses the
## orbit camera in a few named framings and saves each as a PNG. Needs a
## window (a GPU), so it is a Mac-side check, not a CI step.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_3d.gd -- --out=docs/plan/sprint/shots/C53
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const MEASURE_FRAMES := 300
const WINDOW_SIZE := Vector2i(1600, 900)

var _out_dir := "docs/plan/sprint/shots/C53"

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
	rig.input_enabled = false
	main.sim.time.set_speed(0.0)
	var c := SimulationConstants
	# Main's opening view as the player gets it...
	await _shot("opening")
	# ...then the rest centred on the sub-area: Main's opening focus tile still
	# names the hand-authored map until C51 re-fits Bow Valley.
	rig.set_pivot(WorldView3D.tile_centre(_middle_tile(main.sim.world.all_coords())))
	var focus: Vector3 = rig.pivot
	# The lit-tile check at three tilts (ADR 0023 decision 4).
	for pose: Array in [["tilt-min", c.CAMERA_PITCH_MIN_DEG], ["tilt-default", c.CAMERA_PITCH_DEFAULT_DEG],
			["tilt-max", c.CAMERA_PITCH_MAX_DEG]]:
		rig.set_pitch(pose[1])
		await _shot(pose[0])
	rig.set_pitch(c.CAMERA_PITCH_DEFAULT_DEG)
	rig.set_yaw(deg_to_rad(60.0))
	await _shot("rotated-60")
	rig.set_yaw(0.0)
	rig.set_distance(c.CAMERA_DISTANCE_MIN)
	rig.set_pivot(focus)
	await _shot("zoom-closest")
	rig.set_distance(c.CAMERA_DISTANCE_MAX)
	await _shot("zoom-farthest")
	# A picking check a person can see: the tile under the screen centre.
	var centre := root.get_visible_rect().size * 0.5
	print("C53 shot: tile under screen centre %s, pivot tile %s" % [
			view.screen_to_tile(centre), WorldView3D.coord_at_ground(rig.pivot)])
	# Frame time with the clock running and vsync off, at the default framing.
	rig.set_distance(WorldView3D.distance_for_tile_px(Main.CAMERA_TILE_PX,
			root.get_visible_rect().size.y, c.CAMERA_FOV_DEG))
	rig.set_pitch(c.CAMERA_PITCH_DEFAULT_DEG)
	main.sim.time.set_speed(1.0)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _frames(SETTLE_FRAMES)
	var start := Time.get_ticks_usec()
	await _frames(MEASURE_FRAMES)
	var ms := float(Time.get_ticks_usec() - start) / 1000.0 / MEASURE_FRAMES
	print("C53 frame time: %.2f ms mean over %d frames (%d tiles, %d agents)" % [
			ms, MEASURE_FRAMES, main.sim.world.all_coords().size(), main.sim.agents.size()])
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir))
	var path := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir).path_join(shot_name + ".png")
	image.save_png(path)
	print("C53 shot saved: " + path)

## The tile nearest the centre of `coords`' ground bounds.
func _middle_tile(coords: Array) -> Vector2i:
	var centre := WorldView3D.ground_bounds(coords).get_center()
	return WorldView3D.coord_at_ground(Vector3(centre.x, 0.0, centre.y))

func _frames(n: int) -> void:
	for i in n:
		await process_frame
