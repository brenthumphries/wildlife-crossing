## Tests for Bow Valley on its real map (C51): the derived world file carries the
## highway, railway, river and towns, every derived segment offers a span that
## joins two separate habitat networks, the tutorial segment's span links them
## once built, and the valley's species seed viable populations.
extends GutTest

const SUB_AREA := 7
const SEED := 42
## Species the Bow Valley really holds and the game must seed there.
const BOW_VALLEY_SPECIES: Array[String] = ["grizzly_bear", "elk", "gray_wolf",
	"wolverine", "bighorn_sheep"]
## Generous ceiling on the opening agent pool: the real map's 4000 hexes must not
## turn into an agent count the per-tick loop cannot carry (C51 measured ~700).
const MAX_OPENING_AGENTS := 1500

var _sim: Simulation
var _regs: Dictionary

func _load_json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _registries() -> Dictionary:
	var treg: Dictionary = {}
	for t in _load_json("res://data/tiles.json")["tiles"]:
		treg[t["id"]] = t
	var sreg: Dictionary = {}
	for s in _load_json("res://data/species_stats.json")["species"]:
		sreg[s["id"]] = s
	var ireg: Dictionary = {}
	for c in _load_json("res://data/infrastructure.json")["infrastructure"]:
		ireg[c["crossing_type"]] = c
	var seg: Dictionary = {}
	for s in _load_json("res://data/segments.json")["segments"]:
		seg[s["id"]] = s
	return { "tiles": treg, "species": sreg, "infrastructure": ireg, "segments": seg,
		"biome_groups": _load_json("res://data/biome_groups.json"), "milestones": {} }

func _segments() -> Array:
	var out: Array = []
	for seg: Dictionary in _regs["segments"].values():
		if int(seg["sub_area_id"]) == SUB_AREA:
			out.append(seg)
	return out

func _coords(pairs: Array) -> Array:
	var out: Array = []
	for p in pairs:
		out.append(Vector2i(int(p[0]), int(p[1])))
	return out

func _bordering(sim: Simulation, tiles: Array) -> Array:
	var found: Dictionary = {}
	for c: Vector2i in tiles:
		for nb in HexGrid.neighbors(c):
			var p: int = sim.graph.patch_at(nb)
			if p != -1:
				found[p] = true
	return found.keys()

func before_all() -> void:
	_regs = _registries()
	_sim = Simulation.new()
	_sim.load_world(SUB_AREA, _regs, SEED)

func after_all() -> void:
	_sim.free()

func test_the_real_map_carries_highway_railway_river_and_towns() -> void:
	var counts: Dictionary = {}
	for c: Vector2i in _sim.world.all_coords():
		var t: String = _sim.world.tile_at(c)
		counts[t] = int(counts.get(t, 0)) + 1
	for t in ["road", "railway", "river", "urban", "lake"]:
		assert_gt(int(counts.get(t, 0)), 0, "Bow Valley has %s tiles" % t)
	assert_between(_sim.world.tile_count(), 3600, 4400, "about 4000 hexes")

func test_bow_valley_has_derived_segments_with_their_basis() -> void:
	var segs: Array = _segments()
	assert_gt(segs.size(), 3, "several crossing sites")
	var real := 0
	for seg: Dictionary in segs:
		assert_true(["real", "inferred"].has(seg.get("site_basis", "")),
			str(seg["id"]) + " says whether its site is real or inferred")
		assert_ne(String(seg.get("site_source", "")), "", str(seg["id"]) + " cites a source")
		if seg["site_basis"] == "real":
			real += 1
	assert_gt(real, 0, "at least one site is a real crossing location")

func test_every_segment_span_crosses_and_joins_two_networks() -> void:
	for seg: Dictionary in _segments():
		var span: Array = _coords(seg["site_span"])
		var dangerous: Array = _coords(seg["tiles"])
		for c: Vector2i in span:
			assert_true(dangerous.has(c), str(seg["id"]) + " span tile is in the segment")
			assert_true(_sim.infrastructure.can_place(c, "overpass"),
				str(seg["id"]) + " span tile takes an overpass")
		assert_true(InfrastructureManager.contains_two_sided_core(_sim.world, span, dangerous),
			str(seg["id"]) + " span is a two-sided core (ADR 0016)")
		var patches: Array = _bordering(_sim, span)
		var networks: Dictionary = {}
		for p: int in patches:
			networks[_sim.graph.network_of(p).min()] = true
		assert_gt(networks.size(), 1, str(seg["id"]) + " span borders two separate networks")

func test_the_tutorial_segment_exists_on_the_real_map() -> void:
	var consts: Dictionary = load("res://scripts/main.gd").get_script_constant_map()
	assert_true(_regs["segments"].has(consts["TUTORIAL_SEGMENT"]), "tutorial segment is in segments.json")
	assert_eq(int(_regs["segments"][consts["TUTORIAL_SEGMENT"]]["sub_area_id"]), SUB_AREA,
		"tutorial segment belongs to Bow Valley")

func test_bow_valley_species_seed_viable_populations() -> void:
	for sid in BOW_VALLEY_SPECIES:
		var total := 0
		var viable := false
		for idx in _sim.graph.patches.size():
			var n: int = _sim.population.count_of(idx, sid)
			total += n
			if n > 0:
				var net: Array = _sim.graph.network_of(idx)
				var sp: Dictionary = _regs["species"][sid]
				if _sim.graph.habitat_tile_count(net, sp) >= int(sp["min_viable_patch_size"]):
					viable = true
		assert_gt(total, 0, sid + " is seeded in Bow Valley")
		assert_true(viable, sid + " has at least one viable network")

func test_the_opening_agent_pool_stays_bounded() -> void:
	var alive := 0
	for a in _sim.agents:
		if a["alive"]:
			alive += 1
	assert_gt(alive, 0, "agents are seeded")
	assert_lt(alive, MAX_OPENING_AGENTS, "opening agent pool stays within what a tick can carry")

func test_building_the_tutorial_span_links_its_two_sides() -> void:
	var sim := Simulation.new()
	sim.load_world(SUB_AREA, _regs, SEED)
	var seg_id: String = load("res://scripts/main.gd").get_script_constant_map()["TUTORIAL_SEGMENT"]
	var span: Array = _coords(_regs["segments"][seg_id]["site_span"])
	var sides: Array = _bordering(sim, span)
	var budget_before: int = sim.economy.budget
	assert_true(sim.build_crossing(seg_id, "overpass", span), "the tutorial span builds")
	assert_eq(sim.economy.budget, budget_before - sim.crossing_cost("overpass", span), "and is charged")
	for p: int in sides:
		assert_true(sim.graph.network_of(sides[0]).has(p), "both sides now share one network")
	sim.free()
