## Turns raw pointer events (touch, and the mouse's left button and motion) into intents: select, inspect, pan, zoom, rotate, tilt and cancel (C45).
class_name InputRouter
extends RefCounted

## A tap (touch) or a click (mouse) at a point: what a left click did before.
signal selected(screen_position: Vector2, from_touch: bool)
## Show what is under a point without acting on it: a long-press on touch, or
## the mouse moving (hover). On touch the fact stays up until the next gesture.
signal inspected(screen_position: Vector2, from_touch: bool)
## The ground should follow a finger by `screen_delta` viewport pixels.
signal panned(screen_delta: Vector2)
## Two fingers spread (`factor` > 1, zoom in) or closed (< 1) about `screen_centre`.
signal zoomed(factor: float, screen_centre: Vector2)
## Two fingers twisted by `radians`.
signal rotated(radians: float)
## Two fingers dragged up or down together by `screen_dy` pixels.
signal tilted(screen_dy: float)
## A quick two-finger tap: back out, as Escape does.
signal cancelled()

## What a finished single-pointer press was, from its duration and travel.
enum Gesture { TAP, LONG_PRESS, DRAG }

## How far a finger may wander and still be a tap or long-press. Fingers
## jitter more than a mouse, so this is wider than the mouse's threshold.
const TOUCH_SLOP_PX := 12.0
## How long a still finger is held before it becomes a long-press (inspect).
const LONG_PRESS_MS := 500
## A two-finger touch shorter than this that did not move is a cancel tap.
const TWO_FINGER_TAP_MAX_MS := 250
## How far a mouse press may move and still be a click. The same threshold the
## 3D camera uses to start a left-drag pan, so a click and a pan never overlap.
const MOUSE_CLICK_SLOP_PX := SimulationConstants.CAMERA_DRAG_THRESHOLD_PX

enum _State { IDLE, PENDING, LONG_PRESSED, DRAGGING, MULTI }

## True when the project emulates touch from the mouse (desktop touch testing).
## Then the emulated touch events carry the left button and the real left
## button is ignored here, so one click never acts twice.
var touch_from_mouse := false
## True when the last pointer event came from a finger. Main reads it to pick
## the long-press point over the mouse position, and to stop edge scrolling.
var last_input_was_touch := false
## Where the last long-press landed, in viewport pixels.
var last_inspect_position := Vector2.ZERO

var _state := _State.IDLE
var _touches := {}            # finger index -> current position
var _press_at := Vector2.ZERO
var _press_ms := 0
var _last_drag_at := Vector2.ZERO
var _multi_ms := 0
var _multi_moved := false
var _multi_start := {}        # finger index -> position when the second finger landed
var _mouse_down := false
var _mouse_press_at := Vector2.ZERO
var _mouse_travel := 0.0

func _init(emulate_touch_from_mouse := project_emulates_touch_from_mouse()) -> void:
	touch_from_mouse = emulate_touch_from_mouse

## The project setting `input_devices/pointing/emulate_touch_from_mouse`.
static func project_emulates_touch_from_mouse() -> bool:
	return bool(ProjectSettings.get_setting(
			"input_devices/pointing/emulate_touch_from_mouse", false))

## Classify a finished single-pointer press. Pure; the router and its tests
## both use it, so the thresholds live in one place.
static func classify_press(duration_ms: int, travel_px: float,
		slop_px := TOUCH_SLOP_PX) -> Gesture:
	if travel_px >= slop_px:
		return Gesture.DRAG
	if duration_ms >= LONG_PRESS_MS:
		return Gesture.LONG_PRESS
	return Gesture.TAP

## How a pair of fingers moved from (a0, b0) to (a1, b1): `scale` (spread
## ratio, > 1 apart), `twist` (radians, wrapped to ±PI) and `mid_delta`
## (how far their midpoint moved). Two fingers on one spot give scale 1.
static func two_finger_delta(a0: Vector2, b0: Vector2, a1: Vector2, b1: Vector2) -> Dictionary:
	var before := b0 - a0
	var after := b1 - a1
	var spread := after.length() / before.length() if before.length() > 0.0 else 1.0
	return {
		"scale": spread,
		"twist": wrapf(after.angle() - before.angle(), -PI, PI),
		"mid_delta": (a1 + b1) * 0.5 - (a0 + b0) * 0.5,
	}

## Feed one event at time `now_ms`. Returns true when the event was a pointer
## event this router owns (the caller may mark it handled). Wheel, trackpad
## gestures and keys are not routed: their desktop handlers stay as they were.
func feed(event: InputEvent, now_ms: int) -> bool:
	if event is InputEventScreenTouch:
		_touch(event as InputEventScreenTouch, now_ms)
		return true
	if event is InputEventScreenDrag:
		_drag(event as InputEventScreenDrag)
		return true
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		if button.button_index != MOUSE_BUTTON_LEFT or not _owns_mouse(button):
			return false
		_mouse_button(button)
		return true
	if event is InputEventMouseMotion:
		var motion := event as InputEventMouseMotion
		if not _owns_mouse(motion):
			return false
		_mouse_motion(motion)
		return true
	return false

## Advance time with no event: a finger held still past LONG_PRESS_MS becomes
## a long-press while it is still down, so the fact shows under the finger.
func tick(now_ms: int) -> void:
	if _state == _State.PENDING and now_ms - _press_ms >= LONG_PRESS_MS:
		_state = _State.LONG_PRESSED
		_emit_inspect(_press_at)

## Forget every pointer, as when a modal panel takes the input.
func reset() -> void:
	_state = _State.IDLE
	_touches.clear()
	_multi_start.clear()
	_mouse_down = false

# Emulated mouse events come from a finger (the touch path owns them); real
# ones are ignored instead when the mouse is emulating touch.
func _owns_mouse(event: InputEvent) -> bool:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return false
	return not touch_from_mouse

func _touch(event: InputEventScreenTouch, now_ms: int) -> void:
	last_input_was_touch = true
	if event.pressed:
		_touches[event.index] = event.position
		if _touches.size() == 1 and _state == _State.IDLE:
			_state = _State.PENDING
			_press_at = event.position
			_last_drag_at = event.position
			_press_ms = now_ms
		elif _touches.size() == 2 and _state in [_State.PENDING, _State.LONG_PRESSED, _State.DRAGGING]:
			_state = _State.MULTI
			_multi_ms = now_ms
			_multi_moved = false
			_multi_start = _touches.duplicate()
		return
	_touches.erase(event.index)
	match _state:
		_State.PENDING:
			var gesture := classify_press(now_ms - _press_ms, event.position.distance_to(_press_at))
			if gesture == Gesture.TAP:
				selected.emit(event.position, true)
			elif gesture == Gesture.LONG_PRESS:
				_emit_inspect(_press_at)
		_State.MULTI:
			if _touches.is_empty() and not _multi_moved \
					and now_ms - _multi_ms < TWO_FINGER_TAP_MAX_MS:
				cancelled.emit()
	# After a pinch the touch stays MULTI until every finger lifts: a finger left
	# behind neither pans nor taps, so the view never jumps.
	if _touches.is_empty():
		_state = _State.IDLE

func _drag(event: InputEventScreenDrag) -> void:
	last_input_was_touch = true
	if not _touches.has(event.index):
		return   # a finger this router never saw land (it pressed under a modal)
	var previous: Vector2 = _touches[event.index]
	_touches[event.index] = event.position
	match _state:
		_State.PENDING, _State.LONG_PRESSED:
			if event.position.distance_to(_press_at) >= TOUCH_SLOP_PX:
				_state = _State.DRAGGING
				panned.emit(event.position - _last_drag_at)   # catch up, so the ground stays under the finger
				_last_drag_at = event.position
		_State.DRAGGING:
			panned.emit(event.position - _last_drag_at)
			_last_drag_at = event.position
		_State.MULTI:
			_multi_drag(event.index, previous, event.position)

func _multi_drag(index: int, previous: Vector2, _now: Vector2) -> void:
	if _touches.size() < 2:
		return
	var ids := _touches.keys()
	ids.sort()
	var a_id: int = ids[0]
	var b_id: int = ids[1]
	if index != a_id and index != b_id:
		return
	var a1: Vector2 = _touches[a_id]
	var b1: Vector2 = _touches[b_id]
	var a0 := previous if index == a_id else a1
	var b0 := previous if index == b_id else b1
	var g := two_finger_delta(a0, b0, a1, b1)
	if not _multi_moved:
		for id: int in [a_id, b_id]:
			if _multi_start.has(id) and (_touches[id] as Vector2).distance_to(_multi_start[id]) >= TOUCH_SLOP_PX:
				_multi_moved = true
	var scale := float(g["scale"])
	if scale != 1.0:
		zoomed.emit(scale, (a1 + b1) * 0.5)
	var twist := float(g["twist"])
	if twist != 0.0:
		rotated.emit(twist)
	var dy := (g["mid_delta"] as Vector2).y
	if dy != 0.0:
		tilted.emit(dy)

func _mouse_button(event: InputEventMouseButton) -> void:
	last_input_was_touch = false
	if event.pressed:
		_mouse_down = true
		_mouse_press_at = event.position
		_mouse_travel = 0.0
		return
	if _mouse_down and maxf(_mouse_travel, event.position.distance_to(_mouse_press_at)) \
			< MOUSE_CLICK_SLOP_PX:
		selected.emit(event.position, false)
	_mouse_down = false

func _mouse_motion(event: InputEventMouseMotion) -> void:
	last_input_was_touch = false
	if _mouse_down:
		_mouse_travel = maxf(_mouse_travel, event.position.distance_to(_mouse_press_at))
	inspected.emit(event.position, false)

func _emit_inspect(at: Vector2) -> void:
	last_inspect_position = at
	inspected.emit(at, true)
