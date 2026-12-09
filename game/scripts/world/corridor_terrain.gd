## Builds the corridor map's 3D geometry from a CorridorMap (C50): a heightmap mesh coloured by land cover with the locked sub-areas desaturated, and flat ribbons for rivers and highways. Static and pure, so the suite can pin the colours and the sizes.
class_name CorridorTerrain
extends RefCounted

## The corridor is drawn at this fraction of the live world's scale (2 world units per km),
## and its relief is stretched, because true relief is invisible across 2000 km.
const SCALE_VS_LIVE_WORLD := 0.05
const ELEVATION_EXAGGERATION := 10.0
const UNITS_PER_KM := SimulationConstants.HEX_FLAT_TO_FLAT * SCALE_VS_LIVE_WORLD
const SEA_LEVEL := 0.0
## Ribbons are this wide in world units and float this far over the ground under them.
const RIVER_WIDTH := 0.22
const ROAD_WIDTH := 0.3
const RIBBON_LIFT := 0.05
## Locked sub-areas (art-direction §7): chroma kept, then a darkening toward the locked tint.
const LOCKED_CHROMA := 0.25
const LOCKED_TINT := Color("#6B6E73")
const LOCKED_TINT_MIX := 0.3
## Land-cover palette: art-direction §2 hues, with the corridor's own mixes for dry grass and scrub.
const COLOR_SEA := Color("#2B5A72")
const COLOR_LAKE := Color("#4F96A6")
const COLOR_SNOW := Color("#E8EEF2")
const COLOR_BARE := Color("#8A8E97")
const COLOR_FOREST := Color("#3A5F40")
const COLOR_SCRUB := Color("#8E9A62")
const COLOR_GRASS := Color("#A8B560")
const COLOR_CROP := Color("#C9B872")
const COLOR_WETLAND := Color("#9CA84E")
const COLOR_BUILT := Color("#9A968C")
const COLOR_RIVER := Color("#4F96A6")
const COLOR_ROAD := Color("#E3B94F")

## The colour of a cover class before any lock treatment.
static func cover_color(cover_class: int) -> Color:
	match cover_class:
		CorridorMap.SEA: return COLOR_SEA
		CorridorMap.LAKE: return COLOR_LAKE
		CorridorMap.SNOW: return COLOR_SNOW
		CorridorMap.BARE: return COLOR_BARE
		CorridorMap.FOREST: return COLOR_FOREST
		CorridorMap.SCRUB: return COLOR_SCRUB
		CorridorMap.GRASS: return COLOR_GRASS
		CorridorMap.CROP: return COLOR_CROP
		CorridorMap.WETLAND: return COLOR_WETLAND
		CorridorMap.BUILT: return COLOR_BUILT
	return Color.BLACK

## `color` desaturated to LOCKED_CHROMA and nudged toward the locked tint.
static func locked_color(color: Color) -> Color:
	var grey := color.get_luminance()
	var flat := Color(grey, grey, grey).lerp(color, LOCKED_CHROMA)
	return flat.lerp(LOCKED_TINT, LOCKED_TINT_MIX)

## World units per cell side.
static func cell_units(map: CorridorMap) -> float:
	return map.cell_km * UNITS_PER_KM

## The height in world units of an elevation in metres.
static func height_of(metres: float) -> float:
	return metres / 1000.0 * UNITS_PER_KM * ELEVATION_EXAGGERATION

## The world position of a point in cell coordinates, on the ground (y from `height`).
static func world_of(map: CorridorMap, cell_position: Vector2, height: float = 0.0) -> Vector3:
	var u := cell_units(map)
	return Vector3(cell_position.x * u, height, cell_position.y * u)

## The ground height in world units under `cell_position`, bilinear over the cell centres.
static func ground_height(map: CorridorMap, cell_position: Vector2) -> float:
	var fx := cell_position.x - 0.5
	var fy := cell_position.y - 0.5
	var c0 := floori(fx)
	var r0 := floori(fy)
	var tx := fx - c0
	var ty := fy - r0
	var top := lerpf(_h(map, c0, r0), _h(map, c0 + 1, r0), tx)
	var bottom := lerpf(_h(map, c0, r0 + 1), _h(map, c0 + 1, r0 + 1), tx)
	return lerpf(top, bottom, ty)

static func _h(map: CorridorMap, column: int, row: int) -> float:
	column = clampi(column, 0, map.cols - 1)
	row = clampi(row, 0, map.rows - 1)
	if map.cover_at(column, row) == CorridorMap.SEA or map.cover_at(column, row) == CorridorMap.VOID:
		return SEA_LEVEL
	return height_of(map.elevation_at(column, row))

## The cell (column, row) -> locked flag, for the cells inside a locked sub-area's outline.
static func locked_cells(map: CorridorMap, locked_ids: Array) -> Dictionary:
	var out := {}
	for id: int in locked_ids:
		if not map.sub_areas.has(id):
			continue
		var outline: PackedVector2Array = map.sub_areas[id]["outline"]
		var box := Rect2(outline[0], Vector2.ZERO)
		for p: Vector2 in outline:
			box = box.expand(p)
		for r in range(maxi(floori(box.position.y), 0), mini(ceili(box.end.y) + 1, map.rows)):
			for c in range(maxi(floori(box.position.x), 0), mini(ceili(box.end.x) + 1, map.cols)):
				if Geometry2D.is_point_in_polygon(Vector2(c + 0.5, r + 0.5), outline):
					out[Vector2i(c, r)] = true
	return out

## The terrain mesh: one vertex per cell centre, lit by normals from the height field,
## coloured by cover (locked cells treated). A quad is drawn where all four corners are in the corridor.
static func build_terrain(map: CorridorMap, locked_ids: Array = []) -> ArrayMesh:
	var locked := locked_cells(map, locked_ids)
	var u := cell_units(map)
	var count := map.cols * map.rows
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(count)
	normals.resize(count)
	colors.resize(count)
	for r in map.rows:
		for c in map.cols:
			var i := r * map.cols + c
			verts[i] = Vector3((c + 0.5) * u, _h(map, c, r), (r + 0.5) * u)
			var dx := _h(map, c + 1, r) - _h(map, c - 1, r)
			var dz := _h(map, c, r + 1) - _h(map, c, r - 1)
			normals[i] = Vector3(-dx, 2.0 * u, -dz).normalized()
			var color := cover_color(map.cover_at(c, r))
			colors[i] = locked_color(color) if locked.has(Vector2i(c, r)) else color
	var indices := PackedInt32Array()
	for r in map.rows - 1:
		for c in map.cols - 1:
			if map.cover_at(c, r) == CorridorMap.VOID or map.cover_at(c + 1, r) == CorridorMap.VOID \
					or map.cover_at(c, r + 1) == CorridorMap.VOID \
					or map.cover_at(c + 1, r + 1) == CorridorMap.VOID:
				continue
			var a := r * map.cols + c
			var b := a + 1
			var d := a + map.cols
			var e := d + 1
			indices.append_array([a, b, d, b, e, d])   # clockwise from above: the front face is up
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh

## One flat ribbon mesh for every line, `width` world units wide, riding the ground.
static func build_ribbons(map: CorridorMap, lines: Array[PackedVector2Array], width: float,
		color: Color) -> ArrayMesh:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var half := width * 0.5
	for line: PackedVector2Array in lines:
		if line.size() < 2:
			continue
		var base := verts.size()
		for k in line.size():
			var before := line[maxi(k - 1, 0)]
			var after := line[mini(k + 1, line.size() - 1)]
			var along := (after - before).normalized()
			var side := Vector2(-along.y, along.x) * half / cell_units(map)
			var y := ground_height(map, line[k]) + RIBBON_LIFT
			verts.append(world_of(map, line[k] + side, y))
			verts.append(world_of(map, line[k] - side, y))
		for k in line.size() - 1:
			var i := base + k * 2
			indices.append_array([i, i + 1, i + 2, i + 1, i + 3, i + 2])
	var mesh := ArrayMesh.new()
	if verts.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var colors := PackedColorArray()
	colors.resize(verts.size())
	colors.fill(color)
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
