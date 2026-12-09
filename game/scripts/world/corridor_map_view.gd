## The corridor world map shown in 3D inside its own SubViewport (C50, ADR 0025): real relief for the whole Yellowstone-to-Yukon corridor, an orbit camera that flies from the whole corridor in to one sub-area as the world-select zoom rises, and projection and picking so the controller can outline, label and select sub-areas over it.
class_name CorridorMapView
extends SubViewportContainer

## Camera at the two ends of the fly-in. The overview shows the whole corridor along the
## screen; the close-up matches the live world's default tilt and faces north, so the cross-fade
## into the live world (ADR 0021) lines up.
const OVERVIEW_PITCH_DEG := 50.0
const CLOSE_PITCH_DEG := CameraRig3D.C.CAMERA_PITCH_DEFAULT_DEG
## How far the overview boom stands off, as a multiple of the corridor's longest side.
const OVERVIEW_DISTANCE_PER_SIDE := 1.05
## The close-up boom, in world units: a sub-area's window (about 80 km) fills the view.
const CLOSE_DISTANCE := 9.0
const CAMERA_NEAR := 0.5
const CAMERA_FAR := 900.0
## A pick within this many pixels of a sub-area's centre selects it, so a small window is easy to hit.
const PICK_RADIUS_PX := 34.0
## How fast the camera's focus follows a new target, per second (exponential).
const FOCUS_FOLLOW_RATE := 6.0
const SUN_PITCH_DEG := -48.0
const SUN_YAW_DEG := -40.0
const SUN_ENERGY := 0.75
const AMBIENT_ENERGY := 0.55
const BACKGROUND_COLOR := Color("#F3EAD8")
const AMBIENT_COLOR := Color(0.92, 0.88, 0.80)

var map: CorridorMap
var camera: Camera3D
var viewport: SubViewport
var terrain: MeshInstance3D
var rivers: MeshInstance3D
var roads: MeshInstance3D
## 0 is the whole corridor, 1 the close-up on `focus_cell`.
var fly := 0.0
## The point on the map (cell coordinates) the camera looks at when flown in.
var focus_cell := Vector2.ZERO
var _locked_ids: Array = []
var _focus_goal := Vector2.ZERO

func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_behind_parent = true
	viewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	add_child(viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = BACKGROUND_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT_COLOR
	env.ambient_light_energy = AMBIENT_ENERGY
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(SUN_PITCH_DEG, SUN_YAW_DEG, 0.0)
	sun.light_energy = SUN_ENERGY
	viewport.add_child(sun)
	terrain = _mesh_node("Terrain", false)
	rivers = _mesh_node("Rivers", true)
	roads = _mesh_node("Roads", true)
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.fov = SimulationConstants.CAMERA_FOV_DEG
	camera.near = CAMERA_NEAR
	camera.far = CAMERA_FAR
	camera.current = true
	viewport.add_child(camera)

func _mesh_node(node_name: String, unshaded: bool) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = node_name
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.roughness = 1.0
	if unshaded:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(node)
	return node

## Show `corridor`. `locked_ids` are the sub-areas that get the locked treatment.
func set_map(corridor: CorridorMap, locked_ids: Array) -> void:
	map = corridor
	_locked_ids = locked_ids.duplicate()
	rivers.mesh = CorridorTerrain.build_ribbons(map, map.rivers, CorridorTerrain.RIVER_WIDTH,
			CorridorTerrain.COLOR_RIVER)
	roads.mesh = CorridorTerrain.build_ribbons(map, map.roads, CorridorTerrain.ROAD_WIDTH,
			CorridorTerrain.COLOR_ROAD)
	terrain.mesh = CorridorTerrain.build_terrain(map, _locked_ids)
	focus_cell = map.centre_of(0)
	_focus_goal = focus_cell
	_apply()

## Recolour the terrain for a new set of locked sub-areas (an unlock).
func set_locked(locked_ids: Array) -> void:
	if map == null or locked_ids == _locked_ids:
		return
	_locked_ids = locked_ids.duplicate()
	terrain.mesh = CorridorTerrain.build_terrain(map, _locked_ids)

## Fly the camera: `amount` 0..1 from the whole corridor to the close-up on `focus`.
## The focus eases toward `focus` unless `snap` is set.
func set_fly(amount: float, focus: Vector2, snap: bool = false) -> void:
	fly = clampf(amount, 0.0, 1.0)
	_focus_goal = focus
	if snap:
		focus_cell = focus
	_apply()

## Whether the camera's focus is still easing toward its goal.
func camera_moving() -> bool:
	return map != null and not focus_cell.is_equal_approx(_focus_goal)

func _process(delta: float) -> void:
	if map == null or focus_cell.is_equal_approx(_focus_goal):
		return
	focus_cell = focus_cell.lerp(_focus_goal, 1.0 - exp(-FOCUS_FOLLOW_RATE * delta))
	if focus_cell.distance_to(_focus_goal) < 0.01:
		focus_cell = _focus_goal
	_apply()

# --- the camera, pure -------------------------------------------------------------

## The yaw, in radians, that lays the corridor along the screen: the spine direction (cell
## coordinates, y south) is turned to the camera's right. In (-90, 90) degrees so north stays upward.
static func overview_yaw(spine: Vector2) -> float:
	if spine == Vector2.ZERO:
		return 0.0
	var yaw := atan2(-spine.y, spine.x)   # camera right is (cos yaw, -sin yaw) in (x, z)
	if yaw > PI * 0.5:
		yaw -= PI
	elif yaw < -PI * 0.5:
		yaw += PI
	return yaw

## The camera pose for fly amount `amount`: boom length, pitch (degrees), yaw (radians) and
## the pivot (world position), blended from the overview to the close-up.
static func pose(corridor: CorridorMap, amount: float, focus: Vector2) -> Dictionary:
	var t := smoothstep(0.0, 1.0, clampf(amount, 0.0, 1.0))
	var units := CorridorTerrain.cell_units(corridor)
	var side := maxf(corridor.cols, corridor.rows) * units
	var far_distance := side * OVERVIEW_DISTANCE_PER_SIDE
	var centre := Vector2(corridor.cols, corridor.rows) * 0.5
	var pivot_cell := centre.lerp(focus, t)
	return {
		"distance": far_distance * pow(CLOSE_DISTANCE / far_distance, t),
		"pitch_deg": lerpf(OVERVIEW_PITCH_DEG, CLOSE_PITCH_DEG, t),
		"yaw": lerpf(overview_yaw(corridor.spine_direction()), 0.0, t),
		"pivot": CorridorTerrain.world_of(corridor, pivot_cell,
				CorridorTerrain.ground_height(corridor, pivot_cell)),
	}

func _apply() -> void:
	if map == null or camera == null:
		return
	var p := pose(map, fly, focus_cell)
	var at: Vector3 = p["pivot"] + CameraRig3D.boom_offset(p["yaw"], p["pitch_deg"], p["distance"])
	camera.position = at
	camera.look_at_from_position(at, p["pivot"], Vector3.UP)

# --- projection and picking -----------------------------------------------------------

## Where a point of the map (cell coordinates) falls on this control, in pixels;
## Vector2.INF when it is behind the camera or the camera is not live.
func cell_to_screen(cell_position: Vector2) -> Vector2:
	if map == null or not camera.is_inside_tree():
		return Vector2.INF
	var at := CorridorTerrain.world_of(map, cell_position,
			CorridorTerrain.ground_height(map, cell_position))
	if camera.is_position_behind(at):
		return Vector2.INF
	return camera.unproject_position(at)

## The map point (cell coordinates) under a pixel of this control, or Vector2.INF when the
## ray misses the ground. The ray is marched against the height field, so a ridge hides what is behind it.
func screen_to_cell(screen_position: Vector2) -> Vector2:
	if map == null or not camera.is_inside_tree():
		return Vector2.INF
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	var units := CorridorTerrain.cell_units(map)
	var step := units * 0.5
	var travelled := 0.0
	var previous := 0.0
	var limit := CAMERA_FAR
	while travelled < limit:
		var p := origin + direction * travelled
		var ground := CorridorTerrain.ground_height(map, Vector2(p.x, p.z) / units)
		if p.y <= ground:
			var lo := previous
			var hi := travelled
			for _i in 12:
				var mid := (lo + hi) * 0.5
				var q := origin + direction * mid
				if q.y <= CorridorTerrain.ground_height(map, Vector2(q.x, q.z) / units):
					hi = mid
				else:
					lo = mid
			var hit := origin + direction * hi
			return Vector2(hit.x, hit.z) / units
		previous = travelled
		travelled += step
	return Vector2.INF

## The sub-area picked at a pixel: the nearest centre within PICK_RADIUS_PX, else the
## outline the pixel's ground point falls in, else 0.
func sub_area_at_screen(screen_position: Vector2) -> int:
	if map == null:
		return 0
	var best := 0
	var best_distance := PICK_RADIUS_PX
	for id: int in map.sub_areas:
		var d := cell_to_screen(map.centre_of(id)).distance_to(screen_position)
		if d < best_distance:
			best = id
			best_distance = d
	if best != 0:
		return best
	var cell := screen_to_cell(screen_position)
	return 0 if cell == Vector2.INF else map.sub_area_at(cell)

## The outline of a sub-area as screen points, closed; empty when any point is off the camera.
func outline_on_screen(sub_area_id: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	if map == null or not map.sub_areas.has(sub_area_id):
		return out
	for p: Vector2 in map.sub_areas[sub_area_id]["outline"]:
		var s := cell_to_screen(p)
		if s == Vector2.INF:
			return PackedVector2Array()
		out.append(s)
	if not out.is_empty():
		out.append(out[0])
	return out
