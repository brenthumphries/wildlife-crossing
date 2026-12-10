## Pure rules for turning one model into many orientations: which hex edges a road, rail
## or fence piece joins, which crossing piece a span tile needs, and where props sit.
class_name TileOrientation
extends RefCounted

const EDGE_COUNT := 6
const FULL_MASK := 0b111111
## Edge e of a tile is HexGrid.DIRECTIONS[e], and a model's edge e lies 60 * e degrees
## counter-clockwise (seen from above) from its +x axis, so rotating the model by k steps
## turns edge e into e + k. The Blender generator uses the same numbering.
const EDGE_ANGLE := TAU / EDGE_COUNT
## The two opposite arms of a straight piece, as a mask: edges 0 and 3.
const STRAIGHT_MASK := 0b001001
## Tile ids whose pieces join their own kind across edges.
const JOINED_IDS: Array[String] = ["road", "railway", "fence"]
## Of these, the ones a lone arm is extended to a straight piece for (a road or railway
## runs on or leaves the map; a fence ends in a post).
const EXTENDED_IDS: Array[String] = ["road", "railway"]
const CROSSING_BIOMES: Array[String] = ["forest", "grassland", "alpine"]
const DEFAULT_CROSSING_BIOME := "grassland"
## Tile biomes folded into the three crossing variants (infrastructure.json).
const BIOME_FAMILY := {
	"forest": "forest", "old_growth": "forest", "boreal": "forest",
	"grassland": "grassland", "sagebrush": "grassland", "wetland": "grassland",
	"alpine": "alpine", "cliff": "alpine",
}
const SHAPE_MID := ""
const SHAPE_END := "_end"
const SHAPE_SINGLE := "_single"
## The bridge drawn across each covered road tile of an overpass span, over the road.
const SHAPE_BRIDGE := "_bridge"
## The crossing type drawn as bridges over a visible road rather than as a span piece.
const BRIDGE_TYPE := "overpass"
## Props: how often (one tile in N, by coordinate hash) a straight tile carries one.
const CAR_ONE_IN := 11
const TRUCK_ONE_IN := 11
const TRAIN_ONE_IN := 17
const PROP_HASH_Q := 73856093
const PROP_HASH_R := 19349663
const PROP_MIX := 0x45d9f3b
const PROP_MIX_SHIFT := 16
const PROP_HASH_MASK := 0x7fffffff
const PROP_FLIP_SHIFT := 13

## `mask` turned `steps` edges counter-clockwise.
static func rotate_mask(mask: int, steps: int) -> int:
	var s := posmod(steps, EDGE_COUNT)
	return ((mask << s) | (mask >> (EDGE_COUNT - s))) & FULL_MASK

## The smallest of a mask's six rotations: the shape the model is built for.
static func canonical_mask(mask: int) -> int:
	var best := mask
	for k in EDGE_COUNT:
		best = mini(best, rotate_mask(mask, k))
	return best

## The smallest number of steps that turns the canonical shape into `mask`.
static func rotation_steps(mask: int) -> int:
	var canon := canonical_mask(mask)
	for k in EDGE_COUNT:
		if rotate_mask(canon, k) == mask:
			return k
	return 0

static func arm_count(mask: int) -> int:
	var n := 0
	for e in EDGE_COUNT:
		n += (mask >> e) & 1
	return n

## The rotation of a model turned `steps` edges counter-clockwise about the vertical.
static func basis_for(steps: int) -> Basis:
	return Basis(Vector3.UP, steps * EDGE_ANGLE)

## The edges of `c` whose neighbour has the same tile id, as a mask.
static func joined_mask(world: WorldData, c: Vector2i) -> int:
	var id := world.tile_at(c)
	var mask := 0
	for e in EDGE_COUNT:
		if world.tile_at(HexGrid.neighbor(c, e)) == id:
			mask |= 1 << e
	return mask

## The model name and rotation for a road, railway or fence tile.
static func joined_piece(world: WorldData, c: Vector2i) -> Dictionary:
	var id := world.tile_at(c)
	var mask := joined_mask(world, c)
	if id in EXTENDED_IDS and arm_count(mask) < 2:
		mask = STRAIGHT_MASK if mask == 0 else (mask | rotate_mask(mask, EDGE_COUNT / 2))
	return {
		"model": "tile_%s_m%02d" % [id, canonical_mask(mask)],
		"steps": rotation_steps(mask), "mask": mask,
	}

## Every model name a joined class needs (for tests and the contact sheet).
static func joined_models(id: String) -> Array[String]:
	var seen := {}
	for m in FULL_MASK + 1:
		var canon := canonical_mask(m)
		if id in EXTENDED_IDS and arm_count(canon) < 2:
			continue
		seen[canon] = true
	var names: Array[String] = []
	var masks := seen.keys()
	masks.sort()
	for m: int in masks:
		names.append("tile_%s_m%02d" % [id, m])
	return names

## The crossing variant for a covered tile: the family of the commonest biome among its
## uncovered neighbours (covered tiles are road or river, which have none of their own).
static func crossing_biome(world: WorldData, covered: Dictionary, c: Vector2i) -> String:
	var votes := {}
	for e in EDGE_COUNT:
		var n := HexGrid.neighbor(c, e)
		if covered.has(n):
			continue
		var biome: Variant = world.biome_at(n)
		if biome != null and BIOME_FAMILY.has(biome):
			var family: String = BIOME_FAMILY[biome]
			votes[family] = int(votes.get(family, 0)) + 1
	var best := DEFAULT_CROSSING_BIOME
	var best_votes := 0
	for family: String in CROSSING_BIOMES:
		if int(votes.get(family, 0)) > best_votes:
			best = family
			best_votes = int(votes[family])
	return best

## The piece a covered tile draws, in the three-part shape of ADR 0016's span: joined to
## its covered neighbours of the same type, so a placed crossing reads as one structure.
## The piece's axis (its +x) is turned to run along the span. A lone tile runs across the
## hazard: along the axis whose two neighbours are both open ground.
static func crossing_piece(world: WorldData, covered: Dictionary, c: Vector2i) -> Dictionary:
	var type: String = covered[c]
	var linked := 0
	for e in EDGE_COUNT:
		if covered.get(HexGrid.neighbor(c, e)) == type:
			linked |= 1 << e
	var base := "crossing_%s_%s" % [type, crossing_biome(world, covered, c)]
	var axis := 0
	var best := -1
	for a in EDGE_COUNT / 2:
		var count := ((linked >> a) & 1) + ((linked >> (a + EDGE_COUNT / 2)) & 1)
		if count > best:
			best = count
			axis = a
	if best == 2:
		return {"model": base + SHAPE_MID, "steps": axis}
	if best == 1:
		var edge := axis if (linked >> axis) & 1 else axis + EDGE_COUNT / 2
		return {"model": base + SHAPE_END, "steps": posmod(edge - EDGE_COUNT / 2, EDGE_COUNT)}
	return {"model": base + SHAPE_SINGLE, "steps": _open_axis(world, covered, c)}

static func _open_axis(world: WorldData, covered: Dictionary, c: Vector2i) -> int:
	var best_axis := 0
	var best_open := -1
	for a in EDGE_COUNT / 2:
		var open := 0
		for e in [a, a + EDGE_COUNT / 2]:
			var n := HexGrid.neighbor(c, e)
			if world.has_tile(n) and not world.is_hazardous(n) and not world.is_impassable(n) \
					and not covered.has(n):
				open += 1
		if open > best_open:
			best_open = open
			best_axis = a
	return best_axis

## Which of the crossing model names exist for `crossing_types` (infrastructure.json).
static func crossing_models(crossing_types: Array) -> Array[String]:
	var names: Array[String] = []
	for type: String in crossing_types:
		for biome in CROSSING_BIOMES:
			for shape in [SHAPE_MID, SHAPE_END, SHAPE_SINGLE]:
				names.append("crossing_%s_%s%s" % [type, biome, shape])
			if type == BRIDGE_TYPE:
				names.append("crossing_%s_%s%s" % [type, biome, SHAPE_BRIDGE])
	return names

## True when covered tile `c` keeps its road and gets a bridge across it, instead of a
## span piece that buries the road: an overpass over a road tile.
static func bridges_road(world: WorldData, covered: Dictionary, c: Vector2i) -> bool:
	return String(covered.get(c, "")) == BRIDGE_TYPE and world.tile_at(c) == "road"

## The axis (0..2) a road piece with arms `mask` runs along: the one with both opposite
## arms if it is straight, otherwise the one with the most arms (first on a tie).
static func road_axis(mask: int) -> int:
	var axis := 0
	var best := -1
	for a in EDGE_COUNT / 2:
		var count := ((mask >> a) & 1) + ((mask >> (a + EDGE_COUNT / 2)) & 1)
		if count > best:
			best = count
			axis = a
	return axis

## The bridge on covered road tile `c` as {"model", "steps"}, or {} where none applies.
## The model's road runs along its x axis, so turning it to the road's axis puts the
## deck across the road.
static func bridge_for(world: WorldData, covered: Dictionary, c: Vector2i) -> Dictionary:
	if not bridges_road(world, covered, c):
		return {}
	var mask: int = joined_piece(world, c)["mask"]
	return {
		"model": "crossing_%s_%s%s" % [BRIDGE_TYPE, crossing_biome(world, covered, c), SHAPE_BRIDGE],
		"steps": road_axis(mask),
	}

static func _hash(c: Vector2i) -> int:
	var h := (c.x * PROP_HASH_Q) ^ (c.y * PROP_HASH_R)
	h = ((h >> PROP_MIX_SHIFT) ^ h) * PROP_MIX & PROP_HASH_MASK
	h = ((h >> PROP_MIX_SHIFT) ^ h) * PROP_MIX & PROP_HASH_MASK
	return (h >> PROP_MIX_SHIFT) ^ h

## The edge a train head on tile `c` faces, or -1 if `c` does not carry one.
static func train_facing(world: WorldData, covered: Dictionary, c: Vector2i) -> int:
	if world.tile_at(c) != "railway" or covered.has(c) or world.is_frozen(c) or world.is_flooded(c):
		return -1
	var mask := joined_mask(world, c)
	if canonical_mask(mask) != canonical_mask(STRAIGHT_MASK) or arm_count(mask) != 2:
		return -1
	var h := _hash(c)
	if h % TRAIN_ONE_IN != 0:
		return -1
	var steps := rotation_steps(mask)
	return posmod(steps + (EDGE_COUNT / 2 if (h >> PROP_FLIP_SHIFT) & 1 else 0), EDGE_COUNT)

## The prop on tile `c` as {"model", "steps"}, or {} for none: a car or truck on some
## straight stretches of road, a locomotive and its wagon on some straight track.
static func prop_for(world: WorldData, covered: Dictionary, c: Vector2i) -> Dictionary:
	if covered.has(c) or world.is_frozen(c) or world.is_flooded(c):
		return {}
	var id := world.tile_at(c)
	var mask := joined_mask(world, c)
	if id == "road" and arm_count(mask) == 2 and canonical_mask(mask) == STRAIGHT_MASK:
		var h := _hash(c)
		var flip := EDGE_COUNT / 2 if (h >> PROP_FLIP_SHIFT) & 1 else 0
		var steps := posmod(rotation_steps(mask) + flip, EDGE_COUNT)
		if h % CAR_ONE_IN == 0:
			return {"model": "prop_car", "steps": steps}
		if h % CAR_ONE_IN == 1:
			return {"model": "prop_truck", "steps": steps}
	if id == "railway":
		var facing := train_facing(world, covered, c)
		if facing >= 0:
			return {"model": "prop_train", "steps": facing}
		if arm_count(mask) == 2 and canonical_mask(mask) == STRAIGHT_MASK:
			var axis := rotation_steps(mask)
			for d in [axis, axis + EDGE_COUNT / 2]:
				var n := HexGrid.neighbor(c, d)
				var f := train_facing(world, covered, n)
				if f >= 0 and HexGrid.neighbor(n, posmod(f + EDGE_COUNT / 2, EDGE_COUNT)) == c:
					return {"model": "prop_wagon", "steps": axis}
	return {}
