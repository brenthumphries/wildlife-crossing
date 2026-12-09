## Screenshots for C60: the eight species as billboards in Bow Valley, walking and idle, under
## camera rotation and tilt. Needs a window. From the repo root:
##   godot --path game -s ../tools/shot_c60.gd -- --out=docs/plan/sprint/shots/C60
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const WINDOW_SIZE := Vector2i(1600, 900)
const MAX_WIDTH := 1600
const SETTLE_FRAMES := 14
const SPECIES_COUNT := 8
const ROW_SPACING := 3
const CLOSE_DISTANCE := 15.0
const WIDE_DISTANCE := 42.0

var _out_dir := "docs/plan/sprint/shots/C60"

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
	rig.set_distance(WIDE_DISTANCE)
	await _shot("bow-valley-agents-wide")
	main.sim.time.set_speed(0.0)
	var species: Array = SpeciesRegistry_ids(main)
	var coords: Array = main.sim.world.all_coords()
	var start: Vector3 = rig.pivot
	var origin: Vector2i = coords[0]
	for c: Vector2i in coords:
		if WorldView3D.tile_centre(c).distance_squared_to(start) < WorldView3D.tile_centre(origin).distance_squared_to(start):
			origin = c
	origin += Vector2i(2, 6)
	main.sim.agents = _lineup(species, origin)
	rig.set_pivot(WorldView3D.tile_centre(origin + Vector2i(SPECIES_COUNT * ROW_SPACING / 2 - 1, 1)))
	rig.set_distance(CLOSE_DISTANCE * 1.8)
	rig.set_pitch(55.0)
	rig.set_yaw(0.0)
	await _frames(SETTLE_FRAMES)
	var rend := _find(main)
	print("DBG meta=", rend.agents.meta.has("species"), " drawn elk=", rend.agents.drawn_count("elk"), " agents=", main.sim.agents.size(), " pivot=", rig.pivot if "pivot" in rig else "?", " camera=", rig.camera.global_position)
	await _shot("lineup-default")
	for yaw in [45.0, 90.0, 180.0]:
		rig.set_yaw(deg_to_rad(yaw))
		await _shot("lineup-yaw-%d" % int(yaw))
	rig.set_yaw(0.0)
	rig.set_pitch(36.0)
	await _shot("lineup-tilt-low")
	rig.set_pitch(80.0)
	await _shot("lineup-tilt-high")
	rig.set_pitch(55.0)
	# One species at a time, close, for the "does it read as itself" check.
	for k in species.size():
		main.sim.agents = [_agent(species[k], origin + Vector2i(k * 0, 0), Vector2i(1, 0), true)]
		rig.set_pivot(WorldView3D.tile_centre(origin))
		rig.set_distance(CLOSE_DISTANCE * 0.5)
		rig.set_yaw(deg_to_rad(20.0))
		await _shot("close-" + String(species[k]))
	quit(0)

func SpeciesRegistry_ids(_main: Main) -> Array:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(AgentBillboards.META_PATH))
	return meta["species"].keys()

## Two rows: walking along +q, then idling, one of each species.
func _lineup(species: Array, origin: Vector2i) -> Array:
	var out: Array = []
	for k in species.size():
		out.append(_agent(species[k], origin + Vector2i(k * ROW_SPACING, 0), Vector2i(1, 0), true))
		out.append(_agent(species[k], origin + Vector2i(k * ROW_SPACING, 2), Vector2i(1, 0), false))
	return out

func _agent(species_id: String, coord: Vector2i, step: Vector2i, walking: bool) -> Dictionary:
	var path: Array = [coord - step, coord] if walking else [coord, coord + step]
	return {"species_id": species_id, "coord": coord, "patch": 0, "path": path,
			"idx": 1 if walking else 0, "alive": true, "in_crossing": false, "last_crossing": ""}

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C60 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _find(node: Node) -> WorldRenderer3D:
	if node is WorldRenderer3D:
		return node
	for child in node.get_children():
		var f := _find(child)
		if f != null:
			return f
	return null
