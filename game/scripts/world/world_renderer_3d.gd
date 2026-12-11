## The world renderer (ADR 0023; the only one since C63): the loaded sub-area as one
## MultiMesh of pointy-top hex prisms coloured by TilePalette's
## `tile_color` rules, the representative agent pool as camera-facing species sprites
## moving with render interpolation, one directional light and an ambient
## fill. It only visualises the Simulation, which stays authoritative.
class_name WorldRenderer3D
extends Node3D

const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
const SKIRT := SimulationConstants.HEX_SKIRT
## The placeholder prism is drawn this fraction of a full tile wide, so a
## thin seam of shadow shows where hexes meet. Real tile assets (C57, C58)
## are built to the full HEX_FLAT_TO_FLAT and do not use it.
const PLACEHOLDER_PRISM_SCALE := 0.94
## The sun: degrees below the horizon and around the vertical axis, colour and strength.
const SUN_PITCH_DEG := -50.0
const SUN_YAW_DEG := -35.0
const SUN_COLOR := Color(1.0, 0.95, 0.86)
## Sun and ambient together come to about 1.0 on a tile top, so a lit top
## reads close to its `tile_color` instead of washing out.
const SUN_ENERGY := 0.7
## The sky-neutral canvas colour (art-direction §2) behind the board, and the
## warm ambient fill that keeps shaded prism sides readable.
const BACKGROUND_COLOR := Color("#F3EAD8")
const AMBIENT_COLOR := Color(0.92, 0.88, 0.80)
## A slab of earth (art-direction §2 "Earth / ramp", darkened) at the foot of
## the skirts, so the seams between prisms read as soil rather than holes, and
## how far it reaches past the outer tile centres.
const BASE_COLOR := Color("#5A4430")
const BASE_MARGIN := 2.0
const AMBIENT_ENERGY := 0.4
## Where the Blender-built tile and crossing models live (art-direction §11).
## The shared terrain shader: vertex colour plus the seasonal grade (art-direction §8).
const TERRAIN_SHADER := "res://assets/shaders/terrain_season.gdshader"
const MODEL_DIR := "res://assets/models/"
## How many seeded variants each tile id has: `tile_<id>.glb`, then `tile_<id>_v2.glb`.
## Every id in tiles.json has a model; a missing file falls back to the prism. Crossing
## pieces, road, railway and fence pieces and props are named by TileOrientation.
const TILE_VARIANTS := {
	"forest": 2, "forest_edge": 2, "old_growth": 2, "grassland": 2, "sagebrush": 2,
	"alpine": 2, "alpine_meadow": 2, "subalpine": 2, "alpine_grassland": 2,
	"boreal": 2, "wetland": 2, "cliff": 2,
	"road": 1, "river": 1, "lake": 1, "fence": 1, "railway": 1, "urban": 2, "overpass": 1,
}
## Hash multipliers that spread a coordinate over the variants without a visible pattern.
const VARIANT_HASH_Q := 73856093
const VARIANT_HASH_R := 19349663
## Under a model the prism still draws, as earth, to close any gap to a lower
## neighbour. It sits this far below the model's top so the two never z-fight.
const FILLER_DROP := 0.02

var sim: Simulation
## Set by Main. `overlays` (WorldOverlays3D, C55) draws them as decals on the terrain.
var build_mode: BuildMode = null
var build_hover := Vector2i.ZERO
var segment_hover_tiles: Array[Vector2i] = []
var information: InformationManager = null
var hotspot_area_id := 0
## Set by Main: the connectivity overlay whose cached scores the heat decals show.
var connectivity_overlay: ConnectivityOverlay = null:
	set(value):
		connectivity_overlay = value
		if overlays != null:
			overlays.connectivity = value
var overlays: WorldOverlays3D

## The height of every tile, filled from the loaded world on each rebuild. The
## view and the camera rig share it so picking and framing see what is drawn.
var terrain := TerrainHeights.new()
var tiles: MultiMeshInstance3D
## Draws the agent pool as billboarded species sprites (C60).
var agents: AgentBillboards
var sun: DirectionalLight3D
## Lighting quality; mobile starts on LOW (no sun shadow). See `SeasonLook`.
var quality: SeasonLook.Quality = SeasonLook.default_quality():
	set(value):
		quality = value
		if sun != null:
			sun.shadow_enabled = SeasonLook.shadows_at(quality)
## The one material every terrain tile and model draws with; it carries the seasonal grade.
var terrain_material: ShaderMaterial
var season := SeasonLook.DEFAULT_SEASON
var base: MeshInstance3D
## One MultiMesh per model in use, by model name ("tile_forest", ...). A tile
## whose model is missing from `MODEL_DIR` keeps the placeholder prism.
var _model_nodes: Dictionary = {}
var _model_meshes: Dictionary = {}
## The coordinate each tile instance draws, by instance index.
var _tile_coords: Array[Vector2i] = []
## How far the model drawn on each tile rises above its top surface (trees, rock,
## a prop), by coordinate; a plain prism or flat piece is absent. Overlays that
## must read over the canopy (the heat) float this far up.
var _rise: Dictionary = {}
## The world the tiles were built for; a load swaps `sim.world` and the board is rebuilt.
var _built_world: WorldData = null
var _environment: Environment
var _look: Dictionary = {}
## The clock's season as of the last frame, to notice a restore that announced nothing.
var _clock_season := ""
var _look_tween: Tween

func _ready() -> void:
	quality = SeasonLook.quality_from_args(LaunchArgs.user_args())
	_build_environment()
	tiles = MultiMeshInstance3D.new()
	tiles.name = "Tiles"
	tiles.multimesh = _new_multimesh(build_prism_mesh(HEX * PLACEHOLDER_PRISM_SCALE, SKIRT),
			_tile_material())
	tiles.material_override = _tile_material()
	add_child(tiles)
	base = MeshInstance3D.new()
	base.name = "Base"
	add_child(base)
	overlays = WorldOverlays3D.new()
	overlays.name = "Overlays"
	overlays.renderer = self
	overlays.connectivity = connectivity_overlay
	add_child(overlays)
	agents = AgentBillboards.new()
	add_child(agents)
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.season_changed.connect(_on_event_bus_season_changed)
		bus.crossing_completed.connect(_on_event_bus_crossing_completed)
	if sim != null and sim.seasons != null:
		set_season(sim.seasons.season, false)
	else:
		set_season(season, false)
	rebuild()

func _process(_delta: float) -> void:
	if sim == null:
		return
	if sim.world != _built_world:
		rebuild()
	_follow_clock()
	_update_agents()

## Lay out one prism per tile of the loaded world and colour them.
func rebuild() -> void:
	_built_world = sim.world if sim != null else null
	_follow_clock()
	_tile_coords.clear()
	if _built_world != null:
		_tile_coords.assign(_built_world.all_coords())
	terrain.load_world(_built_world)
	var mm := tiles.multimesh
	mm.instance_count = _tile_coords.size()
	for i in _tile_coords.size():
		mm.set_instance_transform(i, prism_transform(terrain, _tile_coords[i]))
	_fit_base()
	_fit_snow_line()
	refresh_colors()

# The earth slab under the board, sized to the loaded sub-area.
func _fit_base() -> void:
	var area := WorldView3D.ground_bounds(_tile_coords).grow(BASE_MARGIN)
	var plane := PlaneMesh.new()
	plane.size = area.size
	var m := StandardMaterial3D.new()
	m.albedo_color = BASE_COLOR
	m.roughness = 1.0
	plane.material = m
	base.mesh = plane
	var centre := area.get_center()
	base.position = Vector3(centre.x, terrain.floor_height() - SKIRT, centre.y)

## Where and how tall tile `c`'s prism is drawn: its centre on the raised top
## surface, with the wall stretched from the mesh's SKIRT to the depth that
## closes any gap to a lower neighbour. The top face is unaffected by the stretch.
static func prism_transform(heights: TerrainHeights, c: Vector2i) -> Transform3D:
	var origin := WorldView3D.tile_centre(c) + Vector3(0.0, heights.top(c), 0.0)
	var basis := Basis.IDENTITY.scaled(Vector3(1.0, heights.skirt_depth(c) / SKIRT, 1.0))
	return Transform3D(basis, origin)

## Recolour every tile from the world's current (seasonal) state and the
## completed crossings, and swap in a model where one applies. A tile with a
## model keeps its prism underneath as an earth-coloured filler.
func refresh_colors() -> void:
	if _built_world == null:
		return
	var covered: Dictionary = sim.infrastructure.coverage() if sim.infrastructure != null else {}
	var mm := tiles.multimesh
	var by_model: Dictionary = {}
	_rise.clear()
	for i in _tile_coords.size():
		var c := _tile_coords[i]
		var piece := placement(_built_world, covered, c)
		var model: String = piece["model"]
		var mesh := _model_mesh(model) if model != "" else null
		var xf := prism_transform(terrain, c)
		if mesh != null:
			xf.origin.y -= FILLER_DROP
			mm.set_instance_color(i, BASE_COLOR)
			var on_tile := WorldView3D.tile_centre(c) + Vector3(0.0, terrain.top(c), 0.0)
			_add_instance(by_model, model, Transform3D(TileOrientation.basis_for(piece["steps"]), on_tile))
			_rise[c] = maxf(0.0, mesh.get_aabb().end.y)
			for extra: Dictionary in [TileOrientation.prop_for(_built_world, covered, c),
					TileOrientation.bridge_for(_built_world, covered, c)]:
				if extra.is_empty() or _model_mesh(extra["model"]) == null:
					continue
				_add_instance(by_model, extra["model"],
						Transform3D(TileOrientation.basis_for(extra["steps"]), on_tile))
				_rise[c] = maxf(float(_rise.get(c, 0.0)), _model_mesh(extra["model"]).get_aabb().end.y)
		else:
			mm.set_instance_color(i, tile_fill(_built_world, covered, c))
		mm.set_instance_transform(i, xf)
	_apply_model_instances(by_model)

func _add_instance(by_model: Dictionary, model: String, xf: Transform3D) -> void:
	if not by_model.has(model):
		by_model[model] = []
	by_model[model].append(xf)

## How many tiles currently draw `model_name_` (0 if none or not loaded).
func model_instance_count(model_name_: String) -> int:
	var node: MultiMeshInstance3D = _model_nodes.get(model_name_)
	return node.multimesh.instance_count if node != null else 0

func _apply_model_instances(by_model: Dictionary) -> void:
	for model: String in _model_nodes:
		if not by_model.has(model):
			_model_nodes[model].multimesh.instance_count = 0
	for model: String in by_model:
		var node: MultiMeshInstance3D = _model_nodes.get(model)
		if node == null:
			node = MultiMeshInstance3D.new()
			node.name = "Model_" + model
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = _model_mesh(model)
			node.multimesh = mm
			node.material_override = terrain_material
			add_child(node)
			_model_nodes[model] = node
		var list: Array = by_model[model]
		node.multimesh.instance_count = list.size()
		for k in list.size():
			node.multimesh.set_instance_transform(k, list[k])

## The model that draws tile `c` and how many edges (counter-clockwise steps) it is
## turned, as {"model", "steps"}; "" is the plain prism. A frozen or flooded tile keeps
## its state colour (the season is the news there). An overpass over a road keeps the
## road, and refresh_colors adds a bridge across it (TileOrientation.bridge_for), so the
## highway stays visible under the span. Any other covered tile draws its crossing piece,
## joined to the rest of its span (TileOrientation.crossing_piece); roads, railway and
## fences are turned to join their neighbours across hex edges.
static func placement(world: WorldData, covered: Dictionary, c: Vector2i) -> Dictionary:
	if TileOrientation.bridges_road(world, covered, c):
		return TileOrientation.joined_piece(world, c)
	if covered.has(c):
		return TileOrientation.crossing_piece(world, covered, c)
	if world.is_frozen(c) or world.is_flooded(c):
		return {"model": "", "steps": 0}
	var id := String(world.tile_at(c))
	if id in TileOrientation.JOINED_IDS:
		return TileOrientation.joined_piece(world, c)
	if not TILE_VARIANTS.has(id):
		return {"model": "", "steps": 0}
	var v := variant_index(c, int(TILE_VARIANTS[id]))
	return {"model": "tile_" + id + ("_v%d" % (v + 1) if v > 0 else ""), "steps": 0}

## The model name `placement` picks for tile `c`.
static func model_name(world: WorldData, covered: Dictionary, c: Vector2i) -> String:
	return placement(world, covered, c)["model"]

## Which of `count` variants cell `c` draws: a fixed hash of the coordinate, so a
## cell never changes look between rebuilds and neighbours rarely match.
static func variant_index(c: Vector2i, count: int) -> int:
	if count <= 1:
		return 0
	return (((c.x * VARIANT_HASH_Q) ^ (c.y * VARIANT_HASH_R)) >> 4 & 0x7fffffff) % count

## The first mesh in `MODEL_DIR/<name>.glb`, loaded once; null if the file
## isn't there (a clone that hasn't been imported) so the prism stays.
func _model_mesh(model: String) -> Mesh:
	if _model_meshes.has(model):
		return _model_meshes[model]
	var mesh: Mesh = null
	var path := MODEL_DIR + model + ".glb"
	if ResourceLoader.exists(path):
		var scene := load(path) as PackedScene
		if scene != null:
			var root := scene.instantiate()
			mesh = _first_mesh(root)
			root.free()
	_model_meshes[model] = mesh
	return mesh

static func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and (node as MeshInstance3D).mesh != null:
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var found := _first_mesh(child)
		if found != null:
			return found
	return null

## How far above tile `c`'s top surface its model reaches (0 for a bare prism).
func rise_at(c: Vector2i) -> float:
	return float(_rise.get(c, 0.0))

func tile_count() -> int:
	return tiles.multimesh.instance_count

## The fill of tile `c`: a completed crossing's gold over the seasonal terrain colour.
static func tile_fill(world: WorldData, covered: Dictionary, c: Vector2i) -> Color:
	if covered.has(c):
		return TilePalette.COLOR_COMPLETED_CROSSING
	return TilePalette.tile_color(world, c)

## Where agent `a` is drawn `alpha` of the way from its previous tile to its
## current one (render interpolation, ADR 0015). The previous tile is the
## path step before the current one; an agent with no step behind it sits
## on its tile.
static func agent_position(a: Dictionary, alpha: float, heights: TerrainHeights = null) -> Vector3:
	var to := _surface_centre(a["coord"], heights)
	var path: Array = a.get("path", [])
	var idx := int(a.get("idx", 0))
	if idx < 1 or idx >= path.size() or path[idx] != a["coord"]:
		return to
	return _surface_centre(path[idx - 1], heights).lerp(to, clampf(alpha, 0.0, 1.0))

static func _surface_centre(c: Vector2i, heights: TerrainHeights) -> Vector3:
	var p := WorldView3D.tile_centre(c)
	if heights != null:
		p.y = heights.top(c)
	return p

## A pointy-top hexagonal prism: a top face at y = 0 that is `flat_to_flat`
## across its flat sides (which face +x and -x) and side walls `skirt` deep.
## Origin at the centre of the top face (ADR 0023 decision 5).
static func build_prism_mesh(flat_to_flat: float, skirt: float) -> ArrayMesh:
	var radius := flat_to_flat / sqrt(3.0)
	var corners: Array[Vector3] = []
	for k in 6:
		var angle := deg_to_rad(30.0 + 60.0 * k)
		corners.append(Vector3(cos(angle) * radius, 0.0, sin(angle) * radius))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Top: a fan, wound so its front face looks up (checked in the C53 shots).
	st.set_normal(Vector3.UP)
	for k in 6:
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(corners[k])
		st.add_vertex(corners[(k + 1) % 6])
	# Walls: one quad per edge, facing out.
	var down := Vector3(0.0, -skirt, 0.0)
	for k in 6:
		var a := corners[k]
		var b := corners[(k + 1) % 6]
		var n := ((a + b) * 0.5).normalized()
		st.set_normal(n)
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(b + down)
		st.add_vertex(a)
		st.add_vertex(b + down)
		st.add_vertex(a + down)
	return st.commit()

func _update_agents() -> void:
	agents.update_agents(sim.agents, sim.tick_fraction(), terrain, get_viewport().get_camera_3d())

func _new_multimesh(mesh: Mesh, material: Material) -> MultiMesh:
	mesh.surface_set_material(0, material)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	return mm

func _tile_material() -> ShaderMaterial:
	if terrain_material == null:
		terrain_material = ShaderMaterial.new()
		terrain_material.shader = load(TERRAIN_SHADER)
	return terrain_material

func _build_environment() -> void:
	var env := Environment.new()
	_environment = env
	env.background_mode = Environment.BG_COLOR
	env.background_color = BACKGROUND_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_COLOR
	env.ambient_light_energy = AMBIENT_ENERGY
	var world_env := WorldEnvironment.new()
	world_env.name = "WorldEnvironment"
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(SUN_PITCH_DEG, SUN_YAW_DEG, 0.0)
	sun.light_color = SUN_COLOR
	sun.light_energy = SUN_ENERGY
	sun.shadow_enabled = SeasonLook.shadows_at(quality)
	add_child(sun)

## Show `new_season`'s sun, sky and terrain grade, blended over `SeasonLook.BLEND_SECONDS`
## when `animate` (an instant cut otherwise, for the first frame and for tests).
func set_season(new_season: String, animate := true) -> void:
	var from := _look if not _look.is_empty() else SeasonLook.look_for(new_season)
	var to := SeasonLook.look_for(new_season)
	season = new_season
	if _look_tween != null:
		_look_tween.kill()
	if not animate or not is_inside_tree():
		_apply_look(to)
		return
	_look_tween = create_tween()
	_look_tween.tween_method(func(t: float) -> void: _apply_look(SeasonLook.blend(from, to, t)),
			0.0, 1.0, SeasonLook.BLEND_SECONDS)

func _apply_look(look: Dictionary) -> void:
	_look = look
	sun.light_color = look["sun_color"]
	sun.light_energy = look["sun_energy"]
	sun.rotation_degrees = Vector3(look["sun_pitch"], SUN_YAW_DEG, 0.0)
	_environment.ambient_light_color = look["ambient_color"]
	_environment.ambient_light_energy = look["ambient_energy"]
	_environment.background_color = look["sky"]
	var m := _tile_material()
	m.set_shader_parameter("snow", look["snow"])
	m.set_shader_parameter("autumn", look["autumn"])
	m.set_shader_parameter("spring", look["spring"])
	m.set_shader_parameter("grade_tint", look["tint"])

## Put the snow line at a fraction of the loaded terrain's height range, so a flat
## sub-area and a mountain one both show snow on their high ground first.
func _fit_snow_line() -> void:
	var low := terrain.floor_height()
	var span := maxf(terrain.ceiling_height() - low, 0.001)
	var m := _tile_material()
	m.set_shader_parameter("snow_line", low + span * SeasonLook.SNOW_LINE_FRACTION)
	m.set_shader_parameter("snow_band", span * SeasonLook.SNOW_BAND_FRACTION)

## Show the season the clock is on. A load restores the clock without announcing
## `season_changed`, so the look is re-read from the clock instead of trusted to the signal.
func _follow_clock() -> void:
	if sim == null or sim.seasons == null or sim.seasons.season == _clock_season:
		return
	_clock_season = sim.seasons.season
	if _clock_season != season:   # a normal season change already animated to this
		set_season(_clock_season, false)

func _on_event_bus_season_changed(new_season: String) -> void:
	set_season(new_season)
	# Deferred: the world's frozen and flooded state may be updated by another
	# listener of the same signal.
	refresh_colors.call_deferred()

func _on_event_bus_crossing_completed(_segment_id: String, _crossing_type: String,
		_sub_area_id: int) -> void:
	refresh_colors.call_deferred()
