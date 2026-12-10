## Tests for TileOrientation: edge masks, rotations, crossing pieces and props (C59).
extends GutTest

const C := preload("res://scripts/systems/simulation_constants.gd")
## The number of rotation classes of a six-bit mask under rotation.
const ROTATION_CLASSES := 14
const MODEL_TRIANGLE_LIMIT := 250
const PROP_TRIANGLE_LIMIT := 60
## The most a vertex of a piece may reach past the hex's flat-to-flat half width.
const HEX_TOLERANCE := 1e-3

func _world_from(tiles: Dictionary) -> WorldData:
	## A world of explicit {coord: tile_id} cells.
	var registry := get_node("/root/SpeciesRegistry")
	var world := WorldData.new()
	var rows: Array = []
	for c: Vector2i in tiles:
		rows.append({"q": c.x, "r": c.y, "tile": tiles[c]})
	world.load_from_dict({"sub_area_id": 1, "cells": rows}, registry.tiles)
	return world

func _line(id: String, count: int, shape_tile := "grassland") -> Dictionary:
	var cells := {}
	for q in range(-2, count + 2):
		cells[Vector2i(q, 0)] = shape_tile
	for q in count:
		cells[Vector2i(q, 0)] = id
	return cells

func test_a_direction_index_is_the_angle_the_generator_uses() -> void:
	for e in TileOrientation.EDGE_COUNT:
		var off := WorldView3D.tile_centre(HexGrid.neighbor(Vector2i.ZERO, e))
		var angle := atan2(-off.z, off.x)
		assert_almost_eq(fposmod(angle, TAU), fposmod(e * TileOrientation.EDGE_ANGLE, TAU), 1e-4,
				"edge %d lies %d degrees counter-clockwise from +x" % [e, 60 * e])

func test_rotating_a_model_turns_edge_e_to_edge_e_plus_steps() -> void:
	for steps in TileOrientation.EDGE_COUNT:
		var turned := TileOrientation.basis_for(steps) * Vector3.RIGHT
		var want := WorldView3D.tile_centre(HexGrid.neighbor(Vector2i.ZERO, steps)).normalized()
		assert_almost_eq(turned.x, want.x, 1e-4)
		assert_almost_eq(turned.z, want.z, 1e-4)

func test_there_are_fourteen_rotation_classes_and_each_mask_is_rotated_from_its_class() -> void:
	var classes := {}
	for m in TileOrientation.FULL_MASK + 1:
		var canon := TileOrientation.canonical_mask(m)
		classes[canon] = true
		assert_eq(TileOrientation.rotate_mask(canon, TileOrientation.rotation_steps(m)), m)
	assert_eq(classes.size(), ROTATION_CLASSES)

func test_a_straight_road_runs_along_its_axis_and_a_lone_arm_extends_to_straight() -> void:
	var world := _world_from(_line("road", 3))
	var middle := TileOrientation.joined_piece(world, Vector2i(1, 0))
	assert_eq(middle["model"], "tile_road_m09")
	assert_eq(middle["steps"], 0)
	var end := TileOrientation.joined_piece(world, Vector2i(0, 0))
	assert_eq(end["model"], "tile_road_m09", "a lone arm is drawn straight on")
	var diag := {Vector2i(0, 0): "road", Vector2i(0, 1): "road", Vector2i(0, 2): "road"}
	for c in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(-1, 1), Vector2i(1, 1), Vector2i(0, -1),
			Vector2i(-1, 2), Vector2i(1, 2), Vector2i(0, 3), Vector2i(-1, 3)]:
		if not diag.has(c):
			diag[c] = "grassland"
	var piece := TileOrientation.joined_piece(_world_from(diag), Vector2i(0, 1))
	assert_eq(piece["model"], "tile_road_m09")
	assert_eq(piece["steps"], 2, "edges 2 and 5 join, so the east-west model is turned two steps")

func test_a_fence_ends_in_a_post_rather_than_running_on() -> void:
	var world := _world_from(_line("fence", 2))
	assert_eq(TileOrientation.joined_piece(world, Vector2i(0, 0))["model"], "tile_fence_m01")
	var lone := _world_from({Vector2i(0, 0): "fence", Vector2i(1, 0): "grassland"})
	assert_eq(TileOrientation.joined_piece(lone, Vector2i(0, 0))["model"], "tile_fence_m00")

func test_every_joined_piece_has_a_committed_model_within_budget_and_the_hex() -> void:
	for id in TileOrientation.JOINED_IDS:
		var names := TileOrientation.joined_models(id)
		assert_gt(names.size(), 10, id + " has a model per rotation class")
		for model in names:
			_check_model(model, MODEL_TRIANGLE_LIMIT, true)

func test_every_crossing_type_and_biome_in_infrastructure_json_has_a_model() -> void:
	var data := JSON.parse_string(FileAccess.get_file_as_string("res://data/infrastructure.json")) as Dictionary
	var types: Array = []
	for record: Dictionary in data["infrastructure"]:
		types.append(record["crossing_type"])
		for biome: String in record["biome_sprite_variants"]:
			assert_true(biome in TileOrientation.CROSSING_BIOMES, biome + " is a known variant")
			assert_true(ResourceLoader.exists(WorldRenderer3D.MODEL_DIR + "crossing_%s_%s.glb"
					% [record["crossing_type"], biome]), "mid-span " + record["biome_sprite_variants"][biome])
	assert_eq(types.size(), 3)
	for model in TileOrientation.crossing_models(types):
		# A bridge stands on its road tile like a prop; every other piece is a whole hex.
		_check_model(model, MODEL_TRIANGLE_LIMIT, not model.ends_with(TileOrientation.SHAPE_BRIDGE))

func test_props_exist_and_are_small() -> void:
	for model in ["prop_car", "prop_truck", "prop_train", "prop_wagon"]:
		_check_model(model, PROP_TRIANGLE_LIMIT, false)

func _check_model(model: String, limit: int, tile_sized: bool) -> void:
	var scene := load(WorldRenderer3D.MODEL_DIR + model + ".glb") as PackedScene
	assert_not_null(scene, model + " imports")
	if scene == null:
		return
	var root := scene.instantiate()
	var mesh := WorldRenderer3D._first_mesh(root)
	root.free()
	assert_not_null(mesh, model + " has a mesh")
	var box := mesh.get_aabb()
	if tile_sized:
		assert_almost_eq(box.get_center().x, 0.0, HEX_TOLERANCE, model + ": centred on x")
		assert_almost_eq(box.position.y, -C.HEX_SKIRT, HEX_TOLERANCE, model + ": skirt depth")
		assert_lt(box.size.x, C.HEX_FLAT_TO_FLAT + HEX_TOLERANCE, model + ": within the hex")
	else:
		assert_lt(box.size.x, C.HEX_FLAT_TO_FLAT, model + ": a prop fits one tile")
		assert_gt(box.position.y, -HEX_TOLERANCE, model + ": it stands on the tile top")
	var triangles := 0
	for surface in mesh.get_surface_count():
		triangles += (mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	assert_lt(triangles, limit + 1, model + ": %d triangles" % triangles)

# --- crossings ----------------------------------------------------------------

func _span_world() -> WorldData:
	## Forest to the north of a road along row 1, grassland to the south.
	var cells := {}
	for q in range(-6, 7):
		for r in range(-2, 5):
			cells[Vector2i(q, r)] = "road" if r == 1 else ("forest" if r < 1 else "grassland")
	return _world_from(cells)

func test_a_two_tile_span_is_a_mid_piece_and_an_end_piece_turned_to_meet() -> void:
	var world := _span_world()
	var a := Vector2i(1, 1)
	var b := HexGrid.neighbor(a, 5)
	var covered := {a: "overpass", b: "overpass"}
	var pa := TileOrientation.crossing_piece(world, covered, a)
	var pb := TileOrientation.crossing_piece(world, covered, b)
	assert_string_ends_with(pa["model"], "_end")
	assert_string_ends_with(pb["model"], "_end")
	assert_ne(pa["steps"], pb["steps"], "the two ends face opposite ways")
	assert_eq(posmod(pa["steps"] - pb["steps"], 6), 3)
	# The closed end of each (-x of the model) faces the other tile.
	var toward_b := TileOrientation.basis_for(pa["steps"]) * Vector3.LEFT
	var want := (WorldView3D.tile_centre(b) - WorldView3D.tile_centre(a)).normalized()
	assert_almost_eq(toward_b.dot(want), 1.0, 1e-4)

func test_a_three_tile_span_has_a_mid_piece_between_two_ends() -> void:
	var world := _span_world()
	var a := Vector2i(1, 1)
	var m := HexGrid.neighbor(a, 5)
	var z := HexGrid.neighbor(m, 5)
	var covered := {a: "underpass", m: "underpass", z: "underpass"}
	var mid := TileOrientation.crossing_piece(world, covered, m)
	assert_false(String(mid["model"]).ends_with("_end") or String(mid["model"]).ends_with("_single"))
	assert_string_ends_with(TileOrientation.crossing_piece(world, covered, a)["model"], "_end")
	assert_string_ends_with(TileOrientation.crossing_piece(world, covered, z)["model"], "_end")

func test_a_lone_tile_is_a_single_piece_across_open_ground() -> void:
	var world := _span_world()
	var c := Vector2i(1, 1)
	var piece := TileOrientation.crossing_piece(world, {c: "corridor"}, c)
	assert_string_ends_with(piece["model"], "_single")
	var axis := TileOrientation.basis_for(piece["steps"]) * Vector3.RIGHT
	var open_a := HexGrid.neighbor(c, piece["steps"])
	var open_b := HexGrid.neighbor(c, piece["steps"] + 3)
	assert_false(world.is_hazardous(open_a) or world.is_hazardous(open_b), "the axis runs onto open ground")
	assert_almost_eq(axis.length(), 1.0, 1e-5)

func test_the_crossing_takes_its_biome_from_the_ground_around_it() -> void:
	var world := _span_world()
	var c := Vector2i(1, 1)
	var biome := TileOrientation.crossing_biome(world, {c: "overpass"}, c)
	assert_true(biome in TileOrientation.CROSSING_BIOMES)
	var forest_only := _world_from({Vector2i(0, 0): "road", Vector2i(1, 0): "forest", Vector2i(-1, 0): "forest",
			Vector2i(0, 1): "forest", Vector2i(0, -1): "alpine"})
	assert_eq(TileOrientation.crossing_biome(forest_only, {Vector2i(0, 0): "overpass"}, Vector2i(0, 0)), "forest")
	var alpine := _world_from({Vector2i(0, 0): "river", Vector2i(1, 0): "cliff", Vector2i(-1, 0): "alpine_meadow"})
	assert_eq(TileOrientation.crossing_biome(alpine, {Vector2i(0, 0): "overpass"}, Vector2i(0, 0)), "alpine")
	var bare := _world_from({Vector2i(0, 0): "road"})
	assert_eq(TileOrientation.crossing_biome(bare, {}, Vector2i(0, 0)), TileOrientation.DEFAULT_CROSSING_BIOME)

func test_an_overpass_keeps_its_road_and_gets_a_bridge_across_it() -> void:
	var world := _span_world()
	var c := Vector2i(1, 1)
	var covered := {c: "overpass", Vector2i(2, 1): "overpass"}
	var model := WorldRenderer3D.model_name(world, covered, c)
	assert_true(model.begins_with("tile_road_"), "the road stays visible under the span: " + model)
	var bridge := TileOrientation.bridge_for(world, covered, c)
	assert_eq(bridge["model"], "crossing_overpass_%s_bridge" % TileOrientation.crossing_biome(world, covered, c))
	# The bridge model's road runs along its +x, so after turning, +x follows the road
	# and the deck (along the model's other axis) crosses it.
	var road_dir := (WorldView3D.tile_centre(Vector2i(2, 1)) - WorldView3D.tile_centre(c)).normalized()
	var along := TileOrientation.basis_for(bridge["steps"]) * Vector3.RIGHT
	assert_almost_eq(absf(along.dot(road_dir)), 1.0, 1e-4)
	var across := TileOrientation.basis_for(bridge["steps"]) * Vector3.FORWARD
	assert_almost_eq(across.dot(road_dir), 0.0, 1e-4)

func test_other_covered_tiles_still_draw_a_crossing_piece() -> void:
	var world := _span_world()
	var c := Vector2i(1, 1)
	var model := WorldRenderer3D.model_name(world, {c: "underpass"}, c)
	assert_true(model.begins_with("crossing_underpass_"), model)
	assert_true(TileOrientation.bridge_for(world, {c: "underpass"}, c).is_empty())
	var river := _world_from({Vector2i(0, 0): "river", Vector2i(1, 0): "forest"})
	var over_river := WorldRenderer3D.model_name(river, {Vector2i(0, 0): "overpass"}, Vector2i(0, 0))
	assert_true(over_river.begins_with("crossing_overpass_"), over_river)
	assert_true(TileOrientation.bridge_for(river, {Vector2i(0, 0): "overpass"}, Vector2i(0, 0)).is_empty())
	assert_true(TileOrientation.bridge_for(world, {}, c).is_empty(), "no crossing, no bridge")

func test_road_axis_follows_a_straight_road_and_the_busiest_axis_of_a_bend() -> void:
	assert_eq(TileOrientation.road_axis(TileOrientation.STRAIGHT_MASK), 0)
	assert_eq(TileOrientation.road_axis(TileOrientation.rotate_mask(TileOrientation.STRAIGHT_MASK, 1)), 1)
	assert_eq(TileOrientation.road_axis(TileOrientation.rotate_mask(TileOrientation.STRAIGHT_MASK, 2)), 2)
	assert_eq(TileOrientation.road_axis(0b010011), 1, "edges 1 and 4 are the straight run through a junction")

# --- props --------------------------------------------------------------------

func test_props_sit_only_on_straight_road_and_rail_and_a_train_has_a_wagon() -> void:
	var road := _world_from(_line("road", 120))
	var cars := 0
	var trucks := 0
	for q in range(1, 119):
		var p := TileOrientation.prop_for(road, {}, Vector2i(q, 0))
		if p.is_empty():
			continue
		if p["model"] == "prop_car":
			cars += 1
		elif p["model"] == "prop_truck":
			trucks += 1
	assert_gt(cars, 0, "some road tiles carry a car")
	assert_gt(trucks, 0, "and some a truck")
	assert_lt(cars + trucks, 40, "but not most of them")
	var rail := _world_from(_line("railway", 200))
	var heads := 0
	for q in range(1, 199):
		var c := Vector2i(q, 0)
		var facing := TileOrientation.train_facing(rail, {}, c)
		if facing < 0:
			continue
		heads += 1
		assert_eq(TileOrientation.prop_for(rail, {}, c)["model"], "prop_train")
		var behind := HexGrid.neighbor(c, posmod(facing + 3, 6))
		assert_eq(TileOrientation.prop_for(rail, {}, behind).get("model", ""), "prop_wagon",
				"the tile behind a locomotive carries a wagon")
	assert_gt(heads, 0, "the track carries a train")
	assert_true(TileOrientation.prop_for(road, {Vector2i(5, 0): "overpass"}, Vector2i(5, 0)).is_empty(),
			"no prop on a covered tile")
