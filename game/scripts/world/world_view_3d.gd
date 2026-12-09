## The 3D world view behind the WorldView seam (ADR 0023 step 5): pointy-top
## hex prisms on the ground plane, an orbit camera rig, and picking by a ray
## from the camera resolved to an axial coordinate, with no physics bodies.
## The geometry statics here are the single source of truth for 3D placement.
class_name WorldView3D
extends WorldView

const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
## Rows of the pointy-top layout sit sqrt(3)/2 of a tile apart and half a tile
## sheared, so the prisms tile with no gap (the 2D view rounds this to 0.87).
const ROW_STEP := 0.8660254037844386
const ROW_SHEAR := 0.5
## A ray this close to level is treated as never reaching the ground. The
## camera's pitch limits keep every screen ray well below it.
const LEVEL_RAY_EPSILON := 1e-4
const FALLBACK_VIEWPORT_HEIGHT := CameraRig3D.FALLBACK_VIEWPORT_HEIGHT
## Framing searches this many halvings for the boom that shows the asked size
## when the terrain has lifted the camera (one part in 4096 of the boom).
const FRAME_LIFT_SEARCH_STEPS := 12
## Re-centring passes in `frame_tiles_in`, and the miss (px) it stops at.
const FRAME_CENTRE_PASSES := 4
const FRAME_CENTRE_TOLERANCE_PX := 1.0

## The rig this view frames through. Null leaves framing a no-op, which is
## what the pure tests use.
var rig: CameraRig3D
## The height field picking, framing and the camera share. Flat until loaded.
var terrain: TerrainHeights

func _init(view_rig: CameraRig3D = null, heights: TerrainHeights = null) -> void:
	rig = view_rig
	terrain = heights if heights != null else TerrainHeights.new()
	if rig != null:
		rig.terrain = terrain

# --- geometry (pure) ---------------------------------------------------------

## The centre of tile `c` on the flat ground plane (y = 0), in world units.
## x grows with q and r; z grows with r, so rows run toward the default camera.
static func tile_centre(c: Vector2i) -> Vector3:
	return Vector3(HEX * (c.x + c.y * ROW_SHEAR), 0.0, HEX * ROW_STEP * c.y)

## The tile whose hexagon contains ground point `p` (y ignored). Exact cube
## rounding, so points near a corner resolve to the hex they are really in.
static func coord_at_ground(p: Vector3) -> Vector2i:
	var r := p.z / (HEX * ROW_STEP)
	var q := p.x / HEX - r * ROW_SHEAR
	return cube_round(q, r)

## Round fractional axial (q, r) to the nearest hex: round all three cube
## coordinates and fix the one that moved furthest.
static func cube_round(q: float, r: float) -> Vector2i:
	var s := -q - r
	var rq := roundf(q)
	var rr := roundf(r)
	var rs := roundf(s)
	var dq := absf(rq - q)
	var dr := absf(rr - r)
	var ds := absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))

## True when a ray from `origin` along `direction` reaches the ground plane
## in front of it.
static func ray_reaches_ground(origin: Vector3, direction: Vector3) -> bool:
	return direction.y < -LEVEL_RAY_EPSILON and origin.y > 0.0

## Where a ray meets the ground plane y = 0. Only meaningful when
## `ray_reaches_ground` is true.
static func ray_ground_point(origin: Vector3, direction: Vector3) -> Vector3:
	var t := -origin.y / direction.y
	return origin + direction * t

## The tile a ray lands on over a flat board, or `fallback` when it never
## reaches the ground. The view picks with `TerrainHeights.tile_under_ray`.
static func tile_under_ray(origin: Vector3, direction: Vector3, fallback: Vector2i) -> Vector2i:
	if not ray_reaches_ground(origin, direction):
		return fallback
	return coord_at_ground(ray_ground_point(origin, direction))

## How many viewport pixels a tile spans flat-to-flat at `distance` from a
## perspective camera with vertical field of view `fov_deg`, at the centre of
## a viewport `viewport_height` pixels tall.
static func tile_px_at_distance(distance: float, viewport_height: float, fov_deg: float) -> float:
	return HEX * viewport_height / (2.0 * distance * tan(deg_to_rad(fov_deg) * 0.5))

## Inverse of `tile_px_at_distance`: the boom length that shows a tile at `tile_px`.
static func distance_for_tile_px(tile_px: float, viewport_height: float, fov_deg: float) -> float:
	return HEX * viewport_height / (2.0 * tile_px * tan(deg_to_rad(fov_deg) * 0.5))

## The ground-plane rectangle (x, z) spanned by the centres of `coords`.
## A zero rect at the origin when empty.
static func ground_bounds(coords: Array) -> Rect2:
	if coords.is_empty():
		return Rect2()
	var first := tile_centre(coords[0])
	var bounds := Rect2(Vector2(first.x, first.z), Vector2.ZERO)
	for c: Vector2i in coords:
		var p := tile_centre(c)
		bounds = bounds.expand(Vector2(p.x, p.z))
	return bounds

# --- the seam ----------------------------------------------------------------

## The centre of tile `c` on its top surface.
func tile_to_world(c: Vector2i) -> Vector3:
	return tile_centre(c) + Vector3(0.0, terrain.top(c), 0.0)

func screen_to_tile(screen_position: Vector2) -> Vector2i:
	var fallback := coord_at_ground(rig.pivot) if rig != null else Vector2i.ZERO
	if rig == null or rig.camera == null or not rig.camera.is_inside_tree():
		return fallback
	var camera := rig.camera
	return terrain.tile_under_ray(camera.project_ray_origin(screen_position),
			camera.project_ray_normal(screen_position), fallback)

func frame_tiles(coords: Array, on_screen_tile_px: float) -> void:
	if rig == null:
		return
	if not coords.is_empty():
		var centre := ground_bounds(coords).get_center()
		rig.set_pivot(Vector3(centre.x, 0.0, centre.y))
	var boom := distance_for_tile_px(on_screen_tile_px, viewport_height(),
			SimulationConstants.CAMERA_FOV_DEG)
	rig.set_distance(boom)
	# A camera lifted clear of the terrain sits farther from the focus than its
	# boom. The focus distance grows with the boom, so search the shorter booms
	# for the one whose camera ends up `boom` from the focus.
	if focus_distance() <= rig.distance + LEVEL_RAY_EPSILON:
		return
	var short := SimulationConstants.CAMERA_DISTANCE_MIN
	var long := rig.distance
	for _i: int in FRAME_LIFT_SEARCH_STEPS:
		rig.set_distance((short + long) * 0.5)
		if focus_distance() > boom:
			long = rig.distance
		else:
			short = rig.distance
	rig.set_distance((short + long) * 0.5)

func frame_tiles_in(coords: Array, on_screen_tile_px: float, visible_rect: Rect2,
		_viewport_size: Vector2) -> void:
	frame_tiles(coords, on_screen_tile_px)
	if rig == null or rig.camera == null or coords.is_empty() or not rig.camera.is_inside_tree():
		return
	# The pivot sits at the viewport's centre. Pan until the play area's centre is at the rect's;
	# perspective makes one step inexact, so repeat.
	var centre := ground_bounds(coords).get_center()
	var ground := Vector3(centre.x, terrain.smooth_at(centre.x, centre.y), centre.y)
	for _i: int in FRAME_CENTRE_PASSES:
		var shift := visible_rect.get_center() - rig.camera.unproject_position(ground)
		if shift.length() < FRAME_CENTRE_TOLERANCE_PX:
			return
		rig.drag_pan(shift)

## The tile size at the focus (the rig's pivot): a tile's flat-to-flat width
## across the screen at the true camera-to-pivot distance, which is the boom
## unless the terrain lifted the camera. Tilt and turn do not change it.
func on_screen_tile_px() -> float:
	if rig == null:
		return tile_px_at_distance(SimulationConstants.CAMERA_DISTANCE_MIN,
				FALLBACK_VIEWPORT_HEIGHT, SimulationConstants.CAMERA_FOV_DEG)
	return tile_px_at_distance(focus_distance(), viewport_height(), SimulationConstants.CAMERA_FOV_DEG)

## How far the camera is from the point it looks at, in world units.
func focus_distance() -> float:
	if rig == null or rig.camera == null:
		return SimulationConstants.CAMERA_DISTANCE_MIN
	return rig.camera.position.distance_to(rig.pivot)

func segment_zoom_activate_px() -> float:
	return float(SimulationConstants.SEGMENT_ZOOM_3D_ACTIVATE_PX)

func segment_zoom_deactivate_px() -> float:
	return float(SimulationConstants.SEGMENT_ZOOM_3D_DEACTIVATE_PX)

func capture_framing() -> Dictionary:
	if rig == null:
		return {}
	return rig.capture()

func restore_framing(framing: Dictionary) -> void:
	if rig == null or framing.is_empty():
		return
	rig.restore(framing)

func pan_by(screen_delta: Vector2) -> void:
	if rig != null:
		rig.drag_pan(screen_delta)

func zoom_by(factor: float, _screen_centre: Vector2) -> void:
	if rig != null and factor > 0.0:
		rig.set_distance(rig.distance / factor)

func rotate_by(radians: float) -> void:
	if rig != null:
		rig.set_yaw(rig.yaw + radians)

func tilt_by(screen_dy: float) -> void:
	if rig != null:
		rig.set_pitch(rig.pitch_deg + screen_dy * SimulationConstants.CAMERA_DRAG_TILT_DEG_PER_PX)

## Keep the camera's pivot over the tiles `coords` (the loaded sub-area).
func bound_to(coords: Array) -> void:
	if rig != null:
		rig.set_bounds(ground_bounds(coords))

## The height in pixels of the viewport the rig draws into; the project's
## design height before it is in a tree.
func viewport_height() -> float:
	if rig != null and rig.is_inside_tree():
		return rig.get_viewport().get_visible_rect().size.y
	return FALLBACK_VIEWPORT_HEIGHT
