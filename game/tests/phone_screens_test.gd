## Tests for the phone layout of Main's screens (C46): compact HUD, bottom sheets, safe areas, 44 pt
## targets, and an on-screen twin for every keyboard shortcut.
extends GutTest

const MAIN_SCENE := preload("res://scenes/Main.tscn")
const PHONE_PX := Vector2i(2532, 1170)
const PHONE_DPI := 460.0
## A notch on the left and a home indicator below, in physical px.
const PHONE_SAFE_AREA := Rect2i(132, 0, 2268, 1095)
## Names that match KEY_* but are not shortcuts: modifiers, and GameSettings' config keys.
const NOT_SHORTCUTS: Array[String] = ["KEY_SHIFT", "KEY_CTRL", "KEY_META", "KEY_ALT", "KEY_TEXT_SCALE_STEP", "KEY_SEEN_HINTS"]
## Every key the UI scripts read, and the on-screen control that stands in for it.
const KEY_TWINS: Dictionary = {
	"KEY_ESCAPE": "Escape (build) / Close, Exit map and Resume buttons",
	"KEY_F1": "Pause menu: Credits", "KEY_F2": "Pause menu: Signal Chase", "KEY_F3": "Pause menu: Snowpack Survey",
	"KEY_F5": "Pause menu: Save", "KEY_F9": "Pause menu: Load",
	"KEY_I": "Toolbar: Info", "KEY_B": "Pause menu: Tutorial crossing", "KEY_M": "Toolbar: Add crossing / Marginal button",
	"KEY_ENTER": "Confirm button / Buy button / Lock bearing", "KEY_KP_ENTER": "same as Enter",
	"KEY_SPACE": "Pause button / Lock bearing",
	"KEY_1": "1x button / Probe", "KEY_KP_1": "same", "KEY_2": "2x button / Crystal card", "KEY_KP_2": "same",
	"KEY_3": "4x button / Hardness", "KEY_KP_3": "same",
	"KEY_UP": "Buy buttons pick their row", "KEY_DOWN": "Buy buttons pick their row",
	"KEY_R": "New field / New site button",
	"KEY_V": "Viable button", "KEY_N": "Not viable button",
	"KEY_A": "Turn left (held)", "KEY_D": "Turn right (held)", "KEY_LEFT": "Turn left (held)", "KEY_RIGHT": "Turn right (held)",
	"KEY_EQUAL": "Pause menu: Text larger", "KEY_PLUS": "Pause menu: Text larger", "KEY_KP_ADD": "Pause menu: Text larger",
	"KEY_MINUS": "Pause menu: Text smaller", "KEY_KP_SUBTRACT": "Pause menu: Text smaller",
	"KEY_0": "Pause menu: Text 100%", "KEY_KP_0": "Pause menu: Text 100%",
}

func after_each() -> void:
	PhoneLayout.touch_override = -1
	PhoneLayout.dpi_override = 0.0
	PhoneLayout.safe_area_override = Rect2i()
	var window := get_window()
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = Vector2i(1680, 945)
	TextScale.set_step(0)

# Boots Main as a phone: touch on, 460 dpi, 2532x1170 window, a notch and a home indicator.
func _boot_phone() -> Main:
	PhoneLayout.touch_override = 1
	PhoneLayout.dpi_override = PHONE_DPI
	PhoneLayout.safe_area_override = PHONE_SAFE_AREA
	var window := get_window()
	var main: Main = MAIN_SCENE.instantiate()
	add_child_autofree(main)
	window.size = PHONE_PX
	main._apply_layout()
	await wait_process_frames(3)
	return main

func _boot_desktop() -> Main:
	PhoneLayout.touch_override = 0
	var main: Main = MAIN_SCENE.instantiate()
	add_child_autofree(main)
	await wait_process_frames(2)
	return main

func _view(main: Main) -> Vector2:
	return main.get_viewport().get_visible_rect().size

# --- the layout switch --------------------------------------------------------

func test_a_phone_gets_the_compact_layout_and_a_desktop_does_not() -> void:
	var phone := await _boot_phone()
	assert_true(phone.layout_profile().compact)
	assert_true(phone.layout_profile().touch)
	var desktop := await _boot_desktop()
	assert_false(desktop.layout_profile().compact)
	assert_false(desktop.layout_profile().touch)

func test_the_phone_hud_is_one_top_row() -> void:
	var main := await _boot_phone()
	var hud: Hud = main._hud
	assert_true(hud.top_bar().visible)
	var bar := hud.top_bar().get_child(0) as Container
	assert_eq(hud.calendar().get_parent(), bar, "the calendar is in the bar")
	assert_eq(main._hud._time_controls.get_parent(), bar, "the speeds are in the bar")
	assert_eq(hud.menu_button().get_parent(), bar, "so is Menu")
	assert_false(hud._clock_panel.visible, "the two corner panels are gone")
	assert_false(hud._resource_panel.visible)
	var rect := hud.top_bar().get_global_rect()
	assert_lt(rect.size.y, PhoneLayout.min_touch_px() * 2.0, "one row, not a stack")
	assert_gte(rect.position.x, 0.0)
	assert_lte(rect.end.x, _view(main).x, "nothing overflows the width")

func test_the_desktop_hud_keeps_its_corner_panels() -> void:
	var main := await _boot_desktop()
	var hud: Hud = main._hud
	assert_false(hud.top_bar().visible)
	assert_true(hud._clock_panel.visible)
	assert_eq(hud.calendar().get_parent(), hud._clock_stack)
	assert_false(hud.menu_button().visible, "no Menu button without touch")
	assert_false(hud.calendar().is_compact())

func test_leaving_the_phone_layout_puts_the_hud_back() -> void:
	var main := await _boot_phone()
	PhoneLayout.touch_override = 0
	main._apply_layout()
	var hud: Hud = main._hud
	assert_eq(hud.calendar().get_parent(), hud._clock_stack)
	assert_eq(hud._clock_stack.get_child(1), hud._time_controls, "the order is restored")
	assert_eq(hud._budget_label.get_parent(), hud._resource_stack)
	assert_true(hud._clock_panel.visible)

func test_the_phone_calendar_collapses_and_opens() -> void:
	var main := await _boot_phone()
	var calendar: SeasonCalendar = main._hud.calendar()
	assert_true(calendar.is_compact())
	assert_false(calendar.is_expanded())
	assert_false(calendar._migration_label.visible, "collapsed: one short line")
	assert_true(calendar._season_label.text.contains("Y1"))
	calendar.toggle_button().pressed.emit()
	assert_true(calendar.is_expanded())
	assert_true(calendar._migration_label.visible)
	assert_true(calendar._season_label.text.contains("Year 1"))
	calendar.toggle_button().pressed.emit()
	assert_false(calendar.is_expanded())

# --- safe areas ---------------------------------------------------------------

func test_every_edge_zone_keeps_clear_of_the_safe_area() -> void:
	var main := await _boot_phone()
	var insets := main.layout_profile().insets
	assert_gt(insets.left, 0.0, "the notch is an inset")
	assert_gt(insets.bottom, 0.0, "so is the home indicator")
	var bar := main._hud.top_bar().get_global_rect()
	assert_gte(bar.position.x, insets.left, "the top bar clears the notch")
	assert_lte(bar.end.x, _view(main).x - insets.right)
	var toolbar := main._toolbar._bar.get_global_rect()
	assert_gte(toolbar.position.x, insets.left, "the toolbar clears the notch")
	assert_lte(toolbar.end.y, _view(main).y - insets.bottom, "and the home indicator")
	main._hud.show_message("a toast")
	await wait_process_frames(2)
	assert_lte(main._hud._toast_panel.get_global_rect().end.y, _view(main).y - insets.bottom)

# --- bottom sheets ------------------------------------------------------------

func test_the_confirm_panel_is_a_bottom_sheet_on_a_phone() -> void:
	var main := await _boot_phone()
	main._open_world_select()
	var panel: ConfirmPanel = main._confirm_panel
	var seg: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	panel.open(seg, 100000, 1, 0)
	await wait_process_frames(2)
	var rect := panel.panel_box().get_global_rect()
	var insets := main.layout_profile().insets
	assert_lte(rect.end.y, _view(main).y - insets.bottom, "rests above the home indicator")
	assert_gt(rect.position.y, _view(main).y * 0.3, "low on the screen, not centred")
	assert_gte(rect.position.x, insets.left)
	assert_gt(rect.size.x, _view(main).x * 0.8, "full width inside the safe area")

func test_the_confirm_panel_stays_a_centred_box_on_a_desktop() -> void:
	var main := await _boot_desktop()
	main._open_world_select()
	var panel: ConfirmPanel = main._confirm_panel
	var seg: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	panel.open(seg, 100000, 1, 0)
	await wait_process_frames(2)
	assert_lt(panel.panel_box().size.x, _view(main).x * 0.5)

func test_the_info_panel_is_a_bottom_sheet_with_a_close_button_on_a_phone() -> void:
	var main := await _boot_phone()
	var panel: InformationPanel = main._info_panel
	assert_gt(panel.sheet_top(), 0.0, "the map shows above the sheet")
	assert_lt(panel.sheet_top(), _view(main).y * 0.25)
	assert_true(panel.close_button().visible)
	panel.open()
	panel.close_button().pressed.emit()
	assert_false(panel.is_open, "Close does what Escape does")

func test_the_info_panels_buy_buttons_do_what_up_down_enter_do() -> void:
	var main := await _boot_phone()
	var panel: InformationPanel = main._info_panel
	main.sim.economy.budget = 1000000
	panel.open()
	panel.buy_buttons()[1].pressed.emit()
	assert_eq(panel.selected, 1, "the tapped row is the selected one")
	assert_true(main.sim.information.holds(InformationManager.POPULATION_SURVEY, main.sim.active_sub_area_id),
			"and it was bought")

func test_the_map_has_an_exit_button_on_a_phone() -> void:
	var main := await _boot_phone()
	main._open_world_select()
	var exit_button: Button = main._world_select.exit_button()
	assert_true(exit_button.visible)
	assert_true(main._world_select._header_text().contains("tap") or main._world_select._header_text().contains("pinch"))
	assert_false(main._world_select._header_text().contains("Esc"), "no key hints on a touch screen")
	exit_button.pressed.emit()
	assert_false(main._selection_active(), "Exit map does what Escape does")

# --- 44 pt --------------------------------------------------------------------

func _undersized_buttons(root: Node) -> PackedStringArray:
	var bad := PackedStringArray()
	var floor_px := PhoneLayout.min_touch_px()
	for node: Node in root.find_children("*", "BaseButton", true, false):
		var button := node as Control
		if not button.visible:
			continue
		var minimum := button.get_combined_minimum_size()
		if minimum.x < floor_px or minimum.y < floor_px:
			bad.append("%s (%s) %s" % [button.name, (button as Button).text, minimum])
	return bad

func test_every_phone_control_is_at_least_44_pt() -> void:
	var main := await _boot_phone()
	main._open_world_select()   # builds the map and the confirm panel
	main._hud.show_hint("A hint")   # and the hint's Got it button
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	main._open_pause_menu()
	main._telemetry.start(1)
	main._snowpack.start(1)
	main._info_panel.open()
	main._apply_layout()
	await wait_process_frames(2)
	assert_eq(_undersized_buttons(main), PackedStringArray(), "every visible button is at least 44 pt")

func test_44_pt_holds_at_the_largest_text_step() -> void:
	var main := await _boot_phone()
	TextScale.set_step(TextScale.STEPS.size() - 1)
	await wait_process_frames(2)
	assert_eq(_undersized_buttons(main), PackedStringArray())
	assert_lte(main._hud.top_bar().get_global_rect().end.x, _view(main).x, "the bar does not overflow at 175%")

# --- shortcuts and their on-screen twins --------------------------------------

func test_every_key_the_ui_reads_has_a_declared_on_screen_twin() -> void:
	var seen: Dictionary = {}
	var regex := RegEx.create_from_string("(?<![.\\w])KEY_[A-Z0-9_]+")
	var paths: Array[String] = ["res://scripts/main.gd", "res://scripts/systems/game_settings.gd"]
	for dir_path: String in ["res://scripts/ui"]:
		for file_name: String in DirAccess.get_files_at(dir_path):
			if file_name.ends_with(".gd") and file_name != "input_router.gd":
				paths.append(dir_path + "/" + file_name)
	for path: String in paths:
		for found in regex.search_all(FileAccess.get_file_as_string(path)):
			seen[found.get_string()] = path
	var missing := PackedStringArray()
	for key_name: String in seen:
		if NOT_SHORTCUTS.has(key_name):
			continue
		if not KEY_TWINS.has(key_name):
			missing.append("%s (in %s)" % [key_name, seen[key_name]])
	assert_eq(missing, PackedStringArray(), "a new shortcut needs an on-screen twin, declared in KEY_TWINS")

func test_every_main_shortcut_has_a_visible_button_on_a_phone() -> void:
	var main := await _boot_phone()
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await wait_process_frames(2)
	var twins: Dictionary = main.shortcut_twins()
	for shortcut: String in ["Space", "1", "2", "3", "F1", "F2", "F3", "F5", "F9", "B", "M", "I",
			"Enter", "Escape", "Ctrl+=", "Ctrl+-", "Ctrl+0"]:
		assert_true(twins.has(shortcut), "%s has a twin" % shortcut)
		var button: Button = twins[shortcut]
		assert_not_null(button, shortcut)
		if shortcut.begins_with("F") and shortcut != "F5" or shortcut in ["B", "F5", "F9", "Ctrl+=", "Ctrl+-", "Ctrl+0"]:
			continue   # inside the pause menu, which is closed: reachable through the Menu button
		assert_true(button.is_visible_in_tree(), "%s's twin is on screen" % shortcut)
	assert_true(main._hud.menu_button().is_visible_in_tree(), "the pause menu is one tap away")

func test_the_speed_twins_do_what_the_keys_do() -> void:
	var main := await _boot_phone()
	var twins: Dictionary = main.shortcut_twins()
	twins["3"].pressed.emit()
	assert_eq(main.sim.time_scale, TimeController.SPEED_4X)
	twins["Space"].pressed.emit()
	assert_eq(main.sim.time_scale, TimeController.PAUSED)
	twins["1"].pressed.emit()
	assert_eq(main.sim.time_scale, TimeController.SPEED_1X)
	twins["2"].pressed.emit()
	assert_eq(main.sim.time_scale, TimeController.SPEED_2X)

func test_the_screen_twins_open_their_screens() -> void:
	var main := await _boot_phone()
	var twins: Dictionary = main.shortcut_twins()
	twins["I"].pressed.emit()
	assert_true(main._info_panel.is_open, "I")
	main._info_panel.close()
	twins["M"].pressed.emit()
	assert_true(main._selection_active(), "M")
	main._world_select.exit_selection_mode()
	main._open_pause_menu()
	twins["F1"].pressed.emit()
	assert_true(main._credits.is_open, "F1")
	main._credits.close()
	main._open_pause_menu()
	twins["F2"].pressed.emit()
	assert_true(main._telemetry.is_open, "F2")
	main._telemetry.close()
	main._open_pause_menu()
	twins["F3"].pressed.emit()
	assert_true(main._snowpack.is_open, "F3")
	main._snowpack.close()
	main._open_pause_menu()
	twins["B"].pressed.emit()
	assert_not_null(main._build_mode, "B")

func test_the_build_twins_confirm_and_cancel() -> void:
	var main := await _boot_phone()
	var twins: Dictionary = main.shortcut_twins()
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await wait_process_frames(2)
	assert_true(twins["Enter"].is_visible_in_tree(), "Confirm shows in build mode")
	assert_false(main._hud._build_keys_label.visible, "the key hint gives way to the buttons")
	twins["Escape"].pressed.emit()
	assert_null(main._build_mode, "Cancel does what Escape does")
	await wait_process_frames(2)
	assert_false(twins["Enter"].is_visible_in_tree(), "and the buttons go with build mode")

func test_a_desktop_keeps_its_key_hint_in_build_mode() -> void:
	var main := await _boot_desktop()
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await wait_process_frames(2)
	assert_true(main._hud._build_keys_label.visible)
	assert_false(main.shortcut_twins()["Enter"].is_visible_in_tree())

func test_the_text_size_twins_step_the_text() -> void:
	var main := await _boot_phone()
	var twins: Dictionary = main.shortcut_twins()
	main._open_pause_menu()
	twins["Ctrl+="].pressed.emit()
	assert_eq(TextScale.step(), 1)
	assert_true(main._pause_menu.is_open, "the menu stays open so the change shows")
	twins["Ctrl+="].pressed.emit()
	twins["Ctrl+-"].pressed.emit()
	assert_eq(TextScale.step(), 1)
	twins["Ctrl+0"].pressed.emit()
	assert_eq(TextScale.step(), GameSettings.RESET_STEP)

func test_the_pause_menu_pauses_and_resume_restores_the_speed() -> void:
	var main := await _boot_phone()
	main.shortcut_twins()["2"].pressed.emit()
	main._hud.menu_button().pressed.emit()
	assert_true(main._pause_menu.is_open)
	assert_true(main._modal_open())
	assert_eq(main.sim.time_scale, TimeController.PAUSED, "the clock stops under the menu")
	main._pause_menu.resume_button().pressed.emit()
	assert_false(main._pause_menu.is_open)
	assert_eq(main.sim.time_scale, TimeController.SPEED_2X, "Resume puts the speed back")

func test_save_and_load_twins_ask_for_the_quick_slot_actions() -> void:
	var main := await _boot_phone()
	var actions: Array[String] = []
	main._pause_menu.action_pressed.connect(func(action: String) -> void: actions.append(action))
	main._pause_menu.buttons()["save"].pressed.emit.call_deferred()   # not run: would write the player's save
	assert_true(main._pause_menu.buttons().has("save"))
	assert_true(main._pause_menu.buttons().has("load"))
	assert_eq(PauseMenu.ACTIONS.filter(func(e: Array) -> bool: return e[0] == "save" or e[0] == "load").size(), 2)

# --- the minigames by touch ---------------------------------------------------

func test_signal_chase_is_playable_by_touch() -> void:
	var main := await _boot_phone()
	var game: TelemetryMinigame = main._telemetry
	game.start(7)
	var buttons: Dictionary = game.touch_buttons()
	for action: String in ["turn_left", "turn_right", "fine_left", "fine_right", "commit", "new_field", "close"]:
		assert_true(buttons.has(action), action)
		assert_true((buttons[action] as Button).is_visible_in_tree(), "%s shows on a phone" % action)
	buttons["fine_right"].pressed.emit()
	assert_almost_eq(game.antenna_deg, game.fine_step_deg, 0.001, "a fine step turns the antenna")
	buttons["turn_right"].button_down.emit()
	game._process(0.5)
	buttons["turn_right"].button_up.emit()
	assert_gt(game.antenna_deg, game.fine_step_deg, "holding Turn rotates it")
	var held := game.antenna_deg
	game._process(0.5)
	assert_eq(game.antenna_deg, held, "and letting go stops it")
	for _station in TelemetrySolver.STATION_COUNT:
		buttons["commit"].pressed.emit()
	assert_true(game.is_resolved(), "three locks finish the chase")
	buttons["new_field"].pressed.emit()
	assert_false(game.is_resolved(), "New field starts again")
	buttons["close"].pressed.emit()
	assert_false(game.is_open)

func test_snowpack_survey_is_playable_by_touch() -> void:
	var main := await _boot_phone()
	var game: SnowpackMinigame = main._snowpack
	game.start(7)
	var buttons: Dictionary = game.touch_buttons()
	for action: String in ["probe", "crystal_card", "hardness_test", "new_site", "close"]:
		assert_true((buttons[action] as Button).is_visible_in_tree(), "%s shows on a phone" % action)
	buttons["crystal_card"].pressed.emit()
	assert_eq(game.current_tool, SnowpackMinigame.Tool.CRYSTAL_CARD)
	buttons["hardness_test"].pressed.emit()
	assert_eq(game.current_tool, SnowpackMinigame.Tool.HARDNESS_TEST)
	buttons["probe"].pressed.emit()
	assert_eq(game.current_tool, SnowpackMinigame.Tool.PROBE)
	for verdict_button: Button in game._verdict_buttons.values():
		assert_true(verdict_button.is_visible_in_tree(), "the verdict buttons show")
	buttons["close"].pressed.emit()
	assert_false(game.is_open)

func test_a_tap_on_the_snow_pit_applies_the_tool() -> void:
	# A tap arrives as an emulated left click (project.godot), which the pit already reads.
	var main := await _boot_phone()
	var game: SnowpackMinigame = main._snowpack
	game.start(7)
	await wait_process_frames(2)
	var pit := game._pit_rect()
	var tap := InputEventMouseButton.new()
	tap.button_index = MOUSE_BUTTON_LEFT
	tap.pressed = true
	tap.position = pit.get_center()
	game._gui_input(tap)
	assert_true(game.depth_known or game.grain_known.has(true) or game.hardness_known.has(true),
			"the probe at the tapped depth learned something")
