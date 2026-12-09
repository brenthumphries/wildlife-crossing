## Tests for WorldRenderer3D (the prism geometry, tile fills and agent
## interpolation) and the headless boot of Main under `--renderer=3d` (C53).
extends GutTest

const C := preload("res://scripts/systems/simulation_constants.gd")
## Godot compresses mesh normals; they come back within about 1e-4.
const NORMAL_TOLERANCE := 1e-3
const MAIN_SCENE := preload("res://scenes/Main.tscn")

func _fixture_world() -> WorldData:
	var registry := get_node("/root/SpeciesRegistry")
	var world := WorldData.new()
	var text := FileAccess.get_file_as_string("res://tests/fixtures/mechanics_world/sub_area_7.json")
	world.load_from_dict(JSON.parse_string(text), registry.tiles)
	return world

# --- prism ------------------------------------------------------------------

func test_the_prism_matches_the_hex_geometry_decision() -> void:
	var mesh := WorldRenderer3D.build_prism_mesh(C.HEX_FLAT_TO_FLAT, C.HEX_SKIRT)
	var aabb := mesh.get_aabb()
	assert_almost_eq(aabb.size.x, C.HEX_FLAT_TO_FLAT, 1e-4, "flat-to-flat across x (pointy-top)")
	assert_almost_eq(aabb.size.z, C.HEX_FLAT_TO_FLAT * 2.0 / sqrt(3.0), 1e-4, "point-to-point across z")
	assert_almost_eq(aabb.end.y, 0.0, 1e-5, "origin on the top surface")
	assert_almost_eq(aabb.position.y, -C.HEX_SKIRT, 1e-5, "skirt below it")
	assert_almost_eq(aabb.get_center().x, 0.0, 1e-5, "origin at the hex centre")
	assert_almost_eq(aabb.get_center().z, 0.0, 1e-5)

func test_the_prism_top_faces_up() -> void:
	var mesh := WorldRenderer3D.build_prism_mesh(C.HEX_FLAT_TO_FLAT, C.HEX_SKIRT)
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	assert_eq(verts.size(), 6 * 3 + 6 * 6, "a six-triangle fan and six two-triangle walls")
	# Godot stores normals compressed, so compare within its precision.
	for i in 18:
		assert_almost_eq(normals[i].dot(Vector3.UP), 1.0, NORMAL_TOLERANCE)
	# The first top triangle's winding agrees with its normal under Godot's
	# clockwise-front convention: (b - a) x (c - a) points down.
	var cross := (verts[1] - verts[0]).cross(verts[2] - verts[0])
	assert_lt(cross.y, 0.0)

func test_wall_normals_point_outward_and_level() -> void:
	var mesh := WorldRenderer3D.build_prism_mesh(C.HEX_FLAT_TO_FLAT, C.HEX_SKIRT)
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in range(18, verts.size()):
		assert_almost_eq(normals[i].y, 0.0, NORMAL_TOLERANCE)
		assert_gt(normals[i].dot(Vector3(verts[i].x, 0.0, verts[i].z)), 0.0, "outward at %d" % i)

# --- fills -------------------------------------------------------------------

func test_tiles_take_the_2d_tile_color_and_crossings_gold() -> void:
	var world := _fixture_world()
	var coords := world.all_coords()
	var a: Vector2i = coords[0]
	var b: Vector2i = coords[1]
	assert_eq(WorldRenderer3D.tile_fill(world, {}, a), WorldRenderer.tile_color(world, a))
	assert_eq(WorldRenderer3D.tile_fill(world, { b: true }, b), WorldRenderer.COLOR_COMPLETED_CROSSING)

# --- agents ------------------------------------------------------------------

func test_an_agent_is_drawn_between_its_previous_and_current_tile() -> void:
	var a := { "coord": Vector2i(3, 2), "path": [Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 2)], "idx": 1 }
	var from := WorldView3D.tile_centre(Vector2i(2, 2))
	var to := WorldView3D.tile_centre(Vector2i(3, 2))
	assert_eq(WorldRenderer3D.agent_position(a, 0.0), from)
	assert_eq(WorldRenderer3D.agent_position(a, 1.0), to)
	assert_true(WorldRenderer3D.agent_position(a, 0.5).is_equal_approx(from.lerp(to, 0.5)))
	assert_eq(WorldRenderer3D.agent_position(a, 7.0), to, "alpha is clamped")

func test_an_agent_with_no_step_behind_it_sits_on_its_tile() -> void:
	var here := WorldView3D.tile_centre(Vector2i(5, 5))
	assert_eq(WorldRenderer3D.agent_position({ "coord": Vector2i(5, 5), "path": [], "idx": 0 }, 0.3), here)
	assert_eq(WorldRenderer3D.agent_position(
			{ "coord": Vector2i(5, 5), "path": [Vector2i(5, 5), Vector2i(6, 5)], "idx": 0 }, 0.3), here)
	assert_eq(WorldRenderer3D.agent_position(
			{ "coord": Vector2i(5, 5), "path": [Vector2i(1, 1), Vector2i(2, 1)], "idx": 1 }, 0.3), here,
			"a path that no longer matches the agent")

func test_tick_fraction_stays_between_zero_and_one() -> void:
	var sim := Simulation.new()
	assert_eq(sim.tick_fraction(), 0.0)
	sim.free()

# --- boot --------------------------------------------------------------------

## `--renderer=3d` loads Bow Valley as prisms under the orbit camera without
## errors; the UI layers are unchanged.
func test_main_boots_bow_valley_in_3d() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	add_child_autofree(main)
	await wait_process_frames(3)
	assert_eq(main.renderer_choice, WorldView.RENDERER_3D)
	assert_true(main.world_view() is WorldView3D)
	var renderer := main.get_node("World3D") as WorldRenderer3D
	assert_not_null(renderer)
	assert_eq(renderer.tile_count(), main.sim.world.all_coords().size(), "one prism per tile")
	assert_gt(renderer.tile_count(), 0)
	assert_eq(main.sim.active_sub_area_id, Main.TUTORIAL_SUB_AREA)
	var rig := main.get_node("CameraRig3D") as CameraRig3D
	assert_true(rig.camera.current)
	assert_null(main.get_node_or_null("WorldRenderer"), "no 2D renderer alongside")
	var layers := main.find_children("*", "CanvasLayer", false, false)
	assert_gt(layers.size(), 1, "the HUD and modals stay on CanvasLayers")

func test_main_still_boots_in_2d_by_default() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	add_child_autofree(main)
	await wait_process_frames(2)
	assert_eq(main.renderer_choice, WorldView.DEFAULT_RENDERER)
	assert_eq(WorldView.DEFAULT_RENDERER, WorldView.RENDERER_2D)
	assert_true(main.world_view() is WorldView2D)
	assert_null(main.get_node_or_null("World3D"))

# --- Blender models (C57) ----------------------------------------------------

func test_model_name_picks_a_variant_of_the_tile_model_and_skips_seasonal_states() -> void:
	var world := _fixture_world()
	var seen := {}
	for c in world.all_coords():
		var model := WorldRenderer3D.model_name(world, {}, c)
		if world.is_frozen(c) or world.is_flooded(c):
			assert_eq(model, "", "a frozen or flooded tile keeps its state-coloured prism")
			continue
		seen[model] = true
		var id := world.tile_at(c)
		assert_true(model == "tile_" + id or model == "tile_%s_v2" % id,
				"a model is named for its tile id (and variant): " + model)
	assert_gt(seen.size(), 0, "the fixture has at least one tile with a model")

func test_variants_are_stable_and_spread() -> void:
	var counts := [0, 0]
	for q in 30:
		for r in 30:
			var c := Vector2i(q - 10, r - 10)
			var v := WorldRenderer3D.variant_index(c, 2)
			assert_eq(v, WorldRenderer3D.variant_index(c, 2), "a cell's variant never changes")
			counts[v] += 1
	assert_gt(counts[0], 300, "both variants are used")
	assert_gt(counts[1], 300, "both variants are used")
	assert_eq(WorldRenderer3D.variant_index(Vector2i(3, 4), 1), 0)

func test_every_tile_id_has_a_committed_model() -> void:
	var file := FileAccess.open("res://data/tiles.json", FileAccess.READ)
	var ids: Array = []
	for record: Dictionary in (JSON.parse_string(file.get_as_text()) as Dictionary)["tiles"]:
		ids.append(record["id"])
	assert_eq(ids.size(), 19, "tiles.json holds nineteen ids")
	for id: String in ids:
		assert_true(WorldRenderer3D.TILE_VARIANTS.has(id), id + " is listed")
		assert_true(ResourceLoader.exists(WorldRenderer3D.MODEL_DIR + "tile_" + id + ".glb"),
				id + " has a model")
		if int(WorldRenderer3D.TILE_VARIANTS[id]) > 1:
			assert_true(ResourceLoader.exists(WorldRenderer3D.MODEL_DIR + "tile_" + id + "_v2.glb"),
					id + " has its second variant")

func test_a_covered_forest_tile_under_an_overpass_gets_the_overpass_model() -> void:
	var world := _fixture_world()
	for c in world.all_coords():
		if world.tile_at(c) == "forest" and not world.is_hazardous(c):
			assert_eq(WorldRenderer3D.model_name(world, {c: "overpass"}, c),
					WorldRenderer3D.OVERPASS_FOREST_MODEL)
			assert_eq(WorldRenderer3D.model_name(world, {c: "corridor"}, c), "",
					"other crossing types have no model yet")
			return
	fail_test("the fixture has no forest tile")

func test_the_committed_models_follow_the_hex_geometry() -> void:
	var names: Array[String] = ["crossing_overpass_forest"]
	for id: String in WorldRenderer3D.TILE_VARIANTS:
		names.append("tile_" + id)
		if int(WorldRenderer3D.TILE_VARIANTS[id]) > 1:
			names.append("tile_" + id + "_v2")
	for model in names:
		var scene := load(WorldRenderer3D.MODEL_DIR + model + ".glb") as PackedScene
		assert_not_null(scene, model + " imports")
		var root := scene.instantiate()
		var mesh := WorldRenderer3D._first_mesh(root)
		root.free()
		assert_not_null(mesh, model + " has a mesh")
		var box := mesh.get_aabb()
		assert_almost_eq(box.size.x, C.HEX_FLAT_TO_FLAT, 1e-3, model + ": flat-to-flat across x")
		assert_almost_eq(box.position.y, -C.HEX_SKIRT, 1e-3, model + ": skirt depth")
		assert_gt(box.end.y, -1e-3, model + ": the top surface is at the origin or above")
		assert_almost_eq(box.get_center().x, 0.0, 1e-3, model + ": centred on x")
		var triangles := 0
		for surface in mesh.get_surface_count():
			triangles += (mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		assert_lt(triangles, 251, model + ": within the 250-triangle tile budget")
