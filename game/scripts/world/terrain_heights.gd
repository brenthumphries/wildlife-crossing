## The 3D view's height field: the top surface of every tile, a smooth height for the camera, the skirt each prism needs and a ray march against it. View data only.
class_name TerrainHeights
extends RefCounted

const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
const STEP := SimulationConstants.HEX_ELEVATION_STEP
const SKIRT := SimulationConstants.HEX_SKIRT
## The ray march advances this far along the ray per sample: a quarter of a
## tile, so no ridge one tile wide can be stepped over.
const MARCH_STEP := HEX * 0.25
## Bisection passes that tighten a hit between the last miss and the first hit.
const REFINE_PASSES := 12
const NO_HIT := Vector2i(2147483647, 2147483647)

## Top surface height by tile, in world units. A tile not listed sits at 0.
var _tops: Dictionary = {}
var _min := 0.0
var _max := 0.0

## Replace the field with the elevation in `world`, `HEX_ELEVATION_STEP` a step.
func load_world(world: WorldData) -> void:
	_tops.clear()
	if world != null:
		for c in world.all_coords():
			_tops[c] = world.elevation_at(c) * STEP
	_refresh_range()

## Set one tile's top height directly (tests and tools).
func set_top(c: Vector2i, height: float) -> void:
	_tops[c] = height
	_refresh_range()

## The height of tile `c`'s top surface.
func top(c: Vector2i) -> float:
	return _tops.get(c, 0.0)

## The lowest top, never above 0: the level the board's base slab hangs from.
func floor_height() -> float:
	return _min

## The highest top, never below 0.
func ceiling_height() -> float:
	return _max

## True when every tile is at 0, so the flat-plane maths is exact.
func is_flat() -> bool:
	return _min == 0.0 and _max == 0.0

## The height of the real surface at ground point (x, z): the top of the tile
## it is over, which is where a ray stops.
func surface_at(x: float, z: float) -> float:
	return top(WorldView3D.coord_at_ground(Vector3(x, 0.0, z)))

## A continuous height at (x, z) for a camera pivot to ride: the tile tops
## blended by a hat of radius one tile, so it equals a tile's top at its centre
## and moves evenly across the seams instead of jumping a step.
func smooth_at(x: float, z: float) -> float:
	var p := Vector3(x, 0.0, z)
	var home := WorldView3D.coord_at_ground(p)
	var total := 0.0
	var weighted := 0.0
	var candidates: Array[Vector2i] = [home]
	candidates.append_array(HexGrid.neighbors(home))
	for c in candidates:
		var w := maxf(0.0, 1.0 - WorldView3D.tile_centre(c).distance_to(Vector3(x, 0.0, z)) / HEX)
		total += w
		weighted += w * top(c)
	return weighted / total if total > 0.0 else top(home)

## How deep tile `c`'s side walls run below its top: the skirt, and further if a
## neighbour (or the edge of the board) is lower, so no gap shows between them.
func skirt_depth(c: Vector2i) -> float:
	var lowest := top(c)
	for n in HexGrid.neighbors(c):
		lowest = minf(lowest, top(n) if _tops.has(n) else _min)
	return SKIRT + top(c) - lowest

## The tile a ray meets first, hill tops and side walls included, or `fallback`
## when it never comes down to the lowest tile. The ray is marched, not cast
## against physics, then tightened by bisection.
func tile_under_ray(origin: Vector3, direction: Vector3, fallback: Vector2i) -> Vector2i:
	var hit := first_hit(origin, direction)
	return fallback if hit.is_empty() else hit["coord"]

## The first surface a ray meets as { "coord": Vector2i, "point": Vector3 }, or
## an empty Dictionary for a ray that rises, runs level or never gets low enough.
func first_hit(origin: Vector3, direction: Vector3) -> Dictionary:
	if direction.y >= -WorldView3D.LEVEL_RAY_EPSILON or origin.y <= _min:
		return {}
	var t_end := (_min - origin.y) / direction.y
	var t := maxf(0.0, (_max - origin.y) / direction.y)
	var last_miss := t
	while t <= t_end:
		var p := origin + direction * t
		if p.y <= surface_at(p.x, p.z):
			return _refine(origin, direction, last_miss, t)
		last_miss = t
		t += MARCH_STEP
	# Past the last sample the ray may still dip under the lowest level.
	var p_end := origin + direction * t_end
	if p_end.y <= surface_at(p_end.x, p_end.z) + WorldView3D.LEVEL_RAY_EPSILON:
		return _refine(origin, direction, last_miss, t_end)
	return {}

func _refine(origin: Vector3, direction: Vector3, miss: float, hit: float) -> Dictionary:
	var lo := miss
	var hi := hit
	for i in REFINE_PASSES:
		var mid := (lo + hi) * 0.5
		var p := origin + direction * mid
		if p.y <= surface_at(p.x, p.z):
			hi = mid
		else:
			lo = mid
	var point := origin + direction * hi
	return { "coord": WorldView3D.coord_at_ground(point), "point": point }

func _refresh_range() -> void:
	_min = 0.0
	_max = 0.0
	for h: float in _tops.values():
		_min = minf(_min, h)
		_max = maxf(_max, h)
