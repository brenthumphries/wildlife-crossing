## The 3D map overlays (C55): connectivity heatmap, build preview, segment hover and hotspot rings, as flat decals that sit on each tile's raised top.
class_name WorldOverlays3D
extends Node3D

const HEX := SimulationConstants.HEX_FLAT_TO_FLAT
## A decal floats this far over a tile's top so it never z-fights the surface,
## and clears the low relief of a tile model's ground.
const DECAL_LIFT := 0.06
## Each layer sits a little higher than the one below, so where two overlap
## (a hovered tile that is also chosen) the order is fixed at every tilt.
const LAYER_STEP := 0.02
## Decals are drawn this fraction of a full tile, leaving the seams visible.
const DECAL_FILL := 0.92
## Hotspot ring: its mid radius as a fraction of the tile's half width, and its width.
const RING_RADIUS_FRACTION := 0.8
const RING_WIDTH := 0.16
const RING_POINTS := 32
## Transparent materials sort by render priority; later layers draw over earlier ones.
const PRIORITY_HEAT := 1
const PRIORITY_SEGMENT := 2
const PRIORITY_BUILD := 3
const PRIORITY_RING := 4
const PRIORITY_OUTLINE := 5
## Legibility (C65): under the season grade and over forest the TilePalette fills were too
## faint, so the overlays draw stronger fills and white-edged outlines.
## Chosen build tiles: a bright blue (TilePalette.COLOR_BUILD_CHOSEN's meaning), near opaque, outlined.
const COLOR_CHOSEN_3D := Color(0.20, 0.45, 1.0, 0.92)
## Segment hover: TilePalette's violet, raised in strength and outlined.
const COLOR_SEGMENT_3D := Color(0.72, 0.38, 1.0, 0.85)
const COLOR_OUTLINE := Color(1.0, 1.0, 1.0, 0.95)
const OUTLINE_WIDTH := 0.10
## A completed overpass: the completed-crossing gold, laid along the span so the pieces read as one line.
const COLOR_SPAN_3D := Color(0.95, 0.78, 0.18, 0.62)
const SPAN_TYPE := "overpass"
## Added to the heat's alpha (the PRD's 40% disappears under a season grade at wide framing).
const HEAT_ALPHA_BOOST := 0.30
const HEAT_ALPHA_MAX := 0.88

## Set by WorldRenderer3D. The renderer carries the build and hover state Main
## sets; the overlay only reads it.
var renderer: WorldRenderer3D = null
## The connectivity overlay's cached scores. Read only; it still owns the
## signals and the active state.
var connectivity: ConnectivityOverlay = null

var _heat: MultiMeshInstance3D
var _segment: MultiMeshInstance3D
var _chosen: MultiMeshInstance3D
var _hover: MultiMeshInstance3D
var _rings: MultiMeshInstance3D
var _chosen_outline: MultiMeshInstance3D
var _segment_outline: MultiMeshInstance3D
var _span: MultiMeshInstance3D
var _hex_mesh: ArrayMesh
## The tiles the heat layer drew last, with their base alpha, so the pulse can
## rewrite just the pulsing ones each frame.
## What each layer drew last, by layer node name: [{coord, color, origin}]. The
## draw buffers can't be read back on every backend (the headless one returns
## zeros), so the tests and tools read this record instead.
var _shown: Dictionary = {}

func _ready() -> void:
	_hex_mesh = build_hex_mesh(HEX * DECAL_FILL)
	_heat = _layer("Heat", _hex_mesh, PRIORITY_HEAT)
	_segment = _layer("SegmentHover", _hex_mesh, PRIORITY_SEGMENT)
	_chosen = _layer("BuildChosen", _hex_mesh, PRIORITY_BUILD)
	_hover = _layer("BuildHover", _hex_mesh, PRIORITY_BUILD + 1)
	_span = _layer("CrossingSpan", build_hex_mesh(HEX), PRIORITY_HEAT)
	var outline := build_outline_mesh(HEX * DECAL_FILL, OUTLINE_WIDTH)
	_chosen_outline = _layer("BuildChosenOutline", outline, PRIORITY_OUTLINE)
	_segment_outline = _layer("SegmentOutline", build_outline_mesh(HEX * DECAL_FILL, OUTLINE_WIDTH),
			PRIORITY_OUTLINE)
	_rings = _layer("HotspotRings", build_ring_mesh(HEX * 0.5 * RING_RADIUS_FRACTION, RING_WIDTH),
			PRIORITY_RING)

func _process(_delta: float) -> void:
	if renderer == null or renderer.sim == null or renderer.sim.world == null:
		return
	_update_heat()
	_update_span()
	_update_segment()
	_update_build()
	_update_rings()

# --- what each layer shows (pure, for the tests) ---------------------------------

## The connectivity heat for the loaded world: [coord, colour] for every tile
## the overlay colours, the pulsing tiles at the breathing alpha. Empty when
## the overlay is inactive or absent.
static func heat_cells(overlay: ConnectivityOverlay, world: WorldData) -> Array:
	var cells: Array = []
	if overlay == null or not overlay.active or world == null:
		return cells
	for c: Vector2i in world.all_coords():
		var col := overlay.tile_color(c)
		if overlay.is_pulse_tile(c):
			col = overlay.pulse_color()
		if col.a > 0.0:
			col.a = minf(col.a + HEAT_ALPHA_BOOST, HEAT_ALPHA_MAX)
			cells.append([c, col])
	return cells

## The colour the build hover draws at `hover`: green if clicking would add it,
## red if not. Null (no hover decal) when there is no build mode or the tile
## is off the board.
static func hover_color(mode: BuildMode, world: WorldData, hover: Vector2i) -> Variant:
	if mode == null or world == null or not world.has_tile(hover):
		return null
	var valid := mode.is_selectable(hover) or mode.is_chosen(hover)
	return TilePalette.COLOR_BUILD_HOVER_VALID if valid else TilePalette.COLOR_BUILD_HOVER_INVALID

## The tiles to mark as corridor-study hotspots for `area_id`: the deadliest-first
## `hotspots` of the corridor study layer, read through `InformationManager.layer`.
## Empty when `info` is null or the study is not held for that area.
static func hotspot_tiles(info: InformationManager, area_id: int) -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	if info == null:
		return tiles
	var layer: Dictionary = info.layer(InformationManager.CORRIDOR_STUDY, area_id)
	for h: Dictionary in layer.get("hotspots", []):
		tiles.append(h["tile"])
	return tiles

## `coords` that are on the board, in order.
static func on_board(world: WorldData, coords: Array) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if world == null:
		return out
	for c: Vector2i in coords:
		if world.has_tile(c):
			out.append(c)
	return out

## Where a decal for tile `c` sits: centred on its raised top, `layer` steps up.
## `rise` floats it over a model that stands on the tile (the heat uses it so the
## tint reads over the canopy instead of being buried in it).
static func decal_transform(heights: TerrainHeights, c: Vector2i, layer: int,
		rise: float = 0.0) -> Transform3D:
	var origin := WorldView3D.tile_centre(c)
	origin.y = heights.top(c) + rise + DECAL_LIFT + LAYER_STEP * layer
	return Transform3D(Basis.IDENTITY, origin)

# --- layers --------------------------------------------------------------------

func _update_heat() -> void:
	var cells := heat_cells(connectivity, renderer.sim.world)
	var coords: Array = []
	var colors: Array = []
	for cell: Array in cells:
		coords.append(cell[0])
		colors.append(cell[1])
	_fill(_heat, coords, colors, 0, true)

func _update_segment() -> void:
	var tiles := on_board(renderer.sim.world, renderer.segment_hover_tiles)
	_fill(_segment, tiles, COLOR_SEGMENT_3D, 1, true)
	_fill(_segment_outline, tiles, COLOR_OUTLINE, 5, true)

## Gold under every tile of a built overpass, full hex so neighbours touch. It lies on the
## ground, not over the models, so the bridges stand above it and it tints the road
## between them.
func _update_span() -> void:
	var tiles: Array[Vector2i] = []
	var covered: Dictionary = renderer.sim.infrastructure.coverage() \
			if renderer.sim.infrastructure != null else {}
	for c: Vector2i in covered:
		if String(covered[c]) == SPAN_TYPE and renderer.sim.world.has_tile(c):
			tiles.append(c)
	_fill(_span, tiles, COLOR_SPAN_3D, 0, false)

func _update_build() -> void:
	var mode := renderer.build_mode
	var world := renderer.sim.world
	if mode == null:
		_fill(_chosen, [], Color.WHITE, 2)
		_fill(_chosen_outline, [], Color.WHITE, 2)
		_fill(_hover, [], Color.WHITE, 3)
		return
	var chosen := on_board(world, mode.chosen_tiles())
	_fill(_chosen, chosen, COLOR_CHOSEN_3D, 2, true)
	_fill(_chosen_outline, chosen, COLOR_OUTLINE, 5, true)
	var col: Variant = hover_color(mode, world, renderer.build_hover)
	if col == null:
		_fill(_hover, [], Color.WHITE, 3)
	else:
		_fill(_hover, [renderer.build_hover], col, 3, true)

func _update_rings() -> void:
	var coords: Array[Vector2i] = []
	if renderer.build_mode != null:
		coords = on_board(renderer.sim.world,
				hotspot_tiles(renderer.information, renderer.hotspot_area_id))
	_fill(_rings, coords, TilePalette.COLOR_HOTSPOT, 4)

## Draw `coords` on `layer`, one decal each; `color` is one Color for all or an Array per tile.
func _fill(layer: MultiMeshInstance3D, coords: Array, color: Variant, step: int,
		over_models := false) -> void:
	var mm := layer.multimesh
	mm.instance_count = coords.size()
	var shown: Array = []
	for i in coords.size():
		var rise := renderer.rise_at(coords[i]) if over_models else 0.0
		var xf := decal_transform(renderer.terrain, coords[i], step, rise)
		var col: Color = color[i] if color is Array else color
		mm.set_instance_transform(i, xf)
		mm.set_instance_color(i, col)
		shown.append({ "coord": coords[i], "color": col, "origin": xf.origin })
	_shown[layer.name] = shown

## What `layer_name` ("Heat", "SegmentHover", "BuildChosen", "BuildHover",
## "HotspotRings") drew last: [{coord, color, origin}].
func shown(layer_name: String) -> Array:
	return _shown.get(layer_name, [])

func _layer(layer_name: String, mesh: Mesh, priority: int) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name = layer_name
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mesh.surface_set_material(0, decal_material(priority))
	node.multimesh = mm
	add_child(node)
	return node

## Unshaded, so the orange-to-teal ramp reads the same under the sun, in its
## shadow and at every tilt; alpha-blended so the terrain shows through; depth
## tested so a hill in front still hides it; and never writing depth itself.
static func decal_material(priority: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.render_priority = priority
	return m

## A flat hexagon at y = 0, pointy-top, `flat_to_flat` across, facing up.
static func build_hex_mesh(flat_to_flat: float) -> ArrayMesh:
	var radius := flat_to_flat / sqrt(3.0)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for k in 6:
		var a := deg_to_rad(30.0 + 60.0 * k)
		var b := deg_to_rad(30.0 + 60.0 * (k + 1))
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(cos(a) * radius, 0.0, sin(a) * radius))
		st.add_vertex(Vector3(cos(b) * radius, 0.0, sin(b) * radius))
	return st.commit()

## A flat hexagonal frame (pointy-top) `width` wide, its outer edge `flat_to_flat` across.
static func build_outline_mesh(flat_to_flat: float, width: float) -> ArrayMesh:
	var outer := flat_to_flat / sqrt(3.0)
	var inner := outer - width / cos(deg_to_rad(30.0))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for k in 6:
		var a := deg_to_rad(30.0 + 60.0 * k)
		var b := deg_to_rad(30.0 + 60.0 * (k + 1))
		var oa := Vector3(cos(a) * outer, 0.0, sin(a) * outer)
		var ob := Vector3(cos(b) * outer, 0.0, sin(b) * outer)
		var ia := Vector3(cos(a) * inner, 0.0, sin(a) * inner)
		var ib := Vector3(cos(b) * inner, 0.0, sin(b) * inner)
		for v: Vector3 in [ia, oa, ob, ia, ob, ib]:
			st.add_vertex(v)
	return st.commit()

## A flat ring in the y = 0 plane around the origin, `width` wide, its middle at `radius`.
static func build_ring_mesh(radius: float, width: float) -> ArrayMesh:
	var inner := radius - width * 0.5
	var outer := radius + width * 0.5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_normal(Vector3.UP)
	for k in RING_POINTS:
		var a := TAU * k / RING_POINTS
		var b := TAU * (k + 1) / RING_POINTS
		var ia := Vector3(cos(a) * inner, 0.0, sin(a) * inner)
		var oa := Vector3(cos(a) * outer, 0.0, sin(a) * outer)
		var ib := Vector3(cos(b) * inner, 0.0, sin(b) * inner)
		var ob := Vector3(cos(b) * outer, 0.0, sin(b) * outer)
		for v: Vector3 in [ia, oa, ob, ia, ob, ib]:
			st.add_vertex(v)
	return st.commit()
