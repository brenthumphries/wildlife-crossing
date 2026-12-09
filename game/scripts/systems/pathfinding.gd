## A* routing over the hex movement graph (simulation-design §2). One node per
## tile, edges to the six neighbours; edge eligibility and cost depend on tile
## danger flags and crossing coverage. Stateless and scene-free — operates on a
## WorldData grid so it unit-tests in isolation.
##
## `opts` keys (all optional):
##   covered            Dictionary<Vector2i, bool> — tiles under a completed
##                      crossing chain: traversable and zero-mortality.
##   crossing_pref_mult float  — cost multiplier on covered tiles for a species
##                      that prefers this crossing type (< 1.0). Default 1.0.
##   hazard_mult        float  — cost multiplier on uncovered hazards.
##                      Default SimulationConstants.HAZARD_AVOIDANCE_MULT.
class_name Pathfinding
extends RefCounted

const BASE_COST := 1.0

## Lowest-cost path from `start` to `goal` as an Array[Vector2i] inclusive of
## both ends, or [] if no route exists (e.g. a barrier with no crossing).
static func find_path(world: WorldData, start: Vector2i, goal: Vector2i, opts: Dictionary = {}) -> Array:
	if not world.has_tile(start) or not world.has_tile(goal):
		return []
	# Open set as a binary min-heap keyed by (f, seq). `seq` is the order a tile
	# joined the open set, so ties resolve to the earliest-added tile, exactly as
	# the linear scan this replaced did (C51: the real 4000-hex map made that
	# scan the simulation's hot spot). A tile whose f improves while open keeps
	# its seq; the stale heap entry is skipped when popped.
	var heap: Array = []
	var open_seq: Dictionary = {}     # Vector2i -> seq while the tile is open
	var next_seq: int = 0
	var came_from: Dictionary = {}
	var g_score: Dictionary = { start: 0.0 }
	var f_score: Dictionary = { start: float(HexGrid.distance(start, goal)) }
	_heap_push(heap, [f_score[start], next_seq, start])
	open_seq[start] = next_seq
	next_seq += 1
	while not heap.is_empty():
		var top: Array = _heap_pop(heap)
		var current: Vector2i = top[2]
		if not open_seq.has(current) or int(open_seq[current]) != int(top[1]) \
				or float(f_score[current]) != float(top[0]):
			continue                    # stale entry: closed, or its f improved since
		if current == goal:
			return _reconstruct(came_from, current)
		open_seq.erase(current)
		for nb in world.neighbors_in_bounds(current):
			var step := _edge_cost(world, nb, opts)
			if step == INF:
				continue
			var tentative: float = float(g_score[current]) + step
			if not g_score.has(nb) or tentative < float(g_score[nb]):
				came_from[nb] = current
				g_score[nb] = tentative
				f_score[nb] = tentative + float(HexGrid.distance(nb, goal))
				if not open_seq.has(nb):
					open_seq[nb] = next_seq
					next_seq += 1
				_heap_push(heap, [f_score[nb], open_seq[nb], nb])
	return []

# --- binary min-heap of [f, seq, tile] -------------------------------------

static func _heap_less(a: Array, b: Array) -> bool:
	if float(a[0]) != float(b[0]):
		return float(a[0]) < float(b[0])
	return int(a[1]) < int(b[1])

static func _heap_push(heap: Array, item: Array) -> void:
	heap.append(item)
	var i: int = heap.size() - 1
	while i > 0:
		var parent: int = (i - 1) >> 1
		if not _heap_less(heap[i], heap[parent]):
			break
		var tmp: Array = heap[i]
		heap[i] = heap[parent]
		heap[parent] = tmp
		i = parent

static func _heap_pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty():
		return top
	heap[0] = last
	var i: int = 0
	var n: int = heap.size()
	while true:
		var l: int = 2 * i + 1
		var r: int = l + 1
		var m: int = i
		if l < n and _heap_less(heap[l], heap[m]):
			m = l
		if r < n and _heap_less(heap[r], heap[m]):
			m = r
		if m == i:
			break
		var tmp: Array = heap[i]
		heap[i] = heap[m]
		heap[m] = tmp
		i = m
	return top

## Cost to enter tile `b`; INF when the edge does not exist (uncovered barrier).
static func _edge_cost(world: WorldData, b: Vector2i, opts: Dictionary) -> float:
	var covered: Dictionary = opts.get("covered", {})
	if covered.has(b):
		return BASE_COST * float(opts.get("crossing_pref_mult", 1.0))
	if world.is_impassable(b):
		return INF
	if world.is_effective_hazard(b):
		return BASE_COST * float(opts.get("hazard_mult", SimulationConstants.HAZARD_AVOIDANCE_MULT))
	return BASE_COST

## True when the path steps onto any uncovered hazardous tile — i.e. it is not a
## zero-mortality route. Mortality probability itself is rolled by species_manager.
## Both this and the edge cost read this season's effective hazard (ADR 0022).
static func path_crosses_hazard(world: WorldData, path: Array, opts: Dictionary = {}) -> bool:
	var covered: Dictionary = opts.get("covered", {})
	for c in path:
		if not covered.has(c) and world.is_effective_hazard(c):
			return true
	return false

static func _reconstruct(came_from: Dictionary, current: Vector2i) -> Array:
	var path: Array = [current]
	while came_from.has(current):
		current = came_from[current]
		path.append(current)
	path.reverse()
	return path
