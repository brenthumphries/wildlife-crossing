## Tests for the corridor-scale world map (C50): the data file, the terrain colours and the
## locked treatment, the camera's fly-in, and the world-select controller's use of it.
extends GutTest

const SUB_AREA_COUNT := 12
const BOW_VALLEY := 7
## The corridor runs south-east to north-west: Yellowstone is the largest column and the lowest row's end.
const MIN_RELIEF_M := 3000

var _map: CorridorMap

func before_each() -> void:
	_map = CorridorMap.load_file()

func test_file_loads_with_all_twelve_sub_areas() -> void:
	assert_not_null(_map)
	assert_eq(_map.sub_areas.size(), SUB_AREA_COUNT)
	assert_eq(_map.elevation_m.size(), _map.cols * _map.rows)
	assert_eq(_map.cover.size(), _map.cols * _map.rows)

func test_relief_and_cover_are_real_shaped() -> void:
	var highest := 0
	var sea := 0
	for i in _map.elevation_m.size():
		highest = maxi(highest, _map.elevation_m[i])
	for b in _map.cover:
		if b == CorridorMap.SEA:
			sea += 1
	assert_gt(highest, MIN_RELIEF_M, "the Rockies stand above 3000 m")
	assert_gt(sea, 0, "the Pacific is in the frame")
	assert_gt(_map.rivers.size(), 0)
	assert_gt(_map.roads.size(), 0)

func test_each_outline_holds_its_own_centre() -> void:
	for id: int in _map.sub_areas:
		assert_eq(_map.sub_area_at(_map.centre_of(id)), id, "sub-area %d" % id)

func test_corridor_runs_from_yellowstone_to_the_yukon() -> void:
	# Sub-area 1 (Greater Yellowstone) is the south-east end, 12 (Mackenzie Mountains) the north-west.
	var yellowstone := _map.centre_of(1)
	var mackenzie := _map.centre_of(12)
	assert_gt(yellowstone.y, mackenzie.y, "Yellowstone is south of the Mackenzie Mountains")
	assert_gt(yellowstone.x, mackenzie.x, "and east of them on this projection")
	assert_lt(CorridorMapView.overview_yaw(_map.spine_direction()), PI * 0.5)

func test_peace_river_break_is_lower_than_the_rockies_around_it() -> void:
	var peace := _map.centre_of(8)
	var rockies := _map.centre_of(BOW_VALLEY)
	var window := 4
	var p := _mean_elevation(peace, window)
	var r := _mean_elevation(rockies, window)
	assert_lt(p, r, "the Peace River break is lower than the Central Rockies")

func _mean_elevation(at: Vector2, half: int) -> float:
	var cell := CorridorMap.cell_of(at)
	var total := 0.0
	var n := 0
	for dr in range(-half, half + 1):
		for dc in range(-half, half + 1):
			total += _map.elevation_at(cell.x + dc, cell.y + dr)
			n += 1
	return total / n

func test_locked_color_is_desaturated_and_darker() -> void:
	var c := CorridorTerrain.COLOR_FOREST
	var locked := CorridorTerrain.locked_color(c)
	assert_lt(locked.s, c.s * 0.6)
	assert_lt(locked.get_luminance(), c.get_luminance() + 0.2)

func test_terrain_desaturates_only_locked_sub_areas() -> void:
	var locked_ids: Array = []
	for id: int in _map.sub_areas:
		if id != BOW_VALLEY:
			locked_ids.append(id)
	var cells := CorridorTerrain.locked_cells(_map, locked_ids)
	var bow := CorridorMap.cell_of(_map.centre_of(BOW_VALLEY))
	var other := CorridorMap.cell_of(_map.centre_of(1))
	assert_false(cells.has(bow), "Bow Valley is not locked")
	assert_true(cells.has(other), "Greater Yellowstone is locked")

func test_terrain_mesh_has_a_vertex_per_cell() -> void:
	var mesh := CorridorTerrain.build_terrain(_map, [1])
	var arrays := mesh.surface_get_arrays(0)
	assert_eq((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), _map.cols * _map.rows)

func test_pose_flies_from_the_whole_corridor_to_the_close_up() -> void:
	var focus := _map.centre_of(BOW_VALLEY)
	var far := CorridorMapView.pose(_map, 0.0, focus)
	var near := CorridorMapView.pose(_map, 1.0, focus)
	assert_gt(far["distance"], near["distance"] * 10.0)
	assert_almost_eq(near["distance"], CorridorMapView.CLOSE_DISTANCE, 0.001)
	assert_almost_eq(float(near["pitch_deg"]), CorridorMapView.CLOSE_PITCH_DEG, 0.001)
	assert_almost_eq(float(near["yaw"]), 0.0, 0.001)

# --- the controller -------------------------------------------------------------

func _controller() -> WorldSelectController:
	var ws: WorldSelectController = load("res://scenes/ui/WorldSelectMap.tscn").instantiate()
	var host := Control.new()
	host.size = Vector2(1280, 720)
	add_child_autofree(host)
	host.add_child(ws)
	var sub_areas := {}
	for id: int in _map.sub_areas:
		sub_areas[id] = { "name": "Area %d" % id, "starts_unlocked": id == BOW_VALLEY }
	ws.setup(sub_areas)
	ws.attach_corridor_map(_map)
	ws.enter_selection_mode()
	return ws

func test_world_select_shows_the_corridor_and_opens_wide() -> void:
	var ws := _controller()
	assert_true(ws.has_corridor_map())
	assert_eq(ws.corridor_fly(), 0.0)
	assert_eq(ws.card_layer_alpha(), 1.0)

func test_selecting_bow_valley_flies_in_to_segment_mode() -> void:
	var ws := _controller()
	ws.select_sub_area(BOW_VALLEY)
	for _i in 200:
		ws.advance_fly(0.02)
	assert_eq(ws.mode, WorldSelectController.Mode.SEGMENT)

func test_selecting_a_locked_sub_area_does_not_fly_in() -> void:
	var ws := _controller()
	watch_signals(ws)
	ws.select_sub_area(1)
	for _i in 200:
		ws.advance_fly(0.02)
	assert_eq(ws.mode, WorldSelectController.Mode.WORLD)
	assert_eq(ws.focused_sub_area_id, 1)
	assert_signal_emitted(ws, "zoom_blocked")
	assert_lt(ws.zoom, ws.activate_px() / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)

func test_only_bow_valley_is_open() -> void:
	var ws := _controller()
	for id: int in _map.sub_areas:
		assert_eq(ws.is_sub_area_unlocked(id), id == BOW_VALLEY, "sub-area %d" % id)

func test_picking_a_centre_on_screen_finds_that_sub_area() -> void:
	var ws := _controller()
	var view := ws.corridor_view()
	view.set_fly(0.0, _map.centre_of(BOW_VALLEY), true)
	await wait_frames(2)
	var at := view.cell_to_screen(_map.centre_of(BOW_VALLEY))
	assert_ne(at, Vector2.INF)
	assert_eq(view.sub_area_at_screen(at), BOW_VALLEY)
