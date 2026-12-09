## Screenshot the raised 3D terrain (C54): Bow Valley and one other sub-area at
## three tilts each, plus a close shallow view for the skirts. Needs a window.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_3d_elevation.gd -- --out=docs/plan/sprint/shots/C54
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const SUB_AREAS := [7, 5]
const FRAMING_TILE_PX := 14.0

var _out_dir := "docs/plan/sprint/shots/C54"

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
	for id: int in SUB_AREAS:
		if id != main.sim.active_sub_area_id:
			main.sim.load_world(id, main._registries(), 1)
			await _frames(SETTLE_FRAMES)
			view.bound_to(main.sim.world.all_coords())
		var coords := main.sim.world.all_coords()
		view.frame_tiles(coords, FRAMING_TILE_PX)
		rig.set_yaw(0.0)
		for pose: Array in [["min", c.CAMERA_PITCH_MIN_DEG], ["default", c.CAMERA_PITCH_DEFAULT_DEG],
				["max", c.CAMERA_PITCH_MAX_DEG]]:
			rig.set_pitch(pose[1])
			await _shot("sub%d-tilt-%s" % [id, pose[0]])
		# Close, shallow and turned: the skirts and the slopes.
		rig.set_pitch(c.CAMERA_PITCH_MIN_DEG)
		rig.set_yaw(deg_to_rad(40.0))
		rig.set_distance(40.0)
		await _shot("sub%d-close" % id)
		# The tile under the screen centre must be the pivot's tile, hills or not.
		var centre := root.get_visible_rect().size * 0.5
		print("C54 pick: centre tile %s, pivot tile %s, pivot y %.2f" % [
				view.screen_to_tile(centre), WorldView3D.coord_at_ground(rig.pivot), rig.pivot.y])
	quit(0)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C54 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
