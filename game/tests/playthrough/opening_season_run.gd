## Scripted opening-season playthrough on a real sub-area map (C51): loads the
## Simulation headlessly, ticks a few in-game months, optionally builds one
## overpass on the first segment, and prints a JSON report of populations,
## deaths, crossings and budget. Not a GUT test (no `_test.gd` suffix).
## Run from game/: godot --headless -s res://tests/playthrough/opening_season_run.gd -- [months] [build|audit] [v020]
## `v020` plays the v0.2.0 hand-built map (tests/fixtures/mechanics_world) for comparison.
extends SceneTree

const SUB_AREA := 7
const SEED := 42
const DEFAULT_MONTHS := 3
const BUILD_TYPE := "overpass"
const V020_WORLD := "res://tests/fixtures/mechanics_world/"

var _deaths: Dictionary = {}
var _crossed: int = 0

func _load_json(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))

func _registries(segments_path: String = "res://data/segments.json") -> Dictionary:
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
	for s in _load_json(segments_path)["segments"]:
		seg[s["id"]] = s
	var mreg: Dictionary = {}
	for m in _load_json("res://data/milestones.json")["milestones"]:
		mreg[m["id"]] = m
	return { "tiles": treg, "species": sreg, "infrastructure": ireg, "segments": seg,
		"biome_groups": _load_json("res://data/biome_groups.json"), "milestones": mreg }

func _populations(sim: Simulation) -> Dictionary:
	var out: Dictionary = {}
	for idx in sim.graph.patches.size():
		for sid: String in sim.population.resident_species(idx):
			out[sid] = int(out.get(sid, 0)) + sim.population.count_of(idx, sid)
	return out

func _alive(sim: Simulation) -> int:
	var n: int = 0
	for a in sim.agents:
		if a["alive"]:
			n += 1
	return n

func _on_died(species_id: String, _tile: Vector2i, cause: String) -> void:
	var k: String = species_id + "/" + cause
	_deaths[k] = int(_deaths.get(k, 0)) + 1

func _on_crossed(_crossing_id: String, _species_id: String) -> void:
	_crossed += 1

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var months: int = int(args[0]) if args.size() > 0 else DEFAULT_MONTHS
	var do_build: bool = args.size() > 1 and args[1] == "build"
	var do_audit: bool = args.size() > 1 and args[1] == "audit"
	var v020: bool = args.size() > 2 and args[2] == "v020"
	var world_dir: String = V020_WORLD if v020 else Simulation.WORLD_DIR
	var regs: Dictionary = _registries(V020_WORLD + "segments.json" if v020 else "res://data/segments.json")
	var sim := Simulation.new()
	var t0: int = Time.get_ticks_msec()
	sim.load_world(SUB_AREA, regs, SEED, world_dir)
	var load_ms: int = Time.get_ticks_msec() - t0
	sim.species.animal_died.connect(_on_died)
	sim.species.animal_crossed.connect(_on_crossed)
	var report: Dictionary = {
		"sub_area": SUB_AREA, "world_dir": world_dir, "tiles": sim.world.tile_count(), "patches": sim.graph.patches.size(),
		"load_ms": load_ms, "agents_at_load": _alive(sim), "budget_at_load": sim.economy.budget,
		"populations_at_load": _populations(sim), "months": [],
	}
	if do_audit:
		report["segments"] = _audit_segments(sim, regs)
	var built: String = ""
	if do_build:
		built = _build_first_segment(sim, regs)
	report["built"] = built
	for m in months:
		var tm: int = Time.get_ticks_msec()
		for _t in Simulation.TICKS_PER_MONTH:
			sim.tick()
		report["months"].append({
			"month": m + 1, "season": sim.seasons.season, "ms": Time.get_ticks_msec() - tm,
			"agents": _alive(sim), "budget": sim.economy.budget,
			"populations": _populations(sim), "deaths": _deaths.duplicate(), "crossed": _crossed,
		})
	print(JSON.stringify(report, "  "))
	sim.free()
	quit()

## Build the cheapest valid overpass over the first segment of this sub-area:
## try each single dangerous tile, then adjacent pairs, as a span.
func _build_first_segment(sim: Simulation, regs: Dictionary) -> String:
	for seg: Dictionary in regs["segments"].values():
		if int(seg["sub_area_id"]) != SUB_AREA:
			continue
		if seg.has("site_span"):
			var span: Array = []
			for p in seg["site_span"]:
				span.append(Vector2i(int(p[0]), int(p[1])))
			if sim.build_crossing(seg["id"], BUILD_TYPE, span):
				return "%s at %s" % [seg["id"], span]
		var tiles: Array = []
		for p in seg["tiles"]:
			tiles.append(Vector2i(int(p[0]), int(p[1])))
		var mid: int = tiles.size() / 2
		var order: Array = []
		for k in tiles.size():
			order.append(tiles[(mid + k) % tiles.size()])
		for c: Vector2i in order:
			if sim.build_crossing(seg["id"], BUILD_TYPE, [c]):
				return "%s at %s" % [seg["id"], c]
		return seg["id"] + " (no valid one-tile span)"
	return "no segment"

## For each segment of this sub-area: the patches a one-tile span at its centre
## would border, their sizes and networks, and the deficit it would close.
func _audit_segments(sim: Simulation, regs: Dictionary) -> Array:
	var out: Array = []
	for seg: Dictionary in regs["segments"].values():
		if int(seg["sub_area_id"]) != SUB_AREA:
			continue
		if not seg.has("site_centre"):
			continue
		var c := Vector2i(int(seg["site_centre"][0]), int(seg["site_centre"][1]))
		var patches: Dictionary = {}
		for nb in sim.world.neighbors_in_bounds(c):
			var p: int = sim.graph.patch_at(nb)
			if p >= 0:
				patches[p] = true
		var rows: Array = []
		for p: int in patches:
			var net: Array = sim.graph.network_of(p)
			var net_tiles: int = 0
			for q: int in net:
				net_tiles += sim.graph.patch_tile_count(q)
			rows.append({ "patch": p, "group": sim.graph.patches[p]["group"],
				"tiles": sim.graph.patch_tile_count(p), "network_tiles": net_tiles })
		out.append({ "id": seg["id"], "centre": str(c), "bordering": rows,
			"deficit": sim.graph.fragmentation_deficit(patches.keys()) })
	return out
