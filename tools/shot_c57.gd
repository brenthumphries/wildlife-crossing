## Screenshot the Blender-built tiles and the forest overpass in the 3D renderer (C57).
## Needs a window. From the repo root:
##   godot --path game -s ../tools/shot_c57.gd -- --out=docs/plan/sprint/shots/C57
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
## Closest orbit distance for the close-ups, and how many forest tiles get a fake overpass.
const CLOSE_DISTANCE := 14.0
const OVERPASS_TILES := 3

var _out_dir := "docs/plan/sprint/shots/C57"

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
	var renderer: WorldRenderer3D = main.sim.get_node_or_null("../World") if false else _find_renderer(main)
	var world: WorldData = main.sim.world
	var counts := {}
	for c in world.all_coords():
		counts[world.tile_at(c)] = int(counts.get(world.tile_at(c), 0)) + 1
	print("C57 tile counts: ", counts)
	for model in ["tile_forest", "tile_grassland", "tile_alpine", "crossing_overpass_forest"]:
		print("C57 %s instances: %d" % [model, renderer.model_instance_count(model)])
	# Frame a spot where forest, grassland and alpine meet: the forest tile nearest a grassland tile
	# nearest an alpine tile.
	var spot := _meeting_point(world)
	rig.set_pivot(WorldView3D.tile_centre(spot))
	rig.set_distance(CLOSE_DISTANCE)
	await _shot("tiles-close")
	rig.set_pitch(deg_to_rad(0.0) + SimulationConstants.CAMERA_PITCH_MIN_DEG)
	await _shot("tiles-low")
	rig.set_pitch(SimulationConstants.CAMERA_PITCH_DEFAULT_DEG)
	rig.set_distance(SimulationConstants.CAMERA_DISTANCE_MAX * 0.4)
	await _shot("tiles-wide")
	# A fake completed overpass over a few forest tiles, drawn by refresh_colors.
	var forest: Array[Vector2i] = []
	for c in world.all_coords():
		if world.tile_at(c) == "forest" and forest.size() < OVERPASS_TILES \
				and world.tile_at(c + Vector2i(1, 0)) == "forest":
			forest.append(c)
			forest.append(c + Vector2i(1, 0))
			break
	for c in forest:
		main.sim.infrastructure._covered[c] = "overpass"
	renderer.refresh_colors()
	print("C57 overpass instances: %d" % renderer.model_instance_count("crossing_overpass_forest"))
	if not forest.is_empty():
		rig.set_pivot(WorldView3D.tile_centre(forest[0]))
		rig.set_distance(CLOSE_DISTANCE * 0.7)
		await _shot("overpass-close")
		rig.set_yaw(deg_to_rad(50.0))
		await _shot("overpass-rotated")
	quit(0)

func _find_renderer(node: Node) -> WorldRenderer3D:
	if node is WorldRenderer3D:
		return node
	for child in node.get_children():
		var found := _find_renderer(child)
		if found != null:
			return found
	return null

func _meeting_point(world: WorldData) -> Vector2i:
	var best := Vector2i.ZERO
	var best_score := -1
	for c in world.all_coords():
		var seen := {}
		for dq in range(-3, 4):
			for dr in range(-3, 4):
				var id := world.tile_at(c + Vector2i(dq, dr))
				if id in ["forest", "grassland", "alpine"]:
					seen[id] = int(seen.get(id, 0)) + 1
		if seen.size() == 3:
			var score := int(seen.values().min())
			if score > best_score:
				best_score = score
				best = c
	return best

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C57 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
