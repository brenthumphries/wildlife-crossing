## Tests for PhoneLayout: the compact breakpoint, the dp canvas, safe-area insets and the 44 pt floor.
extends GutTest

# Devices from the C46 brief: window px and the DPI the OS reports.
const IPHONE_PX := Vector2i(2532, 1170)
const IPHONE_DPI := 460.0
const ANDROID_PX := Vector2i(2400, 1080)
const ANDROID_DPI := 420.0
const IPAD_PX := Vector2i(2048, 1536)
const IPAD_DPI := 264.0
const DESKTOP_PX := Vector2i(1680, 945)
const DESKTOP_DPI := 96.0

var _window: Window
var _saved_mode: Window.ContentScaleMode
var _saved_aspect: Window.ContentScaleAspect
var _saved_size: Vector2i

func before_each() -> void:
	_window = get_window()
	_saved_mode = _window.content_scale_mode
	_saved_aspect = _window.content_scale_aspect
	_saved_size = _window.content_scale_size

func after_each() -> void:
	PhoneLayout.touch_override = -1
	PhoneLayout.dpi_override = 0.0
	PhoneLayout.safe_area_override = Rect2i()
	_window.content_scale_mode = _saved_mode
	_window.content_scale_aspect = _saved_aspect
	_window.content_scale_size = _saved_size

func test_phones_are_compact_and_tablets_and_desktops_are_not() -> void:
	assert_true(PhoneLayout.is_compact(IPHONE_PX, IPHONE_DPI), "iPhone landscape")
	assert_true(PhoneLayout.is_compact(ANDROID_PX, ANDROID_DPI), "Android landscape")
	assert_false(PhoneLayout.is_compact(IPAD_PX, IPAD_DPI), "iPad")
	assert_false(PhoneLayout.is_compact(DESKTOP_PX, DESKTOP_DPI), "desktop")

func test_the_breakpoint_is_the_same_in_every_density() -> void:
	# The same physical phone at two densities is compact in both; px alone would say otherwise.
	assert_true(PhoneLayout.is_compact(Vector2i(1170, 2532), IPHONE_DPI), "orientation does not matter")
	assert_true(PhoneLayout.is_compact(Vector2i(1560, 720), 280.0), "a low-density phone")
	var edge := int(PhoneLayout.COMPACT_SHORT_SIDE_DP * PhoneLayout.density(320.0))
	assert_true(PhoneLayout.is_compact(Vector2i(edge * 2, edge - 1), 320.0), "one px under the line")
	assert_false(PhoneLayout.is_compact(Vector2i(edge * 2, edge), 320.0), "on the line")

func test_the_canvas_is_dp_based_so_a_phone_fills_its_screen() -> void:
	var logical := PhoneLayout.logical_size(IPHONE_PX, IPHONE_DPI)
	assert_almost_eq(float(logical.x) / logical.y, float(IPHONE_PX.x) / IPHONE_PX.y, 0.01, "the 20:9 shape is kept: no bars")
	assert_almost_eq(float(logical.y), 1170.0 * 1.4 / (460.0 / 160.0), 1.0, "1 dp is 1.4 logical px")

func test_a_touch_target_is_44_dp_in_logical_px() -> void:
	assert_eq(PhoneLayout.min_touch_px(), ceilf(44.0 * PhoneLayout.LOGICAL_PER_DP))
	# On the iPhone canvas that is 44 pt on the glass.
	var scale := float(IPHONE_PX.y) / PhoneLayout.logical_size(IPHONE_PX, IPHONE_DPI).y
	var physical_dp := PhoneLayout.min_touch_px() * scale / PhoneLayout.density(IPHONE_DPI)
	assert_gte(physical_dp, 44.0)

func test_insets_are_the_gap_between_the_safe_area_and_the_screen() -> void:
	var safe := Rect2i(132, 0, 2268, 1095)   # a notch on the left, a home indicator below
	var insets := PhoneLayout.insets_for(safe, IPHONE_PX, 0.5)
	assert_eq(insets.left, 66.0)
	assert_eq(insets.top, 0.0)
	assert_eq(insets.right, (2532.0 - 2400.0) * 0.5)
	assert_eq(insets.bottom, 37.5)
	assert_true(PhoneLayout.insets_for(Rect2i(), IPHONE_PX, 1.0).is_zero(), "no safe area, no insets")

func test_pin_keeps_a_corner_clear_of_its_insets() -> void:
	var parent := Control.new()
	parent.size = Vector2(1000, 500)
	add_child_autofree(parent)
	var panel := Control.new()
	parent.add_child(panel)
	var insets := PhoneLayout.Insets.new(60.0, 20.0, 40.0, 30.0)
	PhoneLayout.pin(panel, Control.PRESET_TOP_LEFT, 16.0, insets)
	assert_eq(panel.position, Vector2(76, 36))
	PhoneLayout.pin(panel, Control.PRESET_BOTTOM_RIGHT, 16.0, insets)
	assert_eq(panel.position + panel.size, Vector2(1000 - 56, 500 - 46))
	PhoneLayout.pin(panel, Control.PRESET_TOP_WIDE, 16.0, insets)
	assert_eq(panel.position.x, 76.0)
	assert_eq(panel.size.x, 1000.0 - 76.0 - 56.0, "the bar spans the safe width")

func test_enforce_touch_targets_grows_small_buttons_and_leaves_big_ones() -> void:
	var root := Control.new()
	add_child_autofree(root)
	var small := Button.new()
	small.custom_minimum_size = Vector2(10, 10)
	var wide := Button.new()
	wide.custom_minimum_size = Vector2(300, 20)
	var nested := VBoxContainer.new()
	root.add_child(small)
	root.add_child(nested)
	nested.add_child(wide)
	assert_eq(PhoneLayout.enforce_touch_targets(root), 2)
	var floor_px := PhoneLayout.min_touch_px()
	assert_eq(small.custom_minimum_size, Vector2(floor_px, floor_px))
	assert_eq(wide.custom_minimum_size, Vector2(300, floor_px), "already wider: only the height grows")
	assert_eq(PhoneLayout.enforce_touch_targets(root), 0, "idempotent")

func test_apply_leaves_a_desktop_window_alone() -> void:
	PhoneLayout.touch_override = 0
	var before := _window.content_scale_size
	var profile := PhoneLayout.apply(_window)
	assert_false(profile.touch)
	assert_false(profile.compact)
	assert_eq(_window.content_scale_size, before)

func test_apply_fits_a_touch_window_to_its_screen() -> void:
	PhoneLayout.touch_override = 1
	PhoneLayout.dpi_override = IPHONE_DPI
	var original := _window.size
	_window.size = IPHONE_PX
	var profile := PhoneLayout.apply(_window)
	_window.size = original
	assert_true(profile.touch)
	assert_true(profile.compact)
	assert_eq(_window.content_scale_aspect, Window.CONTENT_SCALE_ASPECT_EXPAND)
	assert_eq(_window.content_scale_size, PhoneLayout.logical_size(IPHONE_PX, IPHONE_DPI))
