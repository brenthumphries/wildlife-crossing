## The pause menu (C46): the on-screen twin of the F-keys and the text-size keys: Save, Load, text size, credits and the two minigames.
class_name PauseMenu
extends BaseScreen

## Resume, or any way out of the menu.
signal closed()
## An entry was picked; `action` is one of ACTIONS' ids. Main does the work.
signal action_pressed(action: String)

const TITLE := "Paused"
const RESUME_LABEL := "Resume"
## Entry id, label. Each is the on-screen twin of the key named in the comment.
const ACTIONS: Array = [
	["save", "Save"],                       # F5
	["load", "Load"],                       # F9
	["text_smaller", "Text smaller"],       # Ctrl+-
	["text_larger", "Text larger"],         # Ctrl+=
	["text_reset", "Text 100%"],            # Ctrl+0
	["credits", "Credits"],                 # F1
	["telemetry", "Signal Chase"],          # F2
	["snowpack", "Snowpack Survey"],        # F3
	["tutorial", "Tutorial crossing"],      # B
]
const COLUMNS := 2
## On a phone the menu is three across, so it fits the screen's short side.
const COMPACT_COLUMNS := 3
const GRID_SEPARATION := 12
const BACKDROP_COLOR := Color(0.05, 0.08, 0.06, 0.88)
const PANEL_PADDING := 24

var is_open := false

var _profile := PhoneLayout.Profile.new()
var _title_label: Label
var _resume_button: Button
var _buttons: Dictionary = {}   # action id -> Button
var _panel: PanelContainer
var _center: CenterContainer
var _margin: MarginContainer
var _grid: GridContainer

func _build_ui() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP   # a modal over live gameplay

	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP_COLOR
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)

	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_margin)
	_center = CenterContainer.new()
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(_center)

	_panel = PanelContainer.new()
	var style := PhoneLayout.sheet_style()
	style.set_corner_radius_all(PhoneLayout.SHEET_CORNER_RADIUS)
	_panel.add_theme_stylebox_override("panel", style)
	_center.add_child(_panel)
	var padding := MarginContainer.new()
	PhoneLayout.set_margins(padding, PANEL_PADDING, PANEL_PADDING, PANEL_PADDING, PANEL_PADDING)
	_panel.add_child(padding)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", GRID_SEPARATION)
	padding.add_child(column)

	_title_label = Label.new()
	_title_label.text = TITLE
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title_label)

	_resume_button = PhoneLayout.touch_button(RESUME_LABEL)
	_resume_button.pressed.connect(close)
	column.add_child(_resume_button)

	var grid := GridContainer.new()
	_grid = grid
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", GRID_SEPARATION)
	grid.add_theme_constant_override("v_separation", GRID_SEPARATION)
	column.add_child(grid)
	for entry: Array in ACTIONS:
		var button := PhoneLayout.touch_button(String(entry[1]))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_action_button_pressed.bind(String(entry[0])))
		grid.add_child(button)
		_buttons[String(entry[0])] = button

	apply_text_scale()
	hide()

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)

## Re-size every text from TextScale's current step.
func apply_text_scale() -> void:
	_title_label.add_theme_font_size_override("font_size", TextScale.size(TextScale.TITLE))
	_resume_button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))
	for button: Button in _buttons.values():
		button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))

## Keep the menu inside the safe area.
func set_layout(profile: PhoneLayout.Profile) -> void:
	_profile = profile
	_grid.columns = COMPACT_COLUMNS if profile.compact else COLUMNS
	PhoneLayout.set_margins(_margin, profile.insets.left, profile.insets.top,
			profile.insets.right, profile.insets.bottom)

func open() -> void:
	if is_open:
		return
	is_open = true
	show()

func close() -> void:
	if not is_open:
		return
	is_open = false
	hide()
	closed.emit()

## The entry buttons by action id, for tests and for Main's twin table.
func buttons() -> Dictionary:
	return _buttons

func resume_button() -> Button:
	return _resume_button

func _on_action_button_pressed(action: String) -> void:
	action_pressed.emit(action)

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	apply_text_scale()
