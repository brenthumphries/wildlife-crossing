## Screenshots for C59: every crossing type and biome as a three-tile span, the joined road,
## rail and fence pieces with their props, and the crossings placed in Bow Valley in play.
## Needs a window. From the repo root:
##   godot --path game -s ../tools/shot_c59.gd -- --out=docs/plan/sprint/shots/C59
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const WINDOW_SIZE := Vector2i(1600, 900)
const MAX_WIDTH := 1600
const SETTLE_FRAMES := 14
const TUTORIAL_SUB_AREA := 7
const SPAN_TILES := 3
## Where each crossing type's span starts along the arena's road row (q).
const SPAN_STARTS := {"overpass": -6, "underpass": -1, "corridor": 4}
const ARENA_ROAD_ROW := 0
const ARENA_Q := Vector2i(-9, 9)
const ARENA_R := Vector2i(-3, 3)
const ARENA_DISTANCE := 27.0
const ARENA_PIVOT_SHIFT := -1.0
const CLOSE_DISTANCE := 13.0

var _out_dir := "docs/plan/sprint/shots/C59"
var _holder: WorldRenderer3D
var _arena: Node3D
var _camera: Camera3D

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	_holder = WorldRenderer3D.new()  # only for its light and environment
	root.add_child(_holder)
	await process_frame
	_holder.base.visible = false
	_camera = Camera3D.new()
	_camera.fov = SimulationConstants.CAMERA_FOV_DEG
	root.add_child(_camera)
	for biome in TileOrientation.CROSSING_BIOMES:
		await _crossing_arena(biome)
	await _pieces_arena()
	_holder.queue_free()
	_camera.queue_free()
	await _bow_valley()
	quit(0)

func _world_from(cells: Dictionary) -> WorldData:
	var world := WorldData.new()
	var rows: Array = []
	for c: Vector2i in cells:
		rows.append({"q": c.x, "r": c.y, "tile": cells[c]})
	world.load_from_dict({"sub_area_id": 1, "cells": rows}, get_root().get_node("SpeciesRegistry").tiles)
	return world

func _crossing_arena(biome: String) -> void:
	var ground: String = {"forest": "forest", "grassland": "grassland", "alpine": "alpine"}[biome]
	var cells := {}
	for q in range(ARENA_Q.x, ARENA_Q.y + 1):
		for r in range(ARENA_R.x, ARENA_R.y + 1):
			cells[Vector2i(q - r / 2, r)] = ground
	for q in range(ARENA_Q.x, ARENA_Q.y + 1):
		cells[Vector2i(q - ARENA_ROAD_ROW / 2, ARENA_ROAD_ROW)] = "road"
	var covered := {}
	for type: String in SPAN_STARTS:
		for k in SPAN_TILES:
			covered[Vector2i(SPAN_STARTS[type] + k, ARENA_ROAD_ROW)] = type
	var world := _world_from(cells)
	_build_arena(world, covered)
	_frame(Vector3(ARENA_PIVOT_SHIFT, 0.0, 0.0), ARENA_DISTANCE)
	await _shot("crossings-%s" % biome)
	# A close view of the middle span from the south, low.
	_frame(WorldView3D.tile_centre(Vector2i(SPAN_STARTS["underpass"] + 1, ARENA_ROAD_ROW)), CLOSE_DISTANCE, 28.0)
	await _shot("closeup-%s-underpass" % biome)
	_frame(WorldView3D.tile_centre(Vector2i(SPAN_STARTS["overpass"] + 1, ARENA_ROAD_ROW)), CLOSE_DISTANCE, 28.0)
	await _shot("closeup-%s-overpass" % biome)
	_frame(WorldView3D.tile_centre(Vector2i(SPAN_STARTS["corridor"] + 1, ARENA_ROAD_ROW)), CLOSE_DISTANCE, 28.0)
	await _shot("closeup-%s-corridor" % biome)

func _pieces_arena() -> void:
	var cells := {}
	for q in range(-10, 11):
		for r in range(-4, 5):
			cells[Vector2i(q - r / 2, r)] = "grassland"
	# Road: a line that forks (a Y-junction), a bend, and a long stretch for traffic.
	for q in range(-9, 2):
		cells[Vector2i(q, -3)] = "road"
	cells[Vector2i(2, -4)] = "road"
	cells[Vector2i(3, -5)] = "road"
	cells[Vector2i(2, -3)] = "road"
	cells[Vector2i(3, -3)] = "road"
	cells[Vector2i(3, -2)] = "road"
	for q in range(-12, 9):
		cells[Vector2i(q, -1)] = "road"
	# Railway: a long straight line, so that a hash-chosen train lands somewhere on it.
	for q in range(-16, 17):
		cells[Vector2i(q, 1)] = "railway"
	# Fence: a ring and spurs; a town.
	for e in 6:
		cells[HexGrid.neighbor(Vector2i(5, 3), e)] = "fence"
	cells[Vector2i(7, 3)] = "fence"
	cells[Vector2i(8, 3)] = "fence"
	for c: Vector2i in [Vector2i(-6, 3), Vector2i(-5, 3), Vector2i(-6, 4), Vector2i(-7, 4), Vector2i(-5, 2), Vector2i(-6, 2)]:
		cells[c] = "urban"
	var world := _world_from(cells)
	# The renderer picks rail props from a coordinate hash, so shift the line until a train is on it.
	_build_arena(world, {})
	_frame(Vector3(0.0, 0.0, 0.5), ARENA_DISTANCE)
	await _shot("joined-pieces")
	_frame(WorldView3D.tile_centre(Vector2i(0, -1)), CLOSE_DISTANCE, 40.0)
	await _shot("road-and-props-close")

func _build_arena(world: WorldData, covered: Dictionary) -> void:
	if _arena != null:
		_arena.queue_free()
	_arena = Node3D.new()
	root.add_child(_arena)
	var cache := {}
	for c in world.all_coords():
		var piece := WorldRenderer3D.placement(world, covered, c)
		var at := WorldView3D.tile_centre(c)
		if piece["model"] != "":
			_spawn(cache, piece["model"], at, piece["steps"])
		var prop := TileOrientation.prop_for(world, covered, c)
		if not prop.is_empty():
			_spawn(cache, prop["model"], at, prop["steps"])

func _spawn(cache: Dictionary, model: String, at: Vector3, steps: int) -> void:
	if not cache.has(model):
		cache[model] = load(WorldRenderer3D.MODEL_DIR + model + ".glb")
	var node := (cache[model] as PackedScene).instantiate() as Node3D
	node.transform = Transform3D(TileOrientation.basis_for(steps), at)
	_arena.add_child(node)

func _frame(pivot: Vector3, distance: float, pitch_deg: float = -1.0) -> void:
	var pitch := deg_to_rad(SimulationConstants.CAMERA_PITCH_DEFAULT_DEG if pitch_deg < 0.0 else pitch_deg)
	_camera.position = pivot + Vector3(0.0, sin(pitch), cos(pitch)) * distance
	_camera.look_at(pivot, Vector3.UP)

func _bow_valley() -> void:
	var main: Main = load(MAIN_SCENE).instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	root.add_child(main)
	await _frames(SETTLE_FRAMES)
	main.sim.time.set_speed(0.0)
	var view: WorldView3D = main.world_view()
	var rig: CameraRig3D = view.rig
	rig.input_enabled = false
	var infra: InfrastructureManager = main.sim.infrastructure
	var registries: Dictionary = main.call("_registries")
	var segments: Dictionary = registries["segments"]
	var placed := {}
	var wanted := ["overpass", "underpass", "corridor"]
	var seg_ids: Array = []
	for id: String in segments:
		if int(segments[id]["sub_area_id"]) == TUTORIAL_SUB_AREA and segments[id]["hazard_type"] == "road":
			seg_ids.append(id)
	seg_ids.sort()
	for id: String in seg_ids:
		if wanted.is_empty():
			break
		var type: String = wanted[0]
		var span := _valid_span(main.sim.world, segments[id])
		if span.is_empty():
			continue
		if infra.build_span(id, type, span):
			placed[type] = span
			wanted.remove_at(0)
	print("C59 placed: ", placed)
	var renderer := _find_renderer(main)
	renderer.refresh_colors()
	await _frames(SETTLE_FRAMES)
	for type: String in placed:
		var span: Array = placed[type]
		var centre := WorldView3D.tile_centre(span[0])
		rig.set_pivot(centre)
		rig.set_distance(CLOSE_DISTANCE)
		await _shot("bow-valley-%s" % type)
		rig.set_distance(CLOSE_DISTANCE * 0.6)
		rig.set_yaw(deg_to_rad(40.0))
		await _shot("bow-valley-%s-low" % type)
		rig.set_yaw(0.0)
	rig.set_pivot(WorldView3D.tile_centre(placed["overpass"][0]))
	rig.set_distance(CLOSE_DISTANCE * 2.4)
	await _shot("bow-valley-wide")

## The smallest adjacent run of a segment's tiles that is a valid span (ADR 0016).
func _valid_span(world: WorldData, seg: Dictionary) -> Array:
	var dangerous := InfrastructureManager.dangerous_tiles(world, seg)
	for c: Vector2i in dangerous:
		if InfrastructureManager.contains_two_sided_core(world, [c], dangerous):
			return [c]
	for c: Vector2i in dangerous:
		for n in HexGrid.neighbors(c):
			if n in dangerous and InfrastructureManager.contains_two_sided_core(world, [c, n], dangerous):
				return [c, n]
	return []

func _find_renderer(node: Node) -> WorldRenderer3D:
	if node is WorldRenderer3D:
		return node
	for child in node.get_children():
		var found := _find_renderer(child)
		if found != null:
			return found
	return null

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C59 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
