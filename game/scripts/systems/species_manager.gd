## Rendered animal agents: the bounded, representative pool that enacts the
## journeys the player watches (ADR 0009), with per-step hazard mortality
## (simulation-design §4) and season-independent goal selection (ADR 0010).
## Authoritative demographics live in PopulationModel; rendered deaths are
## observable, not demographic — they never mutate `count`.
##
## Stochastic decisions draw from a single injected seeded RNG (simulation-design
## §7). Emits local signals; the simulation coordinator relays them to EventBus.
class_name SpeciesManager
extends RefCounted

signal animal_crossed(crossing_id: String, species_id: String)
signal animal_died(species_id: String, tile: Vector2i, cause: String)

var _world: WorldData
var _graph: ConnectivityGraph
var _habitat: HabitatManager
var _species: Dictionary
var _env: EnvConfig
var _rng: RandomNumberGenerator
## Goal-selection cache: species id -> habitat patch indices, for one graph generation.
var _habitat_patches_generation: int = -1
var _habitat_patches_cache: Dictionary = {}
var _coverage: Dictionary = {}

## The season goal selection runs in; the simulation keeps it current. A species
## in one of its migration seasons reaches further for a goal (Q9, C38).
var season: String = SeasonManager.SPRING

func setup(world: WorldData, graph: ConnectivityGraph, habitat: HabitatManager, species_registry: Dictionary, env_config: EnvConfig, rng: RandomNumberGenerator) -> void:
	_world = world
	_graph = graph
	_habitat = habitat
	_species = species_registry
	_env = env_config
	_rng = rng

## Refresh the covered-tile set after a crossing completes.
func set_coverage(cov: Dictionary) -> void:
	_coverage = cov

## Emit the traversal/death signals (called by the per-tick coordinator, which
## drives single-hex agent steps rather than whole-path walks).
func report_crossed(crossing_id: String, species_id: String) -> void:
	animal_crossed.emit(crossing_id, species_id)

func report_died(species_id: String, tile: Vector2i, cause: String) -> void:
	animal_died.emit(species_id, tile, cause)

## How many agents to render for a patch holding `count` animals (ADR 0009):
## ceil(count / AGENT_REPRESENTATION), capped, zero when empty.
func rendered_agents(count: int) -> int:
	if count <= 0:
		return 0
	var n: int = int(ceil(float(count) / float(SimulationConstants.AGENT_REPRESENTATION)))
	return clampi(n, 0, SimulationConstants.MAX_AGENTS_PER_VISIBLE_PATCH)

# --- mortality (simulation-design §4) --------------------------------------

## Per-step death probability for entering `coord`: 0 if covered or not a hazard
## this season. A frozen river is safe; a flooded bank takes the river's rate
## (ADR 0022).
func mortality_chance(coord: Vector2i) -> float:
	if _coverage.has(coord):
		return 0.0
	if not _world.is_effective_hazard(coord):
		return 0.0
	return _env.mortality_for(_world.hazard_tile_at(coord))

## Roll the seeded RNG against the tile's mortality chance.
func rolls_death(coord: Vector2i) -> bool:
	var p: float = mortality_chance(coord)
	if p <= 0.0:
		return false
	return _rng.randf() < p

## Walk an agent along `path`: emit `animal_crossed` once per covered run it
## completes, and `animal_died` on the first fatal hazard (stopping there).
## Returns true if it reached the end alive.
func walk(species_id: String, path: Array, crossing_id: String) -> bool:
	var in_crossing := false
	for i in range(1, path.size()):
		var coord: Vector2i = path[i]
		if _coverage.has(coord):
			in_crossing = true
			continue
		if in_crossing:
			animal_crossed.emit(crossing_id, species_id)
			in_crossing = false
		if _world.is_effective_hazard(coord) and rolls_death(coord):
			animal_died.emit(species_id, coord, _world.hazard_tile_at(coord))
			return false
	if in_crossing:
		animal_crossed.emit(crossing_id, species_id)
	return true

# --- goal selection (ADR 0010) ---------------------------------------------

## Forage/wander goal for an idle agent at `from`. Goal choice itself is
## season-independent (ADR 0010); only the reach widens in migration seasons.
func select_goal(from: Vector2i, species_id: String) -> Vector2i:
	var sp: Dictionary = _species[species_id]
	var reach: int = goal_reach(sp)
	if _rng.randf() < SimulationConstants.WANDERLUST_PROB:
		var goal: Vector2i = _weighted_patch_goal(from, sp, reach)
		if goal != from:
			return goal
	return _forage_goal(from)

## Goal-distance willingness in tiles: `range_tiles` scaled by the motivation
## multiplier, and by MIGRATION_MOTIVATION_MULT while `season` is one of the
## species' migration seasons.
func goal_reach(sp: Dictionary) -> int:
	var mult: float = SimulationConstants.MOTIVATION_DISTANCE_MULT
	var migrating: Array = SimulationConstants.MIGRATION_SEASONS.get(String(sp.get("seasonal_pattern", "")), [])
	if migrating.has(season):
		mult *= SimulationConstants.MIGRATION_MOTIVATION_MULT
	return int(round(float(sp.get("range_tiles", 0)) * mult))

func _weighted_patch_goal(from: Vector2i, sp: Dictionary, reach: int) -> Vector2i:
	var from_patch: int = _graph.patch_at(from)
	var candidates: Array = []
	var total: float = 0.0
	for i: int in _habitat_patches(sp):
		if i == from_patch:
			continue
		var rep: Vector2i = _graph.patches[i]["tiles"][0]
		var d: int = HexGrid.distance(from, rep)
		if d > reach:
			continue
		var w: float = (_habitat.quality(i) + SimulationConstants.GOAL_QUALITY_FLOOR) / (1.0 + d)
		candidates.append({ "tile": rep, "weight": w })
		total += w
	if candidates.is_empty() or total <= 0.0:
		return from
	var pick: float = _rng.randf() * total
	var acc: float = 0.0
	for c in candidates:
		acc += c["weight"]
		if pick <= acc:
			return c["tile"]
	return candidates[-1]["tile"]

## Indices (ascending) of the patches whose biome is in the species' habitat,
## cached per graph generation: patches and biomes are fixed between builds.
func _habitat_patches(sp: Dictionary) -> Array:
	if _habitat_patches_generation != _graph.generation:
		_habitat_patches_generation = _graph.generation
		_habitat_patches_cache.clear()
	var sid: String = String(sp.get("id", ""))
	if not _habitat_patches_cache.has(sid):
		var habitat: Dictionary = _graph.resolve_habitat_biomes(sp)
		var out: Array = []
		for i in _graph.patches.size():
			if habitat.has(_habitat.patch_biome(i)):
				out.append(i)
		_habitat_patches_cache[sid] = out
	return _habitat_patches_cache[sid]

func _forage_goal(from: Vector2i) -> Vector2i:
	var options: Array = []
	for c in _world.coords_within(from, SimulationConstants.FORAGE_RADIUS_TILES):
		if _world.is_walkable(c):
			options.append(c)
	if options.is_empty():
		return from
	return options[_rng.randi() % options.size()]
