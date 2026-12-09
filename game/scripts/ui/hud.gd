## Minimal always-on HUD (build review C1): an on-screen channel beside
## `Debug`'s stdout logging, plus a dedicated flash for the coalesced
## crossing-success cue (roadmap Phase 1 "visual + audio placeholder cue").
## `Debug` logging is unchanged by this -- `Main._log()` calls both, so every
## existing log call site (mode changes, build results, rejections) becomes
## legible in a windowed export without new call sites at each one.
## The crossing cue is a separate element from the message line so an event
## reads distinctly even if a mode message lands in the same frame.
## C16 adds two persistent labels under the cue: the budget (always shown) and
## the last donation (hidden until one arrives).
## C20 stacks every HUD text in one VBoxContainer (no fixed positions), takes
## sizes from TextScale, and re-applies them on `text_scale_changed`. The
## build status readout, formerly a free-floating label in Main, lives here.
## C43 adds a dismissible hint banner at the foot of the stack for HintCoach.
## C36 puts the SeasonCalendar at the head of the stack, always visible.
## C34 adds the TimeControls row directly beneath it.
## C42 adds the MilestoneTrack ("Corridor N/12") beneath that; its celebration banner is a toast in the bottom-right stack.
## ATT-146 splits the one stack into three zones, each on a semi-opaque panel:
## top-left the clock (calendar, time controls, milestone track), top-right the
## resources (budget, last donation), bottom-right a toast stack (build status,
## message line, crossing cue, hint banner) that shows only while a toast is up.
## The bottom-left belongs to the Toolbar. Every panel ignores the mouse; only buttons take it.
class_name Hud
extends BaseScreen

signal hint_dismissed()
## The player picked a speed (button or key) on the TimeControls row.
signal time_speed_selected(multiplier: float)
## The on-screen twins of the keyboard (C46): the Menu button, and Enter / Escape in build mode.
signal menu_pressed()
signal build_confirm_pressed()
signal build_cancel_pressed()

const MESSAGE_FADE_SECONDS := 4.0
const CUE_FLASH_SECONDS := 1.2
const CUE_ICON := preload("res://assets/sprites/crossing_cue.png")
## Crossing success: the cue label. Green means success here only (ATT-147).
const SUCCESS_COLOR := Color(0.35, 0.85, 0.55)
## Money: the last-donation label. Amber, so it does not read as success or migration (ATT-147).
const MONEY_COLOR := Color(1.0, 0.65, 0.2)
## Placeholder art (game/CLAUDE.md asset pipeline: no Aseprite `_src/` --
## generated as a flat-colour stand-in, not exported from source art).
const STACK_MARGIN := 16.0
const STACK_SEPARATION := 4
## Padding inside each cluster's backing panel, in px.
const PANEL_PADDING := 10
const PANEL_CORNER_RADIUS := 6
## Semi-opaque so text reads over the map and the map still shows through.
const PANEL_COLOR := Color(0.06, 0.08, 0.07, 0.72)
## The toast stack's width in px at text-scale step 1.0; scaled with the text.
const TOAST_WIDTH_BASE := 480
const CUE_ROW_SEPARATION := 8
## The cue icon's edge in px at text-scale step 1.0; scaled with the text.
const CUE_ICON_BASE_SIZE := 24.0
## The hint banner's text width in px at text-scale step 1.0; scaled with the text.
const HINT_WIDTH_BASE := 420
const HINT_DISMISS_TEXT := "Got it"
## The keys line under the build status readout, up for as long as build mode is open (ATT-175).
const BUILD_KEYS_TEXT := "{Enter to confirm · Esc to cancel|Tap Confirm or Cancel}"

var _clock_panel: PanelContainer
var _clock_stack: VBoxContainer
var _resource_panel: PanelContainer
var _resource_stack: VBoxContainer
var _toast_panel: PanelContainer
var _toast_stack: VBoxContainer
var _calendar: SeasonCalendar
var _time_controls: TimeControls
var _milestone_track: MilestoneTrack
var _milestone_label: Label
var _milestone_timer := 0.0
var _build_status_label: Label
var _build_keys_label: Label
var _message_label: Label
var _cue_row: HBoxContainer
var _cue_icon: TextureRect
var _cue_label: Label
var _budget_label: Label
var _donation_label: Label
var _hint_panel: PanelContainer
var _hint_label: Label
var _hint_button: Button
## C46 phone layout: one top bar replaces the two top corner panels; touch devices get buttons.
const MENU_LABEL := "Menu"
const CONFIRM_LABEL := "Confirm"
const CANCEL_LABEL := "Cancel"
const BAR_SEPARATION := 12
## On a phone the toast stack and hint banner are this share of their desktop width.
const COMPACT_WIDTH_FACTOR := 0.75

var _profile := PhoneLayout.Profile.new()
var _bar_panel: PanelContainer
var _bar_row: HFlowContainer
var _bar_spacer: Control
var _menu_button: Button
var _build_buttons: HBoxContainer
var _confirm_button: Button
var _cancel_button: Button
var _build_open := false
var _message_timer := 0.0
var _cue_timer := 0.0

func _build_ui() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_clock_stack = _add_zone(Control.PRESET_TOP_LEFT)
	_clock_panel = _clock_stack.get_parent() as PanelContainer

	_calendar = SeasonCalendar.new()
	_clock_stack.add_child(_calendar)

	_time_controls = TimeControls.new()
	_time_controls.speed_selected.connect(_on_time_controls_speed_selected)
	_clock_stack.add_child(_time_controls)

	_milestone_track = MilestoneTrack.new()
	_clock_stack.add_child(_milestone_track)
	_milestone_track.celebrated.connect(_on_milestone_celebrated)

	_resource_stack = _add_zone(Control.PRESET_TOP_RIGHT)
	_resource_panel = _resource_stack.get_parent() as PanelContainer

	_budget_label = _add_label(Color.WHITE, _resource_stack)
	set_budget(EconomyConstants.STARTING_BUDGET)

	_donation_label = _add_label(MONEY_COLOR, _resource_stack)
	_donation_label.hide()   # nothing to show until a donation arrives

	_menu_button = _make_button(MENU_LABEL, menu_pressed)
	_menu_button.hide()   # touch devices only: the pause menu is the on-screen twin of F1, F5, F9 and the text-size keys
	_resource_stack.add_child(_menu_button)
	_build_bar()

	_toast_stack = _add_zone(Control.PRESET_BOTTOM_RIGHT)
	_toast_panel = _toast_stack.get_parent() as PanelContainer
	_toast_panel.hide()   # shown only while a toast is up

	_build_status_label = _add_label(Color.WHITE, _toast_stack)
	_build_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_status_label.hide()   # shown only while build mode is open

	_build_keys_label = _add_label(Color.WHITE, _toast_stack)
	_build_keys_label.text = InputWording.pick(BUILD_KEYS_TEXT)
	_build_keys_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_build_keys_label.hide()   # shown with the status readout

	_build_buttons = HBoxContainer.new()
	_build_buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_buttons.add_theme_constant_override("separation", CUE_ROW_SEPARATION)
	_build_buttons.hide()   # touch devices: Enter and Escape in build mode
	_toast_stack.add_child(_build_buttons)
	_confirm_button = _make_button(CONFIRM_LABEL, build_confirm_pressed)
	_confirm_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_buttons.add_child(_confirm_button)
	_cancel_button = _make_button(CANCEL_LABEL, build_cancel_pressed)
	_cancel_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_buttons.add_child(_cancel_button)

	_milestone_label = _add_label(MilestoneTrack.BANNER_COLOR, _toast_stack)
	_milestone_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_milestone_label.hide()   # shown while a milestone is being celebrated

	_message_label = _add_label(Color.WHITE, _toast_stack)
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.modulate.a = 0.0
	_message_label.hide()

	_cue_row = HBoxContainer.new()
	_cue_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cue_row.add_theme_constant_override("separation", CUE_ROW_SEPARATION)
	_cue_row.hide()
	_toast_stack.add_child(_cue_row)

	_cue_icon = TextureRect.new()
	_cue_icon.texture = CUE_ICON
	_cue_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_cue_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_cue_icon.modulate.a = 0.0
	_cue_row.add_child(_cue_icon)

	_cue_label = Label.new()
	_cue_label.add_theme_color_override("font_color", SUCCESS_COLOR)
	_cue_label.modulate.a = 0.0
	_cue_row.add_child(_cue_label)

	_build_hint_banner()

	apply_text_scale()

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)

## Re-size every HUD text from TextScale's current step.
func apply_text_scale() -> void:
	_set_font_size(_build_status_label, TextScale.SMALL)
	_set_font_size(_build_keys_label, TextScale.SMALL)
	_set_font_size(_message_label, TextScale.BODY)
	_set_font_size(_milestone_label, TextScale.BODY)
	_set_font_size(_cue_label, TextScale.BODY)
	_set_font_size(_budget_label, TextScale.BODY)
	_set_font_size(_donation_label, TextScale.SMALL)
	# BODY, except SMALL at the largest step: at 175% in 720 px the longest hint at BODY
	# reaches the clock panel. ATT-148 and ATT-169 give more room; then this exception can go.
	var largest_step: bool = TextScale.step() == TextScale.STEPS.size() - 1
	_set_font_size(_hint_label, TextScale.SMALL if largest_step else TextScale.BODY)
	_hint_button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))
	for button: Button in [_menu_button, _confirm_button, _cancel_button]:
		button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))
	var narrow := COMPACT_WIDTH_FACTOR if _profile.compact else 1.0   # leave the phone's map visible
	_hint_label.custom_minimum_size.x = TextScale.size(roundi(HINT_WIDTH_BASE * narrow))
	_cue_icon.custom_minimum_size = Vector2.ONE * TextScale.size(roundi(CUE_ICON_BASE_SIZE))
	_toast_stack.custom_minimum_size.x = TextScale.size(roundi(TOAST_WIDTH_BASE * narrow))

## Show the clock in the season calendar; call on `season_changed` and as days pass.
func set_clock(year: int, season: String, day_of_season: int) -> void:
	_calendar.set_clock(year, season, day_of_season)

## Highlight the running speed on the time controls; call on `time_speed_changed`.
func set_time_speed(multiplier: float) -> void:
	_time_controls.show_speed(multiplier)

## Give the milestone track the milestone records (the registry's id -> record dictionary).
func setup_milestones(milestones_registry: Dictionary) -> void:
	_milestone_track.setup(milestones_registry)

## Show which milestones are reached; cheap enough to call every frame, which is how a load reaches it.
func set_milestones_reached(reached_ids: Array, capstone_reached: bool) -> void:
	_milestone_track.set_reached(reached_ids, capstone_reached)

## Celebrate a milestone with a toast in the bottom-right stack.
func celebrate_milestone(milestone_id: String, is_capstone: bool) -> void:
	_milestone_track.celebrate(milestone_id, is_capstone)

func _on_milestone_celebrated(banner: String) -> void:
	_milestone_label.text = banner
	_milestone_label.modulate.a = 1.0
	_milestone_label.show()
	_milestone_timer = MilestoneTrack.BANNER_FADE_SECONDS
	_refresh_toast_panel()

## Handle a Space / 1 / 2 / 3 press; true if it was a time-control key.
func handle_time_key(keycode: Key) -> bool:
	return _time_controls.handle_key(keycode)

## Show the build-mode cost/status readout above the message line.
func set_build_status(text: String) -> void:
	_build_status_label.text = text
	_build_status_label.show()
	_build_open = true
	_refresh_build_controls()
	_refresh_toast_panel()

## Hide the build-mode readout (build mode closed).
func clear_build_status() -> void:
	_build_status_label.hide()
	_build_open = false
	_refresh_build_controls()
	_refresh_toast_panel()

## Show a first-time hint in the banner until the player dismisses it.
func show_hint(text: String) -> void:
	_hint_label.text = text
	_hint_panel.show()
	_refresh_toast_panel()

## Hide the hint banner.
func clear_hint() -> void:
	_hint_panel.hide()
	_refresh_toast_panel()

## Whether the hint banner is up.
func is_hint_visible() -> bool:
	return _hint_panel.visible

# The banner and its text ignore the mouse so play continues underneath;
# only the button takes clicks.
func _build_hint_banner() -> void:
	_hint_panel = PanelContainer.new()
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.hide()
	_toast_stack.add_child(_hint_panel)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.add_child(column)

	_hint_label = Label.new()
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_hint_label)

	_hint_button = Button.new()
	_hint_button.text = HINT_DISMISS_TEXT
	_hint_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_hint_button.focus_mode = Control.FOCUS_NONE   # Enter confirms a build; the button must not steal it
	_hint_button.pressed.connect(_on_hint_button_pressed)
	column.add_child(_hint_button)

## The top-left (clock) and top-right (resources) panels in screen pixels: the
## space the map's header zone sits between (ATT-168).
func top_zone_rects() -> Array[Rect2]:
	if _profile.compact:
		return [_bar_panel.get_global_rect()]
	return [_clock_panel.get_global_rect(), _resource_panel.get_global_rect()]

## Fit the HUD to the device (C46): on a phone the clock, speeds, milestone, budget and Menu share
## one top bar and the calendar collapses; touch devices get the Menu button and, in build mode,
## Confirm and Cancel; every zone stays inside the safe area.
func set_layout(profile: PhoneLayout.Profile) -> void:
	_profile = profile
	_calendar.set_compact(profile.compact)
	_move_to_bar(profile.compact)
	_menu_button.visible = profile.touch
	_refresh_build_controls()
	PhoneLayout.pin(_clock_panel, Control.PRESET_TOP_LEFT, STACK_MARGIN, profile.insets)
	PhoneLayout.pin(_resource_panel, Control.PRESET_TOP_RIGHT, STACK_MARGIN, profile.insets)
	PhoneLayout.pin(_toast_panel, Control.PRESET_BOTTOM_RIGHT, STACK_MARGIN, profile.insets)
	PhoneLayout.pin(_bar_panel, Control.PRESET_TOP_WIDE, STACK_MARGIN, profile.insets)
	_clock_panel.visible = not profile.compact
	_resource_panel.visible = not profile.compact
	_bar_panel.visible = profile.compact
	apply_text_scale()

## The Menu button, for tests and for Main to place the pause menu from.
func menu_button() -> Button:
	return _menu_button

## The build-mode Confirm and Cancel buttons, for tests.
func build_buttons() -> Array[Button]:
	return [_confirm_button, _cancel_button]

## The compact top bar, for tests.
func top_bar() -> Control:
	return _bar_panel

## The time controls' buttons by multiplier, for tests.
func speed_buttons() -> Dictionary:
	return _time_controls.speed_buttons()

## The calendar, for tests.
func calendar() -> SeasonCalendar:
	return _calendar

## Whether the Enter / Escape hint line or the on-screen buttons are showing, by the device.
func _refresh_build_controls() -> void:
	_build_keys_label.visible = _build_open and not _profile.touch
	_build_buttons.visible = _build_open and _profile.touch

func _build_bar() -> void:
	_bar_panel = PanelContainer.new()
	_bar_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_corner_radius_all(PANEL_CORNER_RADIUS)
	style.set_content_margin_all(PANEL_PADDING)
	_bar_panel.add_theme_stylebox_override("panel", style)
	_bar_panel.grow_vertical = Control.GROW_DIRECTION_END
	_bar_panel.hide()
	add_child(_bar_panel)
	# A flow, not a box: one row at 100% text, and it wraps rather than overflows at the larger steps.
	_bar_row = HFlowContainer.new()
	_bar_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_row.add_theme_constant_override("h_separation", BAR_SEPARATION)
	_bar_row.add_theme_constant_override("v_separation", STACK_SEPARATION)
	_bar_panel.add_child(_bar_row)
	_bar_spacer = Control.new()
	_bar_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL

# Reparent the clock, speeds, milestone, budget and Menu into the bar, or back to their corner stacks.
func _move_to_bar(on: bool) -> void:
	if on == (_calendar.get_parent() == _bar_row):
		return
	if on:
		_donation_label.hide()
		for node: Control in [_calendar, _time_controls, _milestone_track]:
			node.reparent(_bar_row, false)
			node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_bar_row.add_child(_bar_spacer)
		for node: Control in [_budget_label, _menu_button]:
			node.reparent(_bar_row, false)
			node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	else:
		_bar_row.remove_child(_bar_spacer)
		var order: Array[Node] = [_calendar, _time_controls, _milestone_track]
		for i in order.size():
			(order[i] as Control).size_flags_vertical = Control.SIZE_FILL
			order[i].reparent(_clock_stack, false)
			_clock_stack.move_child(order[i], i)
		_budget_label.size_flags_vertical = Control.SIZE_FILL
		_menu_button.size_flags_vertical = Control.SIZE_FILL
		_budget_label.reparent(_resource_stack, false)
		_resource_stack.move_child(_budget_label, 0)
		_menu_button.reparent(_resource_stack, false)

func _make_button(text: String, pressed_signal: Signal) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE   # Enter confirms a build; a focused button must not steal it
	button.pressed.connect(func() -> void: pressed_signal.emit())
	return button

func _on_time_controls_speed_selected(multiplier: float) -> void:
	time_speed_selected.emit(multiplier)

func _on_hint_button_pressed() -> void:
	clear_hint()
	hint_dismissed.emit()

func _add_label(color: Color, parent: Control) -> Label:
	var label := Label.new()
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

# One zone: a mouse-ignoring backing panel pinned to a corner, holding a stack.
# The preset runs before the stack has children, so it pins the corner at a
# zero-size panel; the grow directions then keep that corner on its margin
# however big the contents make the panel.
func _add_zone(preset: Control.LayoutPreset) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_COLOR
	style.set_corner_radius_all(PANEL_CORNER_RADIUS)
	style.set_content_margin_all(PANEL_PADDING)
	panel.add_theme_stylebox_override("panel", style)
	panel.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, int(STACK_MARGIN))
	var at_right := preset == Control.PRESET_TOP_RIGHT or preset == Control.PRESET_BOTTOM_RIGHT
	var at_bottom := preset == Control.PRESET_BOTTOM_LEFT or preset == Control.PRESET_BOTTOM_RIGHT
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN if at_right else Control.GROW_DIRECTION_END
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN if at_bottom else Control.GROW_DIRECTION_END
	add_child(panel)
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", STACK_SEPARATION)
	panel.add_child(stack)
	return stack

## The toast panel shows only while some toast in it is visible.
func _refresh_toast_panel() -> void:
	var any_toast := false
	for child: Node in _toast_stack.get_children():
		if (child as Control).visible:
			any_toast = true
	_toast_panel.visible = any_toast

func _set_font_size(label: Label, base: int) -> void:
	label.add_theme_font_size_override("font_size", TextScale.size(base))

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	apply_text_scale()

## Mirror a Debug-logged message on screen; fades over MESSAGE_FADE_SECONDS.
func show_message(text: String) -> void:
	_message_label.text = text
	_message_label.modulate.a = 1.0
	_message_label.show()
	_message_timer = MESSAGE_FADE_SECONDS
	_refresh_toast_panel()

## The coalesced crossing-success cue: icon + "+N crossed safely", distinct
## from show_message so it reads as an event, not just the latest log line.
func show_crossing_cue(count: int) -> void:
	_cue_label.text = "+%d crossed safely" % count
	_cue_icon.modulate.a = 1.0
	_cue_label.modulate.a = 1.0
	_cue_row.show()
	_cue_timer = CUE_FLASH_SECONDS
	_refresh_toast_panel()

## Show the current balance; call on every `budget_changed`.
func set_budget(balance: int) -> void:
	_budget_label.text = "Budget: $%d" % balance

## Show the most recent donation; call on `donation_received`. A zero amount
## (a fresh game, or a save with no donation yet) keeps the label hidden.
func set_last_donation(amount: int) -> void:
	_donation_label.visible = amount > 0 and not _profile.compact   # the phone bar has no room for it
	_donation_label.text = "Last donation: $%d" % amount

func _process(delta: float) -> void:
	if _milestone_timer > 0.0:
		_milestone_timer = maxf(_milestone_timer - delta, 0.0)
		_milestone_label.modulate.a = _milestone_timer / MilestoneTrack.BANNER_FADE_SECONDS
		if _milestone_timer == 0.0:
			_milestone_label.hide()
	if _message_timer > 0.0:
		_message_timer = maxf(_message_timer - delta, 0.0)
		_message_label.modulate.a = _message_timer / MESSAGE_FADE_SECONDS
		if _message_timer == 0.0:
			_message_label.hide()
	if _cue_timer > 0.0:
		_cue_timer = maxf(_cue_timer - delta, 0.0)
		var a := _cue_timer / CUE_FLASH_SECONDS
		_cue_icon.modulate.a = a
		_cue_label.modulate.a = a
		if _cue_timer == 0.0:
			_cue_row.hide()
	_refresh_toast_panel()
