## The corridor-scale world map's data (C50, ADR 0025): a coarse heightmap and land-cover grid over the whole Yellowstone-to-Yukon corridor, the 12 sub-areas' outlines and the major rivers and highways, all read from `world_map.json`, which `tools/geo_build.py --corridor` derives from real data. Pure data: no nodes, no drawing.
class_name CorridorMap
extends RefCounted

const PATH := "res://data/world_map.json"

## Cover classes, the order of `cover_classes` in the file (void is outside the corridor).
const VOID := 0
const SEA := 1
const LAKE := 2
const SNOW := 3
const BARE := 4
const FOREST := 5
const SCRUB := 6
const GRASS := 7
const CROP := 8
const WETLAND := 9
const BUILT := 10

## Grid size in cells, and the cell's width in km.
var cols := 0
var rows := 0
var cell_km := 1.0
## Elevation in metres and cover class per cell, row-major from the north-west corner.
var elevation_m := PackedInt32Array()
var cover := PackedByteArray()
## Sub-area id -> { "outline": PackedVector2Array, "centre": Vector2 }, in cell coordinates
## (x to the east, y to the south; a cell's centre is at column + 0.5, row + 0.5).
var sub_areas: Dictionary = {}
## Each a PackedVector2Array in cell coordinates.
var rivers: Array[PackedVector2Array] = []
var roads: Array[PackedVector2Array] = []

## Read the map at `path`, or null when it is missing or malformed.
static func load_file(path: String = PATH) -> CorridorMap:
	if not FileAccess.file_exists(path):
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return null
	return from_dict(parsed)

## Build the map from a parsed file, or null when a field is missing or its size is wrong.
static func from_dict(doc: Dictionary) -> CorridorMap:
	for key: String in ["cols", "rows", "cell_km", "elevation_m", "cover", "sub_areas"]:
		if not doc.has(key):
			return null
	var map := CorridorMap.new()
	map.cols = int(doc["cols"])
	map.rows = int(doc["rows"])
	map.cell_km = float(doc["cell_km"])
	var count := map.cols * map.rows
	var heights := Marshalls.base64_to_raw(String(doc["elevation_m"]))
	map.cover = Marshalls.base64_to_raw(String(doc["cover"]))
	if count <= 0 or heights.size() != count * 2 or map.cover.size() != count:
		return null
	map.elevation_m.resize(count)
	for i: int in count:
		map.elevation_m[i] = heights.decode_u16(i * 2)
	for entry: Dictionary in doc["sub_areas"]:
		var centre: Array = entry["centre"]
		map.sub_areas[int(entry["id"])] = {
			"outline": _points(entry["outline"]),
			"centre": Vector2(centre[0], centre[1]),
		}
	for line: Array in doc.get("rivers", []):
		map.rivers.append(_points(line))
	for line: Array in doc.get("roads", []):
		map.roads.append(_points(line))
	return map

static func _points(raw: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for p: Array in raw:
		points.append(Vector2(p[0], p[1]))
	return points

## Whether (column, row) is inside the grid.
func has_cell(column: int, row: int) -> bool:
	return column >= 0 and column < cols and row >= 0 and row < rows

## The elevation in metres of a cell; 0 outside the grid.
func elevation_at(column: int, row: int) -> int:
	return elevation_m[row * cols + column] if has_cell(column, row) else 0

## The cover class of a cell; VOID outside the grid.
func cover_at(column: int, row: int) -> int:
	return cover[row * cols + column] if has_cell(column, row) else VOID

## The id of the sub-area whose outline holds `cell_position` (cell coordinates), or 0.
func sub_area_at(cell_position: Vector2) -> int:
	for id: int in sub_areas:
		if Geometry2D.is_point_in_polygon(cell_position, sub_areas[id]["outline"]):
			return id
	return 0

## The centre of a sub-area's outline in cell coordinates; the map's middle when unknown.
func centre_of(sub_area_id: int) -> Vector2:
	if sub_areas.has(sub_area_id):
		return sub_areas[sub_area_id]["centre"]
	return Vector2(cols, rows) * 0.5

## The direction along the corridor, from the lowest-numbered sub-area's centre to the
## highest-numbered one's, as a unit vector in cell coordinates. Zero when there are fewer than two.
func spine_direction() -> Vector2:
	var ids: Array = sub_areas.keys()
	if ids.size() < 2:
		return Vector2.ZERO
	ids.sort()
	return (centre_of(ids[ids.size() - 1]) - centre_of(ids[0])).normalized()

## The cell (column, row) holding `cell_position`.
static func cell_of(cell_position: Vector2) -> Vector2i:
	return Vector2i(floori(cell_position.x), floori(cell_position.y))
