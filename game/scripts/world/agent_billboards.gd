## Draws the simulation's agents in 3D as camera-facing billboards of the Blender-rendered
## species sheets (C60): one MultiMesh per species, the frame picked per agent from its
## heading relative to the camera, so an animal turns correctly as the camera orbits.
class_name AgentBillboards
extends Node3D

const SHEET_DIR := "res://assets/sprites/species/"
const META_PATH := SHEET_DIR + "species_sprites.json"
## World units per metre of animal. A tile is 2.0 units across, so a bear (about 1.2 units
## wide with its sheet margin) stays smaller than a tile. Tuned from the C60 screenshots.
const UNITS_PER_METRE := 0.36
## Where in the sheet's direction rows the animal heads, in degrees per row.
const DEGREES_PER_ROW := 45.0
## A billboard is pushed this far toward the camera so its feet clear the tile under it
## at a steep tilt.
const CAMERA_PUSH := 0.12
const MILLIS_PER_SECOND := 1000.0
## How far apart (in frames) neighbours in a pool idle, so a herd does not breathe in step.
const IDLE_PHASE_STEP := 2

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D idle_sheet : filter_nearest, source_color;
uniform sampler2D walk_sheet : filter_nearest, source_color;
uniform vec2 idle_grid;
uniform vec2 walk_grid;
uniform float push;
varying flat vec3 frame_info;
void vertex() {
	// Face the camera about the instance origin (the animal's feet), whatever the tilt.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1],
			INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	VERTEX.z += push;
	frame_info = INSTANCE_CUSTOM.xyz;
}
void fragment() {
	bool walking = frame_info.z > 0.5;
	vec2 grid = walking ? walk_grid : idle_grid;
	vec2 uv = (UV + frame_info.xy) / grid;
	vec4 texel = walking ? texture(walk_sheet, uv) : texture(idle_sheet, uv);
	if (texel.a < 0.5) {
		discard;
	}
	ALBEDO = texel.rgb;
}
"""

## The sheet layout and each species' world width and anchor, from species_sprites.json.
var meta: Dictionary = {}
var _shader: Shader
## species id -> MultiMeshInstance3D, built on first use.
var _pools: Dictionary = {}

func _init() -> void:
	name = "AgentBillboards"
	_shader = Shader.new()
	_shader.code = SHADER_CODE
	if FileAccess.file_exists(META_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
		if parsed is Dictionary:
			meta = parsed

## The sheet row for an animal heading along `heading` (a world vector, y ignored) as seen
## from a camera whose right and forward vectors are given: row 0 faces screen-right, and
## rows go counter-clockwise seen from above (2 away from the camera, 4 screen-left,
## 6 toward the camera). This is the convention generate_species.py renders with.
static func direction_row(heading: Vector3, cam_right: Vector3, cam_forward: Vector3) -> int:
	var right := Vector3(cam_right.x, 0.0, cam_right.z).normalized()
	var forward := Vector3(cam_forward.x, 0.0, cam_forward.z).normalized()
	var angle := atan2(heading.dot(forward), heading.dot(right))
	return posmod(roundi(rad_to_deg(angle) / DEGREES_PER_ROW), int(360.0 / DEGREES_PER_ROW))

## The direction an agent faces: from its previous tile to its current one, else toward its
## next step, else a fixed facing taken from its tile so a stuck animal does not spin.
static func agent_heading(a: Dictionary) -> Vector3:
	var path: Array = a.get("path", [])
	var idx := int(a.get("idx", 0))
	var here: Vector2i = a["coord"]
	var from := here
	var to := here
	if idx >= 1 and idx < path.size() and path[idx] == here:
		from = path[idx - 1]
	elif idx + 1 < path.size() and path[idx] == here:
		to = path[idx + 1]
	var d := WorldView3D.tile_centre(to) - WorldView3D.tile_centre(from)
	d.y = 0.0
	if d.length_squared() < 1e-6:
		var k := posmod(here.x * 7 + here.y * 13, int(360.0 / DEGREES_PER_ROW))
		return Vector3(cos(deg_to_rad(DEGREES_PER_ROW * k)), 0.0, sin(deg_to_rad(DEGREES_PER_ROW * k)))
	return d.normalized()

## True while the agent is stepping along a path, so it plays the walk cycle.
static func is_walking(a: Dictionary) -> bool:
	var path: Array = a.get("path", [])
	var idx := int(a.get("idx", 0))
	return idx >= 1 and idx < path.size() and path[idx] == a["coord"]

## The frame column in a sheet of `frames` columns at wall-clock `seconds`, `offset` frames
## out of step with its neighbours.
static func frame_column(seconds: float, fps: float, frames: int, offset: int) -> int:
	return posmod(int(floor(seconds * fps)) + offset, maxi(frames, 1))

## Draw `agents` (the simulation's list) `alpha` of the way through their tick.
func update_agents(agents: Array, alpha: float, heights: TerrainHeights, camera: Camera3D) -> void:
	var right := Vector3.RIGHT
	var forward := Vector3.FORWARD
	if camera != null:
		right = camera.global_transform.basis.x
		forward = -camera.global_transform.basis.z
	var seconds := Time.get_ticks_msec() / MILLIS_PER_SECOND
	var by_species: Dictionary = {}
	for a: Dictionary in agents:
		if a["alive"] and has_species(String(a["species_id"])):
			var sid := String(a["species_id"])
			if not by_species.has(sid):
				by_species[sid] = []
			by_species[sid].append(a)
	for sid: String in meta.get("species", {}):
		var pool := _pool_for(sid)
		if pool == null:
			continue
		var list: Array = by_species.get(sid, [])
		var mm := pool.multimesh
		if mm.instance_count < list.size():
			mm.instance_count = maxi(list.size(), mm.instance_count * 2)
		mm.visible_instance_count = list.size()
		for i in list.size():
			var a: Dictionary = list[i]
			var row := direction_row(agent_heading(a), right, forward)
			var walking := is_walking(a)
			var frames := int(meta["walk_frames"] if walking else meta["idle_frames"])
			var fps := float(meta["walk_fps"] if walking else meta["idle_fps"])
			var col := frame_column(seconds, fps, frames, i * IDLE_PHASE_STEP)
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY,
					WorldRenderer3D.agent_position(a, alpha, heights)))
			mm.set_instance_custom_data(i, Color(col, row, 1.0 if walking else 0.0, 0.0))

## True when a sheet for the species is in the sheet metadata.
func has_species(species_id: String) -> bool:
	return meta.get("species", {}).has(species_id)

## How many agents of the species are currently drawn.
func drawn_count(species_id: String) -> int:
	var pool: MultiMeshInstance3D = _pools.get(species_id)
	return pool.multimesh.visible_instance_count if pool != null else 0

func _pool_for(species_id: String) -> MultiMeshInstance3D:
	if _pools.has(species_id):
		return _pools[species_id]
	var idle := _sheet(species_id, "idle")
	var walk := _sheet(species_id, "walk")
	if idle == null or walk == null:
		_pools[species_id] = null  # not imported (a fresh clone): draw nothing
		return null
	var info: Dictionary = meta["species"][species_id]
	var size := float(info["world_width"]) * UNITS_PER_METRE
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	quad.center_offset = Vector3(0.0, (0.5 - float(info["anchor"])) * size, 0.0)
	var material := ShaderMaterial.new()
	material.shader = _shader
	material.set_shader_parameter("idle_sheet", idle)
	material.set_shader_parameter("walk_sheet", walk)
	material.set_shader_parameter("idle_grid", Vector2(float(meta["idle_frames"]), float(meta["directions"])))
	material.set_shader_parameter("walk_grid", Vector2(float(meta["walk_frames"]), float(meta["directions"])))
	material.set_shader_parameter("push", CAMERA_PUSH)
	quad.material = material
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	var node := MultiMeshInstance3D.new()
	node.name = "Pool_" + species_id
	node.multimesh = mm
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	_pools[species_id] = node
	return node

func _sheet(species_id: String, mode: String) -> Texture2D:
	var path := SHEET_DIR + species_id + "_" + mode + ".png"
	return load(path) as Texture2D if ResourceLoader.exists(path) else null
