## Location-confirmation panel for crossing selection: shows the selected
## segment, remaining budget, and a one-line connectivity note, with Confirm /
## Cancel actions (crossing-location-selection PRD rules 10–14). Confirm passes
## the exact (segment, sub_area) on to the construction step; Cancel (or a click
## outside the panel — the resolved click-outside decision) returns to
## hover-selection; leaving selection mode closes the panel silently. The budget
## gate is display-only until the Phase 3 economy lands (roadmap).
class_name ConfirmPanel
extends Control

signal confirmed(segment_id: String, sub_area_id: int)
signal cancelled()

const PANEL_MIN_SIZE := Vector2(320.0, 180.0)
## Clear space kept between the box and every reserved HUD / header rectangle,
## and between the box and the window edge. Wider than any font difference
## between the headless fallback font and the real one (ATT-184).
const ZONE_MARGIN := 16.0
const NO_CROSSINGS_TEXT := "No crossings here yet"
const CROSSINGS_TEXT := "Crossings here: %d"
const GATE_NOTE_TEXT := "Insufficient budget for any crossing — you can keep browsing locations."

var is_open := false

var _segment: Dictionary = {}
var _panel_box: PanelContainer
var _segment_label: Label
var _budget_label: Label
var _note_label: Label
var _crossing_count_label: Label
var _gate_label: Label
var _title_label: Label
var _confirm_button: Button
var _cancel_button: Button
var _can_confirm := false
var _profile := PhoneLayout.Profile.new()
var _reserved_zones: Callable

func _init() -> void:
	_build_ui()
	hide()

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)

## Re-size every text and the box minimum from TextScale's current step. Labels
## wrap and _reposition() keeps the box inside the window, so the buttons stay on screen.
func apply_text_scale() -> void:
	_panel_box.custom_minimum_size = PANEL_MIN_SIZE * TextScale.factor()
	if _profile.compact:
		_panel_box.custom_minimum_size.x = _sheet_width()
	_set_font_size(_title_label, TextScale.BODY)
	_set_font_size(_segment_label, TextScale.BODY)
	_set_font_size(_budget_label, TextScale.BODY)
	_set_font_size(_note_label, TextScale.SMALL)
	_set_font_size(_crossing_count_label, TextScale.SMALL)
	_set_font_size(_gate_label, TextScale.SMALL)
	_set_font_size(_confirm_button, TextScale.BODY)
	_set_font_size(_cancel_button, TextScale.BODY)

## Present the panel for a selected segment record (segments.json shape),
## showing the player's remaining budget. `min_crossing_cost` drives the budget
## gate: below it, Confirm is disabled with an explanatory note (PRD rule 14).
## `crossing_count` is the number of completed crossings already on the segment,
## supplied by the caller so the panel needs no reference to the simulation.
func open(segment: Dictionary, budget: int, min_crossing_cost: int, crossing_count: int = 0) -> void:
	_segment = segment
	is_open = true
	_can_confirm = budget >= min_crossing_cost
	_segment_label.text = String(segment.get("label", segment.get("id", "?")))
	_budget_label.text = "Budget remaining: $%d" % budget
	_note_label.text = String(segment.get("connectivity_note", ""))
	_crossing_count_label.text = NO_CROSSINGS_TEXT if crossing_count <= 0 \
			else CROSSINGS_TEXT % crossing_count
	_gate_label.visible = not _can_confirm
	_confirm_button.disabled = not _can_confirm
	show()
	_reposition()

## Whether the budget gate allows confirmation.
func can_confirm() -> bool:
	return _can_confirm

## Commit the selection: emits the exact (segment_id, sub_area_id) for the
## construction step and closes selection (PRD rule 11). No-op when gated.
func confirm() -> bool:
	if not is_open or not _can_confirm:
		return false
	var segment_id := String(_segment["id"])
	var sub_area_id := int(_segment["sub_area_id"])
	close()
	confirmed.emit(segment_id, sub_area_id)
	if is_inside_tree():
		var bus := get_node_or_null("/root/EventBus")
		if bus:
			bus.location_confirmed.emit(segment_id, sub_area_id)
	return true

## Dismiss and return to hover-selection mode; the overlay stays active
## (PRD rule 12). Not the Escape path — that exits selection mode entirely.
func cancel() -> void:
	if not is_open:
		return
	close()
	cancelled.emit()

## Hide without emitting: used when selection mode itself ends (Escape or
## zoom-out), where the controller already owns the exit semantics.
func close() -> void:
	is_open = false
	_segment = {}
	hide()

## Hand the panel the rectangles it must stay clear of (the HUD's clock and
## budget panels, the map header zone): `zones() -> Array[Rect2]` in screen
## pixels. The HUD draws on a layer above this one, so the box centres when it
## can and drops below whatever it would otherwise sit under.
func attach_reserved_zones(zones: Callable) -> void:
	_reserved_zones = zones
	_reposition()

## Subscribe to a WorldSelectController so the panel can never outlive the
## selection state it belongs to (PRD rule 13).
func attach(controller: WorldSelectController) -> void:
	controller.selection_mode_exited.connect(_on_world_select_controller_selection_mode_exited)
	controller.segment_mode_exited.connect(_on_world_select_controller_segment_mode_exited)

# The HUD panels resize a frame after a text-scale change, so re-place each frame.
func _process(_delta: float) -> void:
	if is_open:
		_reposition()

## Fit the panel to the device (C46): below the breakpoint it is a bottom sheet, full width inside
## the safe area, instead of a box in the middle of the map.
func set_layout(profile: PhoneLayout.Profile) -> void:
	_profile = profile
	if profile.compact:
		var style := PhoneLayout.sheet_style()
		style.set_content_margin_all(ZONE_MARGIN)
		_panel_box.add_theme_stylebox_override("panel", style)
	else:
		_panel_box.remove_theme_stylebox_override("panel")
	apply_text_scale()
	if is_open:
		_reposition()

## The panel box, for tests.
func panel_box() -> Control:
	return _panel_box

## Confirm and Cancel, for tests.
func buttons() -> Array[Button]:
	return [_confirm_button, _cancel_button]

func _sheet_width() -> float:
	var view := get_viewport_rect().size if is_inside_tree() else size
	return maxf(PANEL_MIN_SIZE.x, view.x - _profile.insets.left - _profile.insets.right - 2.0 * ZONE_MARGIN)

# A bottom sheet: the full width inside the safe area, resting on its bottom edge.
func _reposition_sheet() -> void:
	var view := get_viewport_rect().size if is_inside_tree() else size
	_panel_box.custom_minimum_size.x = _sheet_width()
	_panel_box.reset_size()
	var box_size := _panel_box.get_combined_minimum_size().max(_panel_box.size)
	_panel_box.position = Vector2(
		_profile.insets.left + ZONE_MARGIN,
		maxf(0.0, view.y - box_size.y - _profile.insets.bottom - ZONE_MARGIN))

# Centre the box in the window; if that meets a reserved rectangle (plus the
# margin), move it down below that rectangle, then keep it inside the window.
func _reposition() -> void:
	if _profile.compact:
		_reposition_sheet()
		return
	_panel_box.reset_size()
	var box_size := _panel_box.get_combined_minimum_size().max(_panel_box.size)
	var view := get_viewport_rect().size if is_inside_tree() else size
	var zones: Array = []
	if _reserved_zones.is_valid():
		zones = _reserved_zones.call()
	var top := (view.y - box_size.y) * 0.5
	var left := (view.x - box_size.x) * 0.5
	for _pass: int in zones.size():
		var moved := false
		var rect := Rect2(Vector2(left, top), box_size)
		for zone: Rect2 in zones:
			if rect.intersects(zone.grow(ZONE_MARGIN)):
				top = zone.end.y + ZONE_MARGIN
				moved = true
				rect = Rect2(Vector2(left, top), box_size)
		if not moved:
			break
	top = minf(top, view.y - box_size.y - ZONE_MARGIN)
	left = clampf(left, 0.0, maxf(0.0, view.x - box_size.x))
	_panel_box.position = Vector2(left, maxf(top, 0.0))

func _on_world_select_controller_selection_mode_exited() -> void:
	close()

func _on_world_select_controller_segment_mode_exited() -> void:
	close()

# A click anywhere outside the panel box closes it, equivalent to Cancel (the
# resolved click-outside decision). Only mouse clicks are captured; keyboard
# and edge-scroll panning pass through untouched.
func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		var box := Rect2(_panel_box.position, _panel_box.size)
		if not box.has_point(event.position):
			cancel()
			accept_event()

func _set_font_size(control: Control, base: int) -> void:
	control.add_theme_font_size_override("font_size", TextScale.size(base))

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	apply_text_scale()

func _on_confirm_button_pressed() -> void:
	confirm()

func _on_cancel_button_pressed() -> void:
	cancel()

# --- construction ------------------------------------------------------------

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP     # catch outside-clicks while open

	_panel_box = PanelContainer.new()
	_panel_box.custom_minimum_size = PANEL_MIN_SIZE
	_panel_box.set_anchors_preset(Control.PRESET_TOP_LEFT)   # placed by _reposition()
	add_child(_panel_box)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	_panel_box.add_child(column)

	_title_label = Label.new()
	_title_label.text = "Build a crossing here?"
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_title_label)

	_segment_label = Label.new()
	_segment_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_segment_label)

	_budget_label = Label.new()
	_budget_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_budget_label)

	_note_label = Label.new()
	_note_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_note_label)

	_crossing_count_label = Label.new()
	_crossing_count_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_crossing_count_label)

	_gate_label = Label.new()
	_gate_label.text = GATE_NOTE_TEXT
	_gate_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gate_label.visible = false
	column.add_child(_gate_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)

	_confirm_button = Button.new()
	_confirm_button.text = "Confirm"
	_confirm_button.pressed.connect(_on_confirm_button_pressed)
	buttons.add_child(_confirm_button)

	_cancel_button = Button.new()
	_cancel_button.text = "Cancel"
	_cancel_button.pressed.connect(_on_cancel_button_pressed)
	buttons.add_child(_cancel_button)

	apply_text_scale()
