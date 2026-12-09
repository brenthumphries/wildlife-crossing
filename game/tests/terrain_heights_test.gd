## Tests for TerrainHeights and elevation in the 3D view (C54): tile tops from the world files, skirts, picking raised tiles and hidden far tiles at shallow tilt, camera clearance, and that the simulation never reads elevation.
extends GutTest

const STEP := SimulationConstants.HEX_ELEVATION_STEP
const SKIRT := SimulationConstants.HEX_SKIRT
const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
const VIEWPORT_SIZE := Vector2i(1280, 720)

func _flat_grid() -> Array[Vector2i]:
	var coords: Array[Vector2i] = []
	for q in range(-4, 24):
		for r in range(-2, 24):
			coords.append(Vector2i(q, r))
	return coords

func _terrain_with(tops: Dictionary) -> TerrainHeights:
	var t := TerrainHeights.new()
	for c: Vector2i in tops:
		t.set_top(c, tops[c])
	return t

func _rig_in_viewport() -> CameraRig3D:
	var vp := SubViewport.new()
	vp.size = VIEWPORT_SIZE
	vp.own_world_3d = true
	add_child_autofree(vp)
	var rig := CameraRig3D.new()
	vp.add_child(rig)
	return rig

## The real Bow Valley file, loaded the way Simulation loads it.
func _real_bow_valley() -> WorldData:
	var tiles: Dictionary = {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/tiles.json"))
	for tile: Dictionary in parsed["tiles"]:
		tiles[tile["id"]] = tile
	var world := WorldData.new()
	world.load_from_dict(WorldData.parse_file("res://data/world/sub_area_7.json"), tiles)
	return world

# --- heights from the world files -------------------------------------------

func test_tops_come_from_world_elevation_times_the_step() -> void:
	var world := _real_bow_valley()
	var t := TerrainHeights.new()
	t.load_world(world)
	var seen_raised := false
	for c in world.all_coords():
		assert_almost_eq(t.top(c), world.elevation_at(c) * STEP, 1e-6)
		seen_raised = seen_raised or world.elevation_at(c) > 0
	assert_true(seen_raised, "the real Bow Valley file carries elevation")

func test_an_unlisted_tile_is_at_zero_and_an_empty_field_is_flat() -> void:
	var t := TerrainHeights.new()
	assert_eq(t.top(Vector2i(3, 3)), 0.0)
	assert_true(t.is_flat())

func test_tile_to_world_answers_on_the_top_surface() -> void:
	var t := _terrain_with({ Vector2i(2, 2): 1.5 })
	var view := WorldView3D.new(null, t)
	assert_eq(view.tile_to_world(Vector2i(2, 2)).y, 1.5)
	assert_eq(view.tile_to_world(Vector2i(0, 0)).y, 0.0)

# --- skirts ------------------------------------------------------------------

func test_a_tile_as_high_as_its_neighbours_keeps_the_plain_skirt() -> void:
	var tops := {}
	for c in _flat_grid():
		tops[c] = 2.0
	assert_almost_eq(_terrain_with(tops).skirt_depth(Vector2i(5, 5)), SKIRT, 1e-6)

func test_a_raised_tile_walls_reach_below_its_lowest_neighbour() -> void:
	var c := Vector2i(5, 5)
	var tops := {}
	for g in _flat_grid():
		tops[g] = 0.0
	tops[c] = 6.0                      # a 1.5 km hill amid flat ground
	var t := _terrain_with(tops)
	var depth := t.skirt_depth(c)
	assert_gte(depth, 6.0 + SKIRT - 1e-6, "no gap between the wall foot and the lower neighbour")
	for n in HexGrid.neighbors(c):
		assert_lte(t.top(c) - depth, t.top(n) - SKIRT + 1e-6, "foot is below neighbour %s" % [n])

func test_the_edge_of_the_board_counts_as_the_lowest_level() -> void:
	var t := _terrain_with({ Vector2i(0, 0): 3.0, Vector2i(1, 0): -1.0 })
	assert_gte(t.skirt_depth(Vector2i(0, 0)), 3.0 + 1.0 + SKIRT - 1e-6)
	assert_almost_eq(t.floor_height(), -1.0, 1e-6)

func test_prism_transform_puts_the_top_at_the_height_and_stretches_only_the_wall() -> void:
	var c := Vector2i(4, 3)
	var t := _terrain_with({ c: 2.0, Vector2i(5, 3): 0.0 })
	var xf := WorldRenderer3D.prism_transform(t, c)
	assert_almost_eq(xf.origin.y, 2.0, 1e-6)
	var mesh := WorldRenderer3D.build_prism_mesh(HEX, SKIRT)
	var box := xf * mesh.get_aabb()
	assert_almost_eq(box.end.y, 2.0, 1e-5, "top face stays on the height")
	assert_almost_eq(box.position.y, 2.0 - t.skirt_depth(c), 1e-5)

func test_an_agent_walks_on_the_raised_surface() -> void:
	var t := _terrain_with({ Vector2i(2, 2): 1.0, Vector2i(3, 2): 3.0 })
	var a := { "coord": Vector2i(3, 2), "path": [Vector2i(2, 2), Vector2i(3, 2)], "idx": 1 }
	assert_almost_eq(WorldRenderer3D.agent_position(a, 0.0, t).y, 1.0, 1e-6)
	assert_almost_eq(WorldRenderer3D.agent_position(a, 1.0, t).y, 3.0, 1e-6)
	assert_almost_eq(WorldRenderer3D.agent_position(a, 0.5, t).y, 2.0, 1e-6)

# --- picking -----------------------------------------------------------------

func test_a_flat_field_picks_exactly_as_the_ground_plane_does() -> void:
	var t := TerrainHeights.new()
	var origin := Vector3(7.0, 20.0, 30.0)
	var dir := Vector3(0.1, -0.8, -0.5).normalized()
	assert_eq(t.tile_under_ray(origin, dir, Vector2i.ZERO),
			WorldView3D.tile_under_ray(origin, dir, Vector2i.ZERO))

func test_a_ray_that_never_comes_down_gives_the_fallback() -> void:
	var t := _terrain_with({ Vector2i(1, 1): 2.0 })
	assert_eq(t.tile_under_ray(Vector3(0, 5, 0), Vector3(0, 0.3, -1).normalized(), Vector2i(9, 9)), Vector2i(9, 9))

func test_a_ray_down_onto_a_raised_top_picks_that_tile() -> void:
	var c := Vector2i(6, 4)
	var t := _terrain_with({ c: 4.0 })
	var origin := WorldView3D.tile_centre(c) + Vector3(0.0, 30.0, 0.0)
	assert_eq(t.tile_under_ray(origin, Vector3.DOWN, Vector2i.ZERO), c)

## A slanted ray that would land on a far ground tile but passes through a
## raised top on the way picks the raised tile, not the one behind it.
## Built from the hill: the ray crosses its centre 4.5 units up, falling
## 0.5 per unit of ground (26.6 degrees: a shallow look).
func _hill_scene(hill_top: float) -> Dictionary:
	var hill := Vector2i(8, 14)
	var over_hill := WorldView3D.tile_centre(hill) + Vector3(0.0, 4.5, 0.0)
	var origin := over_hill + Vector3(0.0, 4.5, 9.0)
	var dir := Vector3(0.0, -0.5, -1.0).normalized()
	var far := WorldView3D.coord_at_ground(over_hill + Vector3(0.0, -4.5, -9.0))
	return { "hill": hill, "origin": origin, "dir": dir, "far": far, "terrain": _terrain_with({ hill: hill_top }) }

func test_a_near_hill_hides_the_far_tile_behind_it() -> void:
	var s := _hill_scene(6.0)                          # top 6.0, above the ray there
	var flat := TerrainHeights.new()
	assert_eq(flat.tile_under_ray(s["origin"], s["dir"], Vector2i.ZERO), s["far"], "flat ground: the far tile")
	assert_ne(s["far"], s["hill"])
	assert_eq((s["terrain"] as TerrainHeights).tile_under_ray(s["origin"], s["dir"], Vector2i.ZERO),
			s["hill"], "the near hill is picked, not the far tile")

func test_a_low_hill_under_the_ray_does_not_hide_the_far_tile() -> void:
	var s := _hill_scene(1.0)                          # well under the ray: no occlusion
	assert_eq((s["terrain"] as TerrainHeights).tile_under_ray(s["origin"], s["dir"], Vector2i.ZERO), s["far"])

## The seam end to end at the shallowest tilt: every tile drawn at a screen point
## is the tile picked there, hills and all, wherever the camera has turned.
func test_screen_picks_raised_tiles_at_shallow_tilt() -> void:
	var tops := {}
	for c in _flat_grid():
		tops[c] = (1.0 + sin(c.x * 0.35) * cos(c.y * 0.3)) * 0.75     # rolling 0..1.5 units
	var t := _terrain_with(tops)
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig, t)
	view.frame_tile(Vector2i(10, 10), 40.0)
	rig.set_pitch(SimulationConstants.CAMERA_PITCH_MIN_DEG)
	var misses := 0
	var tried := 0
	for yaw in [0.0, 1.3, -2.2]:
		rig.set_yaw(yaw)
		for c in [Vector2i(10, 10), Vector2i(12, 9), Vector2i(8, 12), Vector2i(11, 7), Vector2i(9, 14)]:
			var screen := rig.camera.unproject_position(view.tile_to_world(c))
			var picked := view.screen_to_tile(screen)
			tried += 1
			# A tile's top centre can be legitimately hidden by a taller tile in front.
			if picked != c:
				misses += 1
				assert_gt(t.top(picked), t.top(c) - 1e-6, "%s hid %s only by being taller or level" % [picked, c])
	assert_lt(misses, tried / 2, "most tops are seen")

func test_screen_pick_on_a_lone_hill_matches_its_drawn_top() -> void:
	var hill := Vector2i(10, 10)
	var t := _terrain_with({ hill: 5.0 })
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig, t)
	view.frame_tile(hill, 40.0)
	for pitch in [SimulationConstants.CAMERA_PITCH_MIN_DEG, 55.0, SimulationConstants.CAMERA_PITCH_MAX_DEG]:
		rig.set_pitch(pitch)
		var screen := rig.camera.unproject_position(view.tile_to_world(hill))
		assert_eq(view.screen_to_tile(screen), hill, "pitch %s" % [pitch])

# --- camera ------------------------------------------------------------------

func test_the_pivot_rides_the_terrain_smoothly() -> void:
	var a := Vector2i(5, 5)
	var b := Vector2i(6, 5)
	var t := _terrain_with({ a: 2.0, b: 4.0 })
	assert_almost_eq(t.smooth_at(WorldView3D.tile_centre(a).x, WorldView3D.tile_centre(a).z), 2.0, 1e-5)
	var mid := (WorldView3D.tile_centre(a) + WorldView3D.tile_centre(b)) * 0.5
	var h := t.smooth_at(mid.x, mid.z)
	assert_gt(h, 2.0)
	assert_lt(h, 4.0)

func test_framing_a_raised_sub_area_lifts_the_pivot() -> void:
	var t := _terrain_with({ Vector2i(10, 10): 5.0 })
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig, t)
	view.frame_tile(Vector2i(10, 10), 40.0)
	assert_almost_eq(rig.pivot.y, 5.0, 1e-4)

func test_the_camera_never_sits_inside_terrain() -> void:
	var tops := {}
	for c in _flat_grid():
		tops[c] = 9.0 if (c.x + c.y) % 5 == 0 else 0.0
	var t := _terrain_with(tops)
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig, t)
	view.bound_to(_flat_grid())
	view.frame_tile(Vector2i(10, 10), 90.0)    # a close zoom
	for pitch in [35.0, 60.0, 82.0]:
		for yaw in [0.0, 1.0, 2.0, -1.5]:
			rig.set_pitch(pitch)
			rig.set_yaw(yaw)
			for pq in range(6, 14):
				rig.set_pivot(WorldView3D.tile_centre(Vector2i(pq, 10)))
				var p := rig.camera.position
				assert_gte(p.y, t.surface_at(p.x, p.z) + SimulationConstants.CAMERA_TERRAIN_CLEARANCE - 1e-4,
						"pitch %s yaw %s q %s" % [pitch, yaw, pq])

func test_a_flat_board_leaves_the_camera_where_it_was() -> void:
	var rig := _rig_in_viewport()
	var view := WorldView3D.new(rig)
	view.frame_tile(Vector2i(5, 5), 40.0)
	assert_eq(rig.pivot.y, 0.0)
	var expected := rig.pivot + CameraRig3D.boom_offset(rig.yaw, rig.pitch_deg, rig.distance)
	assert_true(rig.camera.position.is_equal_approx(expected))

# --- the simulation does not read elevation ----------------------------------

func test_no_simulation_script_reads_elevation() -> void:
	var offenders: Array[String] = []
	var dir := DirAccess.open("res://scripts/systems")
	assert_not_null(dir)
	for file in dir.get_files():
		if not file.ends_with(".gd") or file == "world_data.gd" or file == "simulation_constants.gd":
			continue
		var text := FileAccess.get_file_as_string("res://scripts/systems/" + file)
		if text.contains("elevation_at") or text.contains("_elevation") or text.contains("\"elevation\""):
			offenders.append(file)
	assert_eq(offenders, [], "only WorldData stores elevation, for the view")

func test_the_view_data_does_not_change_pathing_or_the_grid() -> void:
	var world := _real_bow_valley()
	var coords := world.all_coords()
	var t := TerrainHeights.new()
	t.load_world(world)
	assert_eq(world.all_coords(), coords, "loading heights leaves the world as it was")
