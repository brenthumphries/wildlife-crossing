## Run inside an OLD tag's game/ (git archive <tag> game): build the tutorial crossing, quick-save (V23).
extends SceneTree
# Boot an old build's Main, build the tutorial crossing, quick-save.
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	for i in 30:
		await process_frame
	var seg: String = main.TUTORIAL_SEGMENT
	var sd: Dictionary = main._registries()["segments"][seg]
	var span: Array = InfrastructureManager.dangerous_tiles(main.sim.world, sd)
	if main.sim.get("economy") != null:
		main.sim.economy.budget = 200000
	var ok: bool = main.sim.build_crossing(seg, "overpass", span)
	print("V23GEN built=", ok, " span=", span.size())
	main._quick_save()
	print("V23GEN saved")
	quit()
