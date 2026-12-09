## Tests for the per-season sun, sky and terrain grade (C61): the table, the blend, the mobile tier, and the renderer following SeasonManager.
extends GutTest

const MAIN_SCENE := preload("res://scenes/Main.tscn")

func test_every_season_has_a_complete_look() -> void:
	var keys := SeasonLook.look_for("summer").keys()
	for season in SeasonManager.SEASONS:
		var look := SeasonLook.look_for(season)
		for key in keys:
			assert_true(look.has(key), "%s has %s" % [season, key])

func test_only_winter_has_snow_and_only_fall_has_the_autumn_tint() -> void:
	for season in SeasonManager.SEASONS:
		var look := SeasonLook.look_for(season)
		assert_eq(look["snow"] > 0.0, season == "winter", season)
		assert_eq(look["autumn"] > 0.0, season == "fall", season)
		assert_eq(look["spring"] > 0.0, season == "spring", season)

func test_the_sun_is_lower_in_winter_than_in_summer() -> void:
	assert_gt(SeasonLook.look_for("winter")["sun_pitch"], SeasonLook.look_for("summer")["sun_pitch"])

func test_an_unknown_season_gets_the_summer_look() -> void:
	assert_eq(SeasonLook.look_for("monsoon"), SeasonLook.look_for("summer"))

func test_blend_hits_both_ends_and_the_middle() -> void:
	var a := SeasonLook.look_for("summer")
	var b := SeasonLook.look_for("winter")
	assert_eq(SeasonLook.blend(a, b, 0.0)["snow"], 0.0)
	assert_eq(SeasonLook.blend(a, b, 1.0)["snow"], 1.0)
	assert_almost_eq(SeasonLook.blend(a, b, 0.5)["snow"], 0.5, 1e-6)
	var mid: Color = SeasonLook.blend(a, b, 0.5)["sky"]
	assert_almost_eq(mid.r, (a["sky"].r + b["sky"].r) / 2.0, 1e-5)

func test_low_quality_drops_the_shadow_and_full_keeps_it() -> void:
	assert_false(SeasonLook.shadows_at(SeasonLook.Quality.LOW))
	assert_true(SeasonLook.shadows_at(SeasonLook.Quality.FULL))

func test_launch_args_choose_the_quality() -> void:
	assert_eq(SeasonLook.quality_from_args(PackedStringArray(["--lighting=full"])), SeasonLook.Quality.FULL)
	assert_eq(SeasonLook.quality_from_args(PackedStringArray(["--lighting=low"])), SeasonLook.Quality.LOW)
	assert_eq(SeasonLook.quality_from_args(PackedStringArray()), SeasonLook.default_quality())

func test_the_renderer_follows_season_changed() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	add_child_autofree(main)
	await wait_frames(2)
	var rend := _renderer(main)
	assert_not_null(rend)
	get_node("/root/EventBus").season_changed.emit("winter")
	await wait_seconds(SeasonLook.BLEND_SECONDS + 0.3)
	assert_eq(rend.season, "winter")
	assert_eq(rend.terrain_material.get_shader_parameter("snow"), 1.0)
	assert_eq(rend.sun.light_color, SeasonLook.look_for("winter")["sun_color"])
	get_node("/root/EventBus").season_changed.emit("fall")
	await wait_seconds(SeasonLook.BLEND_SECONDS + 0.3)
	assert_eq(rend.terrain_material.get_shader_parameter("snow"), 0.0)
	assert_eq(rend.terrain_material.get_shader_parameter("autumn"), 1.0)

func test_all_terrain_draws_with_the_one_shared_material() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	add_child_autofree(main)
	await wait_frames(2)
	var rend := _renderer(main)
	assert_eq(rend.tiles.material_override, rend.terrain_material)
	assert_not_null(rend.terrain_material.shader)
	for child in rend.get_children():
		if child is MultiMeshInstance3D and String(child.name).begins_with("Model_"):
			assert_eq((child as MultiMeshInstance3D).material_override, rend.terrain_material, child.name)

func test_setting_quality_toggles_the_sun_shadow() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	add_child_autofree(main)
	await wait_frames(2)
	var rend := _renderer(main)
	rend.quality = SeasonLook.Quality.LOW
	assert_false(rend.sun.shadow_enabled)
	rend.quality = SeasonLook.Quality.FULL
	assert_true(rend.sun.shadow_enabled)

func test_a_load_puts_the_renderer_on_the_loaded_season() -> void:
	var main: Main = MAIN_SCENE.instantiate()
	main.renderer_override = WorldView.RENDERER_3D
	add_child_autofree(main)
	await wait_process_frames(2)
	var rend := _renderer(main)
	# Save in winter ...
	main.sim.seasons.restore(2026, "winter", 3)
	var path := "user://c65_season_probe.json"
	assert_eq(main._save_to(path), "")
	# ... then load from a spring game (V22's P01 probe).
	main.sim.seasons.restore(2026, "spring", 3)
	rend.set_season("spring", false)
	assert_eq(rend.season, "spring")
	main._load_from(path)
	await wait_process_frames(3)
	assert_eq(main.sim.seasons.season, "winter")
	assert_eq(rend.season, "winter", "renderer follows the restored clock")
	assert_eq(rend.terrain_material.get_shader_parameter("snow"), 1.0)
	assert_eq(rend.sun.light_color, SeasonLook.look_for("winter")["sun_color"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func _renderer(main: Main) -> WorldRenderer3D:
	return main.get_node("World3D") as WorldRenderer3D
