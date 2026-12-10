## Tests for WorldOverlays3D (C55): the connectivity heat, build preview, segment hover and hotspot rings as decals on the 3D terrain.
extends GutTest

const MECHANICS_WORLD := "res://tests/fixtures/mechanics_world/"
const AREA := 7
const SEG_ID := "s7_trans_canada_bow_a"
const HOT_TILE := Vector2i(12, 5)
const SPAN_TILE := Vector2i(13, 5)
## Two ramp ends over any terrain fill must stay at least this far apart in
## linear RGB distance, and differ in lightness, to stay legible under lighting.
const MIN_RAMP_SEPARATION := 0.12
const MIN_RAMP_LIGHTNESS_GAP := 0.04
## The lit-to-shadowed range of a tile top, from the sun-plus-ambient light.
const LIGHT_LEVELS := [0.45, 0.75, 1.0]

func _load_json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _registries() -> Dictionary:
	var tiles: Dictionary = {}
	for t: Dictionary in _load_json("res://data/tiles.json")["tiles"]:
		tiles[t["id"]] = t
	var species: Dictionary = {}
	for sp: Dictionary in _load_json("res://data/species_stats.json")["species"]:
		species[sp["id"]] = sp
	var infra: Dictionary = {}
	for c: Dictionary in _load_json("res://data/infrastructure.json")["infrastructure"]:
		infra[c["crossing_type"]] = c
	var segs: Dictionary = {}
	for sg: Dictionary in _load_json(MECHANICS_WORLD + "segments.json")["segments"]:
		segs[sg["id"]] = sg
	return { "tiles": tiles, "species": species, "infrastructure": infra, "segments": segs,
		"biome_groups": _load_json("res://data/biome_groups.json") }

func _sim() -> Simulation:
	var sim := Simulation.new()
	autofree(sim)
	sim.load_world(AREA, _registries(), 42, MECHANICS_WORLD)
	return sim

## A renderer in the tree over the fixture world, with its overlays ready.
func _renderer(sim: Simulation) -> WorldRenderer3D:
	var r := WorldRenderer3D.new()
	r.sim = sim
	add_child_autofree(r)
	return r

func _build_mode(sim: Simulation) -> BuildMode:
	var mode := BuildMode.new()
	mode.setup(sim.world, sim.infrastructure, _registries()["segments"][SEG_ID], "overpass", 100)
	return mode

func _overlay_for(sim: Simulation) -> ConnectivityOverlay:
	var o := ConnectivityOverlay.new()
	autofree(o)
	o.setup(sim.world, sim.graph, _registries()["segments"].values())
	return o

func _count(node: MultiMeshInstance3D) -> int:
	return node.multimesh.instance_count

func _shown(r: WorldRenderer3D, layer_name: String) -> Array:
	return r.overlays.shown(layer_name)

func _layer(r: WorldRenderer3D, layer_name: String) -> MultiMeshInstance3D:
	return r.overlays.get_node(layer_name) as MultiMeshInstance3D

# --- geometry ------------------------------------------------------------------

func test_hex_decal_is_flat_faces_up_and_is_the_requested_width() -> void:
	var mesh := WorldOverlays3D.build_hex_mesh(2.0)
	var aabb := mesh.get_aabb()
	assert_almost_eq(aabb.size.x, 2.0, 1e-4, "flat to flat across x")
	assert_almost_eq(aabb.size.y, 0.0, 1e-4, "flat")
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var cross := (verts[1] - verts[0]).cross(verts[2] - verts[0])
	assert_lt(cross.y, 0.0, "wound to face up under Godot's clockwise-front rule")

func test_ring_is_an_annulus_around_the_origin() -> void:
	var mesh := WorldOverlays3D.build_ring_mesh(0.8, 0.2)
	var verts: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var lo := INF
	var hi := 0.0
	for v in verts:
		lo = minf(lo, v.length())
		hi = maxf(hi, v.length())
		assert_almost_eq(v.y, 0.0, 1e-6)
	assert_almost_eq(lo, 0.7, 1e-4)
	assert_almost_eq(hi, 0.9, 1e-4)

func test_ring_fits_inside_one_tile() -> void:
	var outer := WorldOverlays3D.HEX * 0.5 * WorldOverlays3D.RING_RADIUS_FRACTION \
			+ WorldOverlays3D.RING_WIDTH * 0.5
	assert_lt(outer, WorldOverlays3D.HEX * 0.5, "inside the flat-to-flat inscribed circle")

# --- following elevation ---------------------------------------------------------

func test_decals_sit_on_the_raised_top_and_layers_stack_upward() -> void:
	var heights := TerrainHeights.new()
	heights.set_top(Vector2i(2, 1), 1.5)
	var base := WorldOverlays3D.decal_transform(heights, Vector2i(2, 1), 0)
	var tile := WorldView3D.tile_centre(Vector2i(2, 1))
	assert_almost_eq(base.origin.x, tile.x, 1e-5)
	assert_almost_eq(base.origin.z, tile.z, 1e-5)
	assert_almost_eq(base.origin.y, 1.5 + WorldOverlays3D.DECAL_LIFT, 1e-5)
	var top := WorldOverlays3D.decal_transform(heights, Vector2i(2, 1), 4)
	assert_gt(top.origin.y, base.origin.y)
	var flat := WorldOverlays3D.decal_transform(heights, Vector2i(9, 9), 0)
	assert_almost_eq(flat.origin.y, WorldOverlays3D.DECAL_LIFT, 1e-5, "an unlisted tile sits at 0")

func test_a_decal_given_a_rise_floats_over_the_model_on_its_tile() -> void:
	var heights := TerrainHeights.new()
	var plain := WorldOverlays3D.decal_transform(heights, Vector2i.ZERO, 0)
	var over := WorldOverlays3D.decal_transform(heights, Vector2i.ZERO, 0, 0.9)
	assert_almost_eq(over.origin.y - plain.origin.y, 0.9, 1e-5)

func test_heat_clears_the_tallest_tile_model_in_the_scene() -> void:
	var sim := _sim()
	var r := _renderer(sim)
	var tallest := 0.0
	for c in sim.world.all_coords():
		tallest = maxf(tallest, r.rise_at(c))
	if tallest == 0.0:
		pending("no tile models are imported in this clone")
		return
	var c0: Vector2i = sim.world.all_coords().filter(func(c: Vector2i) -> bool: return r.rise_at(c) == tallest)[0]
	var o := _overlay_for(sim)
	r.connectivity_overlay = o
	o.activate()
	await wait_process_frames(2)
	for cell: Dictionary in r.overlays.shown("Heat"):
		if cell["coord"] == c0:
			assert_gt(cell["origin"].y, r.terrain.top(c0) + tallest, "over the canopy, not inside it")
			return
	pass_test("the tallest tile has no heat value (off habitat)")

func test_decal_lift_clears_the_surface_but_stays_under_the_step_to_a_neighbour() -> void:
	var top_layer := WorldOverlays3D.DECAL_LIFT + 4 * WorldOverlays3D.LAYER_STEP
	assert_gt(WorldOverlays3D.DECAL_LIFT, 0.0)
	assert_lt(top_layer, SimulationConstants.HEX_ELEVATION_STEP, "never reads as a different level")

func test_decals_are_unshaded_blended_and_depth_tested() -> void:
	var m := WorldOverlays3D.decal_material(1)
	assert_eq(m.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "light does not change the ramp")
	assert_eq(m.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA)
	assert_false(m.no_depth_test, "a hill in front hides the decal at shallow tilt")

# --- 1. connectivity heat ---------------------------------------------------------

func test_heat_is_empty_until_the_overlay_is_active() -> void:
	var sim := _sim()
	var o := _overlay_for(sim)
	assert_eq(WorldOverlays3D.heat_cells(o, sim.world).size(), 0, "hidden outside segment mode")
	assert_eq(WorldOverlays3D.heat_cells(null, sim.world).size(), 0, "no overlay, no heat")
	o.activate()
	assert_gt(WorldOverlays3D.heat_cells(o, sim.world).size(), 0)

func test_heat_colours_match_the_overlays_cached_ramp() -> void:
	var sim := _sim()
	var o := _overlay_for(sim)
	o.activate()
	for cell: Array in WorldOverlays3D.heat_cells(o, sim.world):
		var c: Vector2i = cell[0]
		var col: Color = cell[1]
		if o.is_pulse_tile(c):
			assert_eq(col.r, ConnectivityOverlay.COLOR_FRAGMENTED.r)
		else:
			var base := o.tile_color(c)
			assert_eq(Color(col.r, col.g, col.b), Color(base.r, base.g, base.b))
			assert_almost_eq(col.a, minf(base.a + WorldOverlays3D.HEAT_ALPHA_BOOST, WorldOverlays3D.HEAT_ALPHA_MAX), 1e-5)
		assert_gt(col.a, 0.0)

func test_the_overpass_span_lies_on_the_ground_under_its_bridges() -> void:
	var sim := _sim()
	var placed: Array[Vector2i] = []
	for pair: Array in _registries()["segments"][SEG_ID]["tiles"]:
		var c := Vector2i(int(pair[0]), int(pair[1]))
		if sim.world.tile_at(c) == "road" and sim.infrastructure.place(c, "overpass"):
			placed.append(c)
	assert_gt(placed.size(), 0, "the fixture segment has road tiles to cover")
	assert_true(sim.infrastructure.try_complete(SEG_ID, "overpass"), "the span completes")
	var covered := sim.infrastructure.coverage()
	placed = placed.filter(func(c: Vector2i) -> bool: return covered.has(c))
	var r := _renderer(sim)
	r.refresh_colors()
	await wait_process_frames(2)
	var span: Array = r.overlays.shown("CrossingSpan")
	assert_eq(span.size(), placed.size())
	var bridges := 0
	for biome: String in TileOrientation.CROSSING_BIOMES:
		bridges += r.model_instance_count("crossing_overpass_%s_bridge" % biome)
	assert_eq(bridges, placed.size(), "one bridge across every covered road tile")
	for cell: Dictionary in span:
		var c: Vector2i = cell["coord"]
		assert_almost_eq(cell["origin"].y, r.terrain.top(c) + WorldOverlays3D.DECAL_LIFT, 1e-4,
				"the gold lies on the ground")
		assert_lt(cell["origin"].y, r.terrain.top(c) + r.rise_at(c), "the bridge stands above it")

func test_heat_draws_on_the_terrain_in_the_scene() -> void:
	var sim := _sim()
	var r := _renderer(sim)
	var o := _overlay_for(sim)
	r.connectivity_overlay = o
	await wait_process_frames(2)
	assert_eq(_count(_layer(r, "Heat")), 0, "inactive: nothing drawn")
	o.activate()
	await wait_process_frames(2)
	var n := _count(_layer(r, "Heat"))
	assert_eq(n, WorldOverlays3D.heat_cells(o, sim.world).size())
	assert_gt(n, 0)
	var first: Dictionary = r.overlays.shown("Heat")[0]
	assert_almost_eq(first["origin"].y,
			r.terrain.top(first["coord"]) + r.rise_at(first["coord"]) + WorldOverlays3D.DECAL_LIFT, 1e-4)
	o.deactivate()
	await wait_process_frames(2)
	assert_eq(_count(_layer(r, "Heat")), 0, "clears when segment mode ends")

func test_ramp_stays_legible_under_every_light_level_over_every_terrain() -> void:
	var fills: Array[Color] = [TilePalette.COLOR_FOREST, TilePalette.COLOR_ALPINE,
			TilePalette.COLOR_OTHER, TilePalette.COLOR_FROZEN_RIVER, TilePalette.COLOR_FLOODED]
	var a := ConnectivityOverlay.OVERLAY_OPACITY
	for fill in fills:
		for light: float in LIGHT_LEVELS:
			var lit := Color(fill.r * light, fill.g * light, fill.b * light)
			var warm := lit.lerp(ConnectivityOverlay.COLOR_FRAGMENTED, a)
			var teal := lit.lerp(ConnectivityOverlay.COLOR_CONNECTED, a)
			assert_gt(_distance(warm.srgb_to_linear(), teal.srgb_to_linear()), MIN_RAMP_SEPARATION,
					"orange and teal apart over %s at light %.2f" % [fill, light])
			# The decal is unshaded, so the overlay's own colour does not dim with the light.
			assert_gt(a, 0.0)

func test_ramp_differs_in_lightness_as_well_as_hue() -> void:
	var l1 := _luma(ConnectivityOverlay.COLOR_FRAGMENTED)
	var l2 := _luma(ConnectivityOverlay.COLOR_CONNECTED)
	assert_gt(absf(l1 - l2), MIN_RAMP_LIGHTNESS_GAP, "readable without hue (art-direction §6)")

func _distance(a: Color, b: Color) -> float:
	return Vector3(a.r - b.r, a.g - b.g, a.b - b.b).length()

func _luma(c: Color) -> float:
	var l := c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b

# --- 2. build preview ---------------------------------------------------------------

func test_hover_is_green_for_a_span_tile_red_elsewhere_and_absent_off_the_board() -> void:
	var sim := _sim()
	var mode := _build_mode(sim)
	assert_eq(WorldOverlays3D.hover_color(mode, sim.world, HOT_TILE), TilePalette.COLOR_BUILD_HOVER_VALID)
	assert_eq(WorldOverlays3D.hover_color(mode, sim.world, Vector2i(0, 0)), TilePalette.COLOR_BUILD_HOVER_INVALID)
	assert_null(WorldOverlays3D.hover_color(mode, sim.world, Vector2i(900, 900)))
	assert_null(WorldOverlays3D.hover_color(null, sim.world, HOT_TILE), "no build mode, no preview")

func test_build_preview_shows_chosen_tiles_and_the_hover_in_the_scene() -> void:
	var sim := _sim()
	var r := _renderer(sim)
	await wait_process_frames(1)
	assert_eq(_count(_layer(r, "BuildChosen")) + _count(_layer(r, "BuildHover")), 0, "none outside build mode")
	var mode := _build_mode(sim)
	mode.toggle(HOT_TILE)
	r.build_mode = mode
	r.build_hover = SPAN_TILE
	await wait_process_frames(2)
	assert_eq(_count(_layer(r, "BuildChosen")), 1)
	assert_eq(_count(_layer(r, "BuildHover")), 1)
	assert_eq(_shown(r, "BuildHover")[0]["color"], TilePalette.COLOR_BUILD_HOVER_VALID)
	var chosen: Vector3 = _shown(r, "BuildChosen")[0]["origin"]
	assert_almost_eq(chosen.y, r.terrain.top(HOT_TILE) + r.rise_at(HOT_TILE) + WorldOverlays3D.DECAL_LIFT + 2 * WorldOverlays3D.LAYER_STEP, 1e-4)
	r.build_mode = null
	await wait_process_frames(2)
	assert_eq(_count(_layer(r, "BuildChosen")) + _count(_layer(r, "BuildHover")), 0, "cancel clears it")

func test_the_hover_follows_the_inspect_point_main_resolves() -> void:
	# Main sets build_hover from `_pointer_position()`, which after a touch is the
	# router's last long-press, so a finger drives the same decal as the mouse.
	var sim := _sim()
	var r := _renderer(sim)
	r.build_mode = _build_mode(sim)
	r.build_hover = HOT_TILE
	await wait_process_frames(2)
	var at: Vector3 = _shown(r, "BuildHover")[0]["origin"]
	assert_almost_eq(at.x, WorldView3D.tile_centre(HOT_TILE).x, 1e-4)
	r.build_hover = SPAN_TILE
	await wait_process_frames(2)
	at = _shown(r, "BuildHover")[0]["origin"]
	assert_almost_eq(at.x, WorldView3D.tile_centre(SPAN_TILE).x, 1e-4)

# --- 3. segment hover -----------------------------------------------------------------

func test_segment_hover_marks_the_span_tiles_and_ignores_off_board_ones() -> void:
	var sim := _sim()
	var r := _renderer(sim)
	var tiles: Array[Vector2i] = [HOT_TILE, SPAN_TILE, Vector2i(900, 900)]
	r.segment_hover_tiles = tiles
	await wait_process_frames(2)
	var layer := _layer(r, "SegmentHover")
	assert_eq(_count(layer), 2, "the off-board tile is dropped")
	assert_eq(_shown(r, "SegmentHover")[0]["color"], WorldOverlays3D.COLOR_SEGMENT_3D)
	assert_eq(_count(_layer(r, "SegmentOutline")), 2, "each highlighted tile gets an outline")
	assert_almost_eq(_shown(r, "SegmentHover")[0]["origin"].y,
			r.terrain.top(HOT_TILE) + r.rise_at(HOT_TILE) + WorldOverlays3D.DECAL_LIFT + WorldOverlays3D.LAYER_STEP, 1e-4)
	r.segment_hover_tiles = []
	await wait_process_frames(2)
	assert_eq(_count(layer), 0)

# --- 4. hotspot rings -------------------------------------------------------------------

func test_hotspot_rings_mark_hotspot_tiles_in_build_mode_only() -> void:
	var sim := _sim()
	sim.economy.budget = 1000000
	sim.information.purchase(InformationManager.CORRIDOR_STUDY, AREA)
	sim.information.record_death(HOT_TILE)
	var r := _renderer(sim)
	r.information = sim.information
	r.hotspot_area_id = AREA
	await wait_process_frames(2)
	assert_eq(_count(_layer(r, "HotspotRings")), 0, "as in 2D, rings belong to the build view")
	r.build_mode = _build_mode(sim)
	await wait_process_frames(2)
	var rings := _layer(r, "HotspotRings")
	assert_eq(_count(rings), 1)
	assert_eq(_shown(r, "HotspotRings")[0]["color"], TilePalette.COLOR_HOTSPOT)
	assert_almost_eq(_shown(r, "HotspotRings")[0]["origin"].x, WorldView3D.tile_centre(HOT_TILE).x, 1e-4)

# --- through the seam, at every allowed tilt ---------------------------------------------

func test_every_decal_is_in_front_of_the_camera_and_above_its_tile_at_every_tilt() -> void:
	var main: Main = preload("res://scenes/Main.tscn").instantiate()
	add_child_autofree(main)
	await wait_process_frames(3)
	var view: WorldView3D = main.world_view()
	var r := main.get_node("World3D") as WorldRenderer3D
	assert_eq(r.connectivity_overlay, main._overlay, "Main hands the overlay's cache to the 3D renderer")
	var coords := main.sim.world.all_coords()
	var tile: Vector2i = coords[coords.size() / 2]
	var tiles: Array[Vector2i] = [tile]
	r.segment_hover_tiles = tiles
	view.rig.input_enabled = false
	view.frame_tile(tile, 60.0)
	for pitch: float in [SimulationConstants.CAMERA_PITCH_MIN_DEG, SimulationConstants.CAMERA_PITCH_DEFAULT_DEG,
			SimulationConstants.CAMERA_PITCH_MAX_DEG]:
		view.rig.set_pitch(pitch)
		await wait_process_frames(2)
		var decal: Vector3 = _shown(r, "SegmentHover")[0]["origin"]
		assert_false(view.rig.camera.is_position_behind(decal), "in front at %.0f deg" % pitch)
		assert_gt(decal.y, view.tile_to_world(tile).y, "above the surface at %.0f deg" % pitch)
		# The seam resolves the decal's own centre back to its tile.
		var screen := view.rig.camera.unproject_position(decal)
		var picked := view.screen_to_tile(screen)
		assert_lte(picked.distance_to(Vector2(tile)), 1.5, "the decal is where the tile picks at %.0f deg" % pitch)

func test_chosen_tiles_are_outlined_and_use_the_strong_colour() -> void:
	var sim := _sim()
	var r := _renderer(sim)
	var mode := _build_mode(sim)
	mode.toggle(HOT_TILE)
	r.build_mode = mode
	await wait_process_frames(2)
	assert_eq(_shown(r, "BuildChosen")[0]["color"], WorldOverlays3D.COLOR_CHOSEN_3D)
	assert_gte(WorldOverlays3D.COLOR_CHOSEN_3D.a, 0.9)
	assert_eq(_count(_layer(r, "BuildChosenOutline")), 1)

func test_outline_mesh_is_a_frame_inside_the_hex() -> void:
	var mesh := WorldOverlays3D.build_outline_mesh(2.0, 0.2)
	assert_eq(mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size(), 36)
