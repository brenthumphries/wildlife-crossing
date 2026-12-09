## The 3D orbit camera (ADR 0023 "Camera"): a pivot on the ground with a
## Camera3D on a boom. Pans, zooms, rotates and tilts by mouse, keyboard,
## trackpad and touch, always inside the named limits in SimulationConstants.
## The limit and gesture maths are static and pure so the suite can pin them.
class_name CameraRig3D
extends Node3D

const C := preload("res://scripts/systems/simulation_constants.gd")
## Viewport height assumed before the rig is in a tree (the project's design
## height), so the pure framing maths has a size to work with.
const FALLBACK_VIEWPORT_HEIGHT := 945.0

## Set by the owner each frame: false while a modal panel or the world-select
## screen owns input, so arrows, Q/E and edge scroll do nothing under it.
var input_enabled := true
## The point on the ground the boom turns about.
var pivot := Vector3.ZERO
## Radians about the vertical axis. 0 puts the camera on +z looking toward -z.
var yaw := 0.0
## Degrees of the boom above the ground plane.
var pitch_deg := C.CAMERA_PITCH_DEFAULT_DEG
## Boom length in world units.
var distance := (C.CAMERA_DISTANCE_MIN + C.CAMERA_DISTANCE_MAX) * 0.5
## The ground rectangle (x, z) the pivot is kept over; empty means unbounded.
var bounds := Rect2()
var camera: Camera3D
## The height field the pivot rides and the camera stays above. Null is flat.
var terrain: TerrainHeights

# Pointer state for mouse drags.
var _left_down := false
var _left_panning := false
var _left_press_at := Vector2.ZERO
var _right_down := false
var _middle_down := false
# Touch points by finger index, in viewport pixels.
var _touches := {}

func _init() -> void:
	camera = Camera3D.new()
	camera.name = "Camera3D"
	camera.fov = C.CAMERA_FOV_DEG
	camera.current = true
	add_child(camera)
	_apply()

# --- limits and maths (pure) -------------------------------------------------

## `deg` held inside the tilt limits.
static func clamp_pitch(deg: float) -> float:
	return clampf(deg, C.CAMERA_PITCH_MIN_DEG, C.CAMERA_PITCH_MAX_DEG)

## `d` held inside the zoom limits.
static func clamp_distance(d: float) -> float:
	return clampf(d, C.CAMERA_DISTANCE_MIN, C.CAMERA_DISTANCE_MAX)

## `p` held over `area` grown by CAMERA_PIVOT_MARGIN, on the ground. An empty
## `area` (no sub-area yet) leaves x and z free.
static func clamp_pivot(p: Vector3, area: Rect2) -> Vector3:
	if area.size == Vector2.ZERO and area.position == Vector2.ZERO:
		return Vector3(p.x, 0.0, p.z)
	var grown := area.grow(C.CAMERA_PIVOT_MARGIN)
	return Vector3(clampf(p.x, grown.position.x, grown.end.x), 0.0,
			clampf(p.z, grown.position.y, grown.end.y))

## The camera's offset from the pivot for a boom at `yaw_rad`, `pitch` degrees
## above the ground and `length` long.
static func boom_offset(yaw_rad: float, pitch: float, length: float) -> Vector3:
	var p := deg_to_rad(pitch)
	return Vector3(sin(yaw_rad) * cos(p), sin(p), cos(yaw_rad) * cos(p)) * length

## The angle in degrees between the horizon and the top edge of the view: how
## far below the horizon the shallowest visible ray points. Positive means the
## horizon is out of view.
static func top_edge_below_horizon_deg(pitch: float) -> float:
	return pitch - C.CAMERA_FOV_DEG * 0.5

## World units per viewport pixel on the ground at the pivot.
static func ground_units_per_px(length: float, viewport_height: float) -> float:
	return 2.0 * length * tan(deg_to_rad(C.CAMERA_FOV_DEG) * 0.5) / viewport_height

## How far the pivot moves for a grab-drag of `screen_delta` pixels, so the
## ground under the pointer follows it. Screen up is the camera's forward on
## the ground, stretched by the tilt's foreshortening.
static func drag_pan_delta(screen_delta: Vector2, yaw_rad: float, pitch: float,
		length: float, viewport_height: float) -> Vector3:
	var upp := ground_units_per_px(length, viewport_height)
	var right := Vector3(cos(yaw_rad), 0.0, -sin(yaw_rad))
	var forward := Vector3(-sin(yaw_rad), 0.0, -cos(yaw_rad))
	var stretch := 1.0 / sin(deg_to_rad(pitch))
	return (-right * screen_delta.x + forward * screen_delta.y * stretch) * upp

## Which way edge scrolling pans for a pointer at `pointer` in a viewport of
## `size`: x is -1, 0 or 1 (left, none, right), y is -1, 0 or 1 (up, none, down).
static func edge_scroll_direction(pointer: Vector2, size: Vector2, margin: float) -> Vector2:
	var dir := Vector2.ZERO
	if pointer.x < 0.0 or pointer.y < 0.0 or pointer.x > size.x or pointer.y > size.y:
		return dir   # outside the window: never scroll
	if pointer.x <= margin:
		dir.x = -1.0
	elif pointer.x >= size.x - margin:
		dir.x = 1.0
	if pointer.y <= margin:
		dir.y = -1.0
	elif pointer.y >= size.y - margin:
		dir.y = 1.0
	return dir

## What two fingers moving from (a0, b0) to (a1, b1) asked for: `scale`, the
## spread ratio (above 1 is a pinch out, zoom in); `twist`, the change in the
## angle between them in radians (positive is clockwise on screen); and
## `mid_delta`, how far their midpoint moved.
static func two_finger_delta(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2) -> Dictionary:
	var before := b0 - a0
	var after := b1 - a1
	var spread := after.length() / before.length() if before.length() > 0.0 else 1.0
	return {
		"scale": spread,
		"twist": wrapf(after.angle() - before.angle(), -PI, PI),
		"mid_delta": (a1 + b1) * 0.5 - (a0 + b0) * 0.5,
	}

# --- state -------------------------------------------------------------------

func set_pivot(p: Vector3) -> void:
	pivot = _on_terrain(clamp_pivot(p, bounds))
	_apply()

func set_distance(d: float) -> void:
	distance = clamp_distance(d)
	_apply()

func set_pitch(deg: float) -> void:
	pitch_deg = clamp_pitch(deg)
	_apply()

func set_yaw(rad: float) -> void:
	yaw = wrapf(rad, -PI, PI)
	_apply()

## Keep the pivot over `area` from now on, and move it there if it is outside.
func set_bounds(area: Rect2) -> void:
	bounds = area
	set_pivot(pivot)

## Zoom by whole or fractional wheel notches; positive zooms in.
func zoom_notches(notches: float) -> void:
	set_distance(distance / pow(C.CAMERA_ZOOM_STEP, notches))

## Move the pivot as a grab-drag of `screen_delta` pixels would.
func drag_pan(screen_delta: Vector2) -> void:
	set_pivot(pivot + drag_pan_delta(screen_delta, yaw, pitch_deg, distance, _viewport_height()))

func capture() -> Dictionary:
	return { "pivot": pivot, "yaw": yaw, "pitch_deg": pitch_deg, "distance": distance }

func restore(framing: Dictionary) -> void:
	pivot = _on_terrain(clamp_pivot(framing["pivot"], bounds))
	yaw = framing["yaw"]
	pitch_deg = clamp_pitch(framing["pitch_deg"])
	distance = clamp_distance(framing["distance"])
	_apply()

## `p` with its height set to the terrain under it.
func _on_terrain(p: Vector3) -> Vector3:
	return Vector3(p.x, terrain.smooth_at(p.x, p.z) if terrain != null else 0.0, p.z)

## The highest terrain within CAMERA_TERRAIN_CLEARANCE of (x, z), so a camera
## beside a tall tile's wall is lifted as well as one above its top.
func _terrain_below(x: float, z: float) -> float:
	if terrain == null:
		return 0.0
	var reach := C.CAMERA_TERRAIN_CLEARANCE
	var highest := terrain.surface_at(x, z)
	for offset in [Vector2(reach, 0.0), Vector2(-reach, 0.0), Vector2(0.0, reach), Vector2(0.0, -reach)]:
		highest = maxf(highest, terrain.surface_at(x + offset.x, z + offset.y))
	return highest

func _apply() -> void:
	if camera == null:
		return
	var at := pivot + boom_offset(yaw, pitch_deg, distance)
	at.y = maxf(at.y, _terrain_below(at.x, at.z) + C.CAMERA_TERRAIN_CLEARANCE)
	camera.position = at
	camera.look_at_from_position(at, pivot, Vector3.UP)

func _viewport_height() -> float:
	if is_inside_tree():
		return get_viewport().get_visible_rect().size.y
	return FALLBACK_VIEWPORT_HEIGHT

# --- input -------------------------------------------------------------------

func _process(delta: float) -> void:
	if not input_enabled or not is_inside_tree():
		return
	var key_dir := Vector2(
			float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT)),
			float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP)))
	if _touches.is_empty() and not (_left_down or _right_down or _middle_down) \
			and DisplayServer.window_is_focused():
		var vp := get_viewport()
		key_dir += edge_scroll_direction(vp.get_mouse_position(), vp.get_visible_rect().size,
				C.CAMERA_EDGE_SCROLL_MARGIN_PX)
	if key_dir != Vector2.ZERO:
		# A key press pans the view, the opposite of dragging the ground.
		var px_per_second := C.CAMERA_KEY_PAN_VIEWS_PER_SECOND * _viewport_height()
		drag_pan(-key_dir.limit_length(1.0) * px_per_second * delta)
	var turn := float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
	if turn != 0.0:
		set_yaw(yaw + deg_to_rad(C.CAMERA_KEY_ROTATE_DEG_PER_SECOND) * turn * delta)

func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		_release_all()
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		_touch_input(event)
	elif event is InputEventMouseButton:
		# Touch screens also send emulated mouse events; the touch path owns them.
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_mouse_button(event)
	elif event is InputEventMouseMotion:
		if event.device != InputEvent.DEVICE_ID_EMULATION:
			_mouse_motion(event)
	elif event is InputEventPanGesture:
		# A trackpad's two-finger scroll zooms, as it does on the world-select map.
		zoom_notches(-event.delta.y * C.CAMERA_PAN_GESTURE_ZOOM_PER_UNIT)
	elif event is InputEventMagnifyGesture:
		zoom_notches(log(event.factor) / log(C.CAMERA_ZOOM_STEP))

func _mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP:
			if event.pressed:
				zoom_notches(event.factor if event.factor > 0.0 else 1.0)
		MOUSE_BUTTON_WHEEL_DOWN:
			if event.pressed:
				zoom_notches(-(event.factor if event.factor > 0.0 else 1.0))
		MOUSE_BUTTON_LEFT:
			_left_down = event.pressed
			_left_press_at = event.position
			if not event.pressed:
				if _left_panning:
					get_viewport().set_input_as_handled()   # a drag's release is not a click
				_left_panning = false
		MOUSE_BUTTON_RIGHT:
			_right_down = event.pressed
		MOUSE_BUTTON_MIDDLE:
			_middle_down = event.pressed

func _mouse_motion(event: InputEventMouseMotion) -> void:
	if _left_down:
		if not _left_panning \
				and event.position.distance_to(_left_press_at) >= C.CAMERA_DRAG_THRESHOLD_PX:
			_left_panning = true
		if _left_panning:
			drag_pan(event.relative)
	if _right_down:
		set_yaw(yaw - deg_to_rad(event.relative.x * C.CAMERA_DRAG_ROTATE_DEG_PER_PX))
	if _middle_down:
		set_pitch(pitch_deg + event.relative.y * C.CAMERA_DRAG_TILT_DEG_PER_PX)

## One finger pans; two fingers pinch to zoom, twist to rotate and drag
## vertically together to tilt, all at once.
func _touch_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
		else:
			_touches.erase(event.index)
		return
	var drag := event as InputEventScreenDrag
	if not _touches.has(drag.index):
		_touches[drag.index] = drag.position
	if _touches.size() == 1:
		drag_pan(drag.position - _touches[drag.index])
	elif _touches.size() >= 2:
		var ids := _touches.keys()
		ids.sort()
		var a_id: int = ids[0]
		var b_id: int = ids[1]
		if drag.index == a_id or drag.index == b_id:
			var a0: Vector2 = _touches[a_id]
			var b0: Vector2 = _touches[b_id]
			var a1 := drag.position if drag.index == a_id else a0
			var b1 := drag.position if drag.index == b_id else b0
			var g := two_finger_delta(a0, b0, a1, b1)
			set_distance(distance / float(g["scale"]))
			set_yaw(yaw + float(g["twist"]))
			set_pitch(pitch_deg + (g["mid_delta"] as Vector2).y * C.CAMERA_DRAG_TILT_DEG_PER_PX)
	_touches[drag.index] = drag.position

func _release_all() -> void:
	_left_down = false
	_left_panning = false
	_right_down = false
	_middle_down = false
	_touches.clear()
