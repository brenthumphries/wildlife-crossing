## Screenshot world select at a list of on-screen tile sizes, in 2D or 3D (C56 threshold tuning). Needs a window.
##
## Run from the repo root:
##   godot --path game -s ../tools/shot_world_select.gd -- --renderer=3d --px=12,16,20 --out=docs/plan/sprint/shots/C56
## Each shot is named `<renderer>-<px>px[-tilt-<name>].png`. `--tilts` adds the three tilt limits in 3D.
## `--pinch` also drives the zoom by synthetic pinch factors through the touch path and records
## each step's measured tile size and mode in `<out>/pinch-<renderer>.txt`.
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const PINCH_FACTOR := 1.3
const PINCH_STEPS := 16
## The far edge of the play area: just under the HUD's top panels and the map header.
const FAR_ROW_PX := 120.0
const NEAR_ROW_MARGIN_PX := 20.0

var _out_dir := "docs/plan/sprint/shots/C56"
var _renderer := WorldView.RENDERER_3D
var _px: Array[float] = []
var _tilts := false
var _pinch := false

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--renderer="):
			_renderer = arg.substr("--renderer=".length())
		elif arg.begins_with("--px="):
			for v in arg.substr("--px=".length()).split(","):
				_px.append(float(v))
		elif arg == "--tilts":
			_tilts = true
		elif arg == "--pinch":
			_pinch = true
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	var main: Main = load(MAIN_SCENE).instantiate()
	main.renderer_override = _renderer
	root.add_child(main)
	await _frames(SETTLE_FRAMES)
	main.sim.time.set_speed(0.0)
	main._open_world_select()
	var ws: WorldSelectController = main._world_select
	var view: WorldView = main.world_view()
	await _frames(3)
	await _shot("%s-world" % _renderer)
	for px in _px:
		ws.set_zoom(px / WorldSelectController.BASE_TILE_FLAT_TO_FLAT_PX)
		var label := "%s-%dpx" % [_renderer, roundi(px)]
		print("C56 %s: requested %.1f measured %.2f mode %d reveal %.2f" % [
				label, px, view.on_screen_tile_px(), ws.mode, ws.world_reveal()])
		if _tilts and view is WorldView3D:
			var rig: CameraRig3D = (view as WorldView3D).rig
			var saved := rig.pitch_deg
			var c := SimulationConstants
			for pose: Array in [["min", c.CAMERA_PITCH_MIN_DEG], ["default", c.CAMERA_PITCH_DEFAULT_DEG],
					["max", c.CAMERA_PITCH_MAX_DEG]]:
				rig.set_pitch(pose[1])
				await _frames(2)
				print("C56 %s tilt %s: focus %.2f far %.2f near %.2f" % [label, pose[0],
						view.on_screen_tile_px(), _tile_px_at_row(view, FAR_ROW_PX),
						_tile_px_at_row(view, WINDOW_SIZE.y - NEAR_ROW_MARGIN_PX)])
				await _shot("%s-tilt-%s" % [label, pose[0]])
			rig.set_pitch(saved)
		else:
			await _shot(label)
	if _pinch:
		await _pinch_log(main, ws, view)
	quit(0)

# Pinch in, then out, through Main's router path, logging what the thresholds saw.
func _pinch_log(main: Main, ws: WorldSelectController, view: WorldView) -> void:
	ws.exit_selection_mode()
	main._open_world_select()
	await _frames(2)
	var lines: PackedStringArray = ["step\tfactor\tmeasured_px\tmode"]
	for i in PINCH_STEPS * 2:
		var factor := PINCH_FACTOR if i < PINCH_STEPS else 1.0 / PINCH_FACTOR
		main._on_input_router_zoomed(factor, Vector2(WINDOW_SIZE) * 0.5)
		await _frames(1)
		lines.append("%d\t%.3f\t%.2f\t%s" % [i, factor, ws.tile_px(),
				WorldSelectController.Mode.keys()[ws.mode]])
	var dir := _abs_out()
	DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(dir.path_join("pinch-%s.txt" % _renderer), FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()

# Projected flat-to-flat width of the tile under the screen centre column at row `y`.
func _tile_px_at_row(view: WorldView, y: float) -> float:
	var cam: Camera3D = (view as WorldView3D).rig.camera
	var c := view.screen_to_tile(Vector2(WINDOW_SIZE.x * 0.5, y))
	var centre := view.tile_to_world(c)
	var right := cam.global_basis.x
	right.y = 0.0
	right = right.normalized() * SimulationConstants.HEX_FLAT_TO_FLAT * 0.5
	return cam.unproject_position(centre - right).distance_to(cam.unproject_position(centre + right))

func _abs_out() -> String:
	return ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)

func _shot(shot_name: String) -> void:
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := _abs_out()
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join(shot_name + ".png"))
	print("C56 shot saved: " + shot_name)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
