## Screenshot the touch paths (C45): boots Main in one renderer, pushes
## synthetic touch events through the root viewport (the same path a phone's
## touches take) and saves a PNG after each gesture, with a ring where the
## finger is. Needs a window (a GPU), so it is a Mac-side check, not a CI step.
##
## Run from the repo root, once per renderer:
##   godot --path game -s ../tools/shot_touch.gd -- --renderer=2d --out=docs/plan/sprint/shots/C45
##   godot --path game -s ../tools/shot_touch.gd -- --renderer=3d --out=docs/plan/sprint/shots/C45
extends SceneTree

const MAIN_SCENE := "res://scenes/Main.tscn"
const SETTLE_FRAMES := 20
const MAX_WIDTH := 1600
const WINDOW_SIZE := Vector2i(1600, 900)
const HOLD_MS := InputRouter.LONG_PRESS_MS + 150
const FINGER_RING_RADIUS := 22.0
const FINGER_RING_COLOR := Color(1.0, 1.0, 1.0, 0.9)

var _out_dir := "docs/plan/sprint/shots/C45"
var _renderer := WorldView.RENDERER_2D
var _fingers: Array[Vector2] = []
var _marker: Control

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
		elif arg.begins_with("--renderer="):
			_renderer = arg.substr("--renderer=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	var main: Main = load(MAIN_SCENE).instantiate()
	main.renderer_override = _renderer
	root.add_child(main)
	_add_marker_layer()
	await _frames(SETTLE_FRAMES)
	main.sim.time.set_speed(0.0)
	var size := root.get_visible_rect().size
	var centre := size * 0.5

	# Play: one finger pans, two fingers pinch.
	await _shot("play-before")
	await _drag_one(centre, centre + Vector2(-240, 0))
	await _shot("play-after-one-finger-pan")
	await _pinch(centre, 80.0, 240.0)
	await _shot("play-after-pinch-out")

	# The map: long-press a card shows its summary above the finger; a tap
	# on another card pins that one; a second tap takes it down.
	main._open_world_select()
	await _frames(SETTLE_FRAMES)
	var ws := main._world_select
	var rects: Dictionary = ws._card_layout()["rects"]
	var bow: Vector2 = (rects[Main.TUTORIAL_SUB_AREA] as Rect2).get_center()
	await _long_press(bow)
	_fingers = [bow]
	await _shot("map-long-press-card")
	var other_id: int = rects.keys().filter(func(id: int) -> bool: return id != Main.TUTORIAL_SUB_AREA)[0]
	var other: Vector2 = (rects[other_id] as Rect2).get_center()
	await _tap(other)
	_fingers = [other]
	await _shot("map-tap-pins-card")
	await _tap(other)
	_fingers = [other]
	await _shot("map-second-tap-dismisses")
	_fingers = []

	# Segment mode: pinch in until the map hands over to the live world, then
	# long-press the tutorial road for its highlight and connectivity label.
	ws.focused_sub_area_id = Main.TUTORIAL_SUB_AREA
	var guard := 0
	while ws.mode == WorldSelectController.Mode.WORLD and guard < 40:
		await _pinch(centre, 60.0, 120.0)
		guard += 1
	print("C45 shot: map mode after pinching: %s (%d pinches)" % [ws.mode, guard])
	await _shot("map-pinched-to-segment-mode")
	var road := _road_screen_point(main)
	if road != Vector2.INF:
		await _long_press(road)
		_fingers = [road]
		print("C45 shot: long-press road at %s -> label '%s', %d tiles" % [
				road, ws.hover_label, ws.hover_tiles.size()])
		await _shot("segment-long-press-road")
	_fingers = []
	quit(0)

# The tutorial segment's first tile, on screen, if the picker finds a segment there.
func _road_screen_point(main: Main) -> Vector2:
	var seg: Dictionary = main._registries()["segments"].get(Main.TUTORIAL_SEGMENT, {})
	var view := main.world_view()
	for t: Array in seg.get("tiles", []):
		var c := Vector2i(int(t[0]), int(t[1]))
		var screen: Vector2
		if view is WorldView3D:
			screen = (view as WorldView3D).rig.camera.unproject_position(view.tile_to_world(c))
		else:
			screen = root.get_canvas_transform() * WorldView2D.px_at_coord(c)
		if root.get_visible_rect().has_point(screen) and not main._pick_segment_at(screen).is_empty():
			return screen
	print("C45 shot: no tutorial-road tile on screen")
	return Vector2.INF

# --- gestures, pushed through the viewport -----------------------------------

func _touch(index: int, at: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = pressed
	root.push_input(e)

func _drag(index: int, at: Vector2, relative: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = at
	e.relative = relative
	root.push_input(e)

func _tap(at: Vector2) -> void:
	_touch(0, at, true)
	await _frames(2)
	_touch(0, at, false)
	await _frames(2)

func _long_press(at: Vector2) -> void:
	_touch(0, at, true)
	var start := Time.get_ticks_msec()
	while Time.get_ticks_msec() - start < HOLD_MS:
		await process_frame
	_touch(0, at, false)
	await _frames(2)

func _drag_one(from: Vector2, to: Vector2) -> void:
	const STEPS := 12
	_touch(0, from, true)
	var last := from
	for i in range(1, STEPS + 1):
		var p := from.lerp(to, float(i) / STEPS)
		_fingers = [p]
		_drag(0, p, p - last)
		last = p
		await _frames(1)
	_touch(0, to, false)

func _pinch(centre: Vector2, from_half: float, to_half: float) -> void:
	const STEPS := 8
	var a := centre - Vector2(from_half, 0)
	var b := centre + Vector2(from_half, 0)
	_touch(0, a, true)
	_touch(1, b, true)
	for i in range(1, STEPS + 1):
		var half := lerpf(from_half, to_half, float(i) / STEPS)
		var na := centre - Vector2(half, 0)
		var nb := centre + Vector2(half, 0)
		_drag(0, na, na - a)
		_drag(1, nb, nb - b)
		a = na
		b = nb
		_fingers = [a, b]
		await _frames(1)
	_touch(0, a, false)
	_touch(1, b, false)
	await _frames(2)

# --- output ------------------------------------------------------------------

func _add_marker_layer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	_marker = Control.new()
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marker.draw.connect(func() -> void:
		for f in _fingers:
			_marker.draw_arc(f, FINGER_RING_RADIUS, 0.0, TAU, 32, FINGER_RING_COLOR, 3.0))
	layer.add_child(_marker)

func _shot(shot_name: String) -> void:
	_marker.queue_redraw()
	await _frames(SETTLE_FRAMES)
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir.path_join("%s-%s.png" % [_renderer, shot_name])
	image.save_png(path)
	print("C45 shot saved: " + path)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
