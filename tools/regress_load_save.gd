## Load an old save (--save=<path>) into this build's Main and print what came back (V23).
extends SceneTree
# Load an old save into the release candidate's Main and check the world came back.
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--save="):
			path = a.substr(7)
	var main: Main = load("res://scenes/Main.tscn").instantiate()
	root.add_child(main)
	for i in 20:
		await process_frame
	var gs := root.get_node("GameState")
	main._load_from(path)
	for i in 120:
		await process_frame
	print("V23LOAD gs.crossings=", gs.crossings.size(), " infra_crossings=", main.sim.infrastructure.save_state().size() if main.sim.infrastructure.has_method("save_state") else "n/a")
	var cross: Array = main.sim.save_state()["crossings"]
	print("V23LOAD path=", path.get_file(), " crossings=", cross.size(), " budget=", main.sim.economy.budget,
		" sub_area=", main.sim.active_sub_area_id, " year=", gs.year, " season=", gs.season, " day=", gs.day_of_season,
		" view=", main._view.get_class() if main._view != null else "none")
	main._save_to("user://v23-resave.json")
	print("V23LOAD resave_ok=", FileAccess.file_exists("user://v23-resave.json"))
	quit()
