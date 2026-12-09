## Screenshot the phone and tablet layouts (C46): boots Main as a device (window size, DPI, notch
## and home indicator forced), then saves a PNG of each screen. Needs a window (a GPU), so it is a
## Mac-side check, not a CI step. PNGs are written at the device's own size and scaled down to
## MAX_WIDTH, so they stay small enough to commit.
##
##   godot --path game -s ../tools/shot_phone.gd -- --device=iphone --out=docs/plan/sprint/shots/C46
## Devices: iphone (2532x1170), android (2400x1080), ipad (2048x1536).
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const TITLE_SCENE := "res://scenes/TitleScreen.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const FIXED_SEED := 46
## name -> [window px, dpi, safe area in px (notch left, home indicator below)]
const DEVICES: Dictionary = {
	"iphone": [Vector2i(2532, 1170), 460.0, Rect2i(132, 0, 2268, 1095)],
	"android": [Vector2i(2400, 1080), 420.0, Rect2i(0, 0, 2400, 1080)],
	"ipad": [Vector2i(2048, 1536), 264.0, Rect2i(0, 0, 2048, 1500)],
}

var _out_dir := "docs/plan/sprint/shots/C46"
var _device := "iphone"
var _tag := ""

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--device="):
			_device = arg.substr("--device=".length())
	_tag = _device
	_run.call_deferred()

func _run() -> void:
	DirAccess.make_dir_recursive_absolute(_out_dir)
	var spec: Array = DEVICES[_device]
	PhoneLayout.touch_override = 1
	PhoneLayout.dpi_override = spec[1]
	PhoneLayout.safe_area_override = spec[2]
	DisplayServer.window_set_size(spec[0])
	await _frames(5)
	print("window %s wanted %s" % [root.size, spec[0]])
	seed(FIXED_SEED)
	var main: Main = load(MAIN_SCENE).instantiate()
	root.add_child(main)
	await _frames(SETTLE_FRAMES)
	main.sim.time.set_speed(0.0)
	await _shot("play")
	var calendar: SeasonCalendar = main._hud.calendar()
	if calendar.is_compact():
		calendar.toggle_button().pressed.emit()
		await _frames(SETTLE_FRAMES)
		await _shot("calendar-open")
		calendar.toggle_button().pressed.emit()
	main._hud.show_hint("Welcome. Tap Add crossing, then pick a road.")
	await _frames(SETTLE_FRAMES)
	await _shot("hint")
	main._hud.clear_hint()
	main._enter_build_mode(Main.TUTORIAL_SEGMENT, Main.TUTORIAL_SUB_AREA)
	await _frames(SETTLE_FRAMES)
	await _shot("build")
	main._cancel_build()
	main._info_panel.open()
	await _frames(SETTLE_FRAMES)
	await _shot("info")
	main._info_panel.close()
	main._open_pause_menu()
	await _frames(SETTLE_FRAMES)
	await _shot("pause-menu")
	main._pause_menu.close()
	main._open_world_select()
	await _frames(SETTLE_FRAMES)
	await _shot("map")
	var seg: Dictionary = main._registries()["segments"][Main.TUTORIAL_SEGMENT]
	main._confirm_panel.open(seg, main.sim.economy.budget, 1, 0)
	await _frames(SETTLE_FRAMES)
	await _shot("confirm")
	main._confirm_panel.close()
	main._world_select.exit_selection_mode()
	main._telemetry.start(7)
	await _frames(SETTLE_FRAMES)
	await _shot("signal-chase")
	main._telemetry.close()
	main._snowpack.start(7)
	await _frames(SETTLE_FRAMES)
	await _shot("snowpack")
	main._snowpack.close()
	main._credits.open()
	await _frames(SETTLE_FRAMES)
	await _shot("credits")
	main._credits.close()
	TextScale.set_step(TextScale.STEPS.size() - 1)
	await _frames(SETTLE_FRAMES)
	await _shot("play-text-175")
	TextScale.set_step(0)
	main.queue_free()
	await _frames(3)
	change_scene_to_file(TITLE_SCENE)
	await _frames(SETTLE_FRAMES * 2)
	await _shot("title")
	quit()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame

func _shot(shot_name: String) -> void:
	await _frames(2)
	var image := root.get_texture().get_image()
	var full := "%dx%d" % [image.get_width(), image.get_height()]
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, roundi(image.get_height() * float(MAX_WIDTH) / image.get_width()),
				Image.INTERPOLATE_LANCZOS)
	image.save_png("%s/%s-%s.png" % [_out_dir, _tag, shot_name])
	print("shot %s %s (window %s)" % [shot_name, full, root.size])
