## Phone and tablet layout rules: the compact breakpoint, the dp-based content scale, safe-area insets and the 44 pt touch target.
class_name PhoneLayout
extends RefCounted

## A window whose shorter side is under this many density-independent points is a phone (the
## Android "sw600dp" rule). The game is landscape-locked, so the shorter side is the height.
const COMPACT_SHORT_SIDE_DP := 600.0
## dp per inch: one dp is a pixel on a 160 dpi screen.
const BASE_DPI := 160.0
## Minimum touch target edge, in dp (Apple's 44 pt; Android asks 48 dp).
const MIN_TOUCH_DP := 44.0
## Logical (canvas) px per dp on touch devices. 1.4 puts the 25 px body text at about 18 dp, which
## matches the 17 pt of a native iOS body.
const LOGICAL_PER_DP := 1.4
## What a screen with no real DPI answers with, and the fallback when the OS reports none.
const DEFAULT_DPI := 96.0
## The fill of a bottom sheet or a menu card: lighter than the dimmed screen behind it, so the
## buttons on it read.
const SHEET_COLOR := Color(0.14, 0.2, 0.16, 0.98)
const SHEET_CORNER_RADIUS := 16
## Breathing room kept beside a safe-area inset, in logical px.
const EDGE_MARGIN := 12.0

## Tests and screenshot scripts set these; otherwise the OS answers.
static var dpi_override := 0.0
static var touch_override := -1   # -1 ask the OS, 0 force off, 1 force on
static var safe_area_override := Rect2i()   # empty = ask the OS

## The insets in logical px: how far each edge of the window must stay clear.
class Insets extends RefCounted:
	var left := 0.0
	var top := 0.0
	var right := 0.0
	var bottom := 0.0

	func _init(l: float = 0.0, t: float = 0.0, r: float = 0.0, b: float = 0.0) -> void:
		left = l
		top = t
		right = r
		bottom = b

	func is_zero() -> bool:
		return left == 0.0 and top == 0.0 and right == 0.0 and bottom == 0.0

## What a screen needs from the layout: compact or not, touch or not, and the insets.
class Profile extends RefCounted:
	var compact := false
	var touch := false
	var insets := Insets.new()

## The screen's DPI, from the override, the OS, or a default.
static func dpi() -> float:
	if dpi_override > 0.0:
		return dpi_override
	var reported := DisplayServer.screen_get_dpi()
	return float(reported) if reported > 0 else DEFAULT_DPI

## Physical px per dp at `screen_dpi`.
static func density(screen_dpi: float) -> float:
	return maxf(screen_dpi, 1.0) / BASE_DPI

## The window's shorter side in dp.
static func short_side_dp(window_px: Vector2i, screen_dpi: float) -> float:
	return float(mini(window_px.x, window_px.y)) / density(screen_dpi)

## Whether a window of `window_px` at `screen_dpi` gets the compact (phone) layout.
static func is_compact(window_px: Vector2i, screen_dpi: float) -> bool:
	return short_side_dp(window_px, screen_dpi) < COMPACT_SHORT_SIDE_DP

## Whether this device is driven by touch, so on-screen twins of the shortcuts show and the 44 pt
## targets apply: a phone, a tablet, or any touchscreen.
static func is_touch_device() -> bool:
	if touch_override >= 0:
		return touch_override == 1
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()

## The canvas size that makes one dp `LOGICAL_PER_DP` logical px.
static func logical_size(window_px: Vector2i, screen_dpi: float) -> Vector2i:
	var scale := LOGICAL_PER_DP / density(screen_dpi)
	return Vector2i(roundi(window_px.x * scale), roundi(window_px.y * scale))

## The smallest touch target edge in logical px.
static func min_touch_px() -> float:
	return ceilf(MIN_TOUCH_DP * LOGICAL_PER_DP)

## The safe-area insets of a window, in logical px. `safe` and `screen` are in physical px;
## `scale` is logical px per physical px.
static func insets_for(safe: Rect2i, screen: Vector2i, scale: float) -> Insets:
	if safe.size == Vector2i.ZERO:
		return Insets.new()
	var out := Insets.new(
		maxf(0.0, safe.position.x) * scale,
		maxf(0.0, safe.position.y) * scale,
		maxf(0.0, screen.x - safe.end.x) * scale,
		maxf(0.0, screen.y - safe.end.y) * scale)
	return out

## The insets in force for `window`.
static func current_insets(window: Window) -> Insets:
	var safe := safe_area_override
	if safe.size == Vector2i.ZERO:
		safe = DisplayServer.get_display_safe_area()
	var screen := window.size
	if safe_area_override.size == Vector2i.ZERO:
		screen = DisplayServer.screen_get_size()
	var scale := 1.0
	if window.content_scale_size != Vector2i.ZERO and window.size.x > 0:
		scale = float(window.content_scale_size.x) / float(window.size.x)
	return insets_for(safe, screen, scale)

## Fit `window` to the device and return its profile. On touch devices the canvas is dp-based and
## fills the screen (so a 20:9 phone is not letterboxed); on desktop the project's content size
## is left alone and the profile is the plain one.
static func apply(window: Window) -> Profile:
	var profile := Profile.new()
	profile.touch = is_touch_device()
	if not profile.touch:
		return profile
	var screen_dpi := dpi()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = logical_size(window.size, screen_dpi)
	profile.compact = is_compact(window.size, screen_dpi)
	profile.insets = current_insets(window)
	return profile

## Grow every visible-or-not Button under `root` to at least the touch minimum, both ways, unless
## it is already bigger. Returns how many it changed. Call again after building new controls.
static func enforce_touch_targets(root: Node) -> int:
	var changed := 0
	var minimum := min_touch_px()
	for node: Node in root.find_children("*", "BaseButton", true, false):
		var button := node as Control
		var want := button.custom_minimum_size.max(Vector2(minimum, minimum))
		if want != button.custom_minimum_size:
			button.custom_minimum_size = want
			changed += 1
	return changed

## Pin `control` to a corner (or, for PRESET_TOP_WIDE, the top edge), `margin` px in plus the
## safe-area `insets`. It is left zero-sized, so a container grows it from the pinned corner and
## it shrinks again with its content (set the grow directions to match the corner).
static func pin(control: Control, preset: Control.LayoutPreset, margin: float, insets: Insets) -> void:
	control.set_anchors_preset(preset, true)
	var at_right := preset == Control.PRESET_TOP_RIGHT or preset == Control.PRESET_BOTTOM_RIGHT
	var at_bottom := preset == Control.PRESET_BOTTOM_LEFT or preset == Control.PRESET_BOTTOM_RIGHT
	var left := margin + insets.left
	var right := -(margin + insets.right)
	var top := -(margin + insets.bottom) if at_bottom else margin + insets.top
	if preset == Control.PRESET_TOP_WIDE:
		control.offset_left = left
		control.offset_right = right
	else:
		var dx := right if at_right else left
		control.offset_left = dx
		control.offset_right = dx
	control.offset_top = top
	control.offset_bottom = top
	if preset != Control.PRESET_TOP_WIDE:
		control.reset_size()

## A button with no keyboard focus (Enter and Space belong to the game's own keys), for the touch
## twins of shortcuts.
static func touch_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	return button

## Set all four margins of a MarginContainer.
static func set_margins(container: MarginContainer, left: float, top: float, right: float, bottom: float) -> void:
	container.add_theme_constant_override("margin_left", int(left))
	container.add_theme_constant_override("margin_top", int(top))
	container.add_theme_constant_override("margin_right", int(right))
	container.add_theme_constant_override("margin_bottom", int(bottom))

## The look of a bottom sheet or menu card, rounded at the top.
static func sheet_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = SHEET_COLOR
	style.corner_radius_top_left = SHEET_CORNER_RADIUS
	style.corner_radius_top_right = SHEET_CORNER_RADIUS
	return style
