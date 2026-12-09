## Modal Info panel: lists the three information products for the loaded sub-area, buys one, and shows each bought layer.
class_name InformationPanel
extends BaseScreen

signal closed()

const TITLE := "Information — Bow Valley"
const CLOSE_HINT := "{Up/Down choose · Enter buy · I or Escape close|Tap Buy to buy and Close to leave}"
const PRODUCTS: Array = [
	{ "id": InformationManager.HABITAT_ASSESSMENT, "title": "Habitat assessment" },
	{ "id": InformationManager.POPULATION_SURVEY, "title": "Population survey" },
	{ "id": InformationManager.CORRIDOR_STUDY, "title": "Corridor study" },
]
const CORRIDOR_SCOPE_LINE := "Covers the time since the session started or loaded."
const UNKNOWN_POPULATION := "unknown"
const NO_CORRIDOR_DATA := "no data"
## Marks a surveyed species that is away for the season; its counts still show.
const AWAY_MARK := "away"
const SELECTION_MARK := "> "
const NO_MARK := "  "
const PANEL_MARGIN := 48.0
const DISABLED_COLOR := Color(0.55, 0.55, 0.55)
const ENABLED_COLOR := Color(1.0, 1.0, 1.0)
const CLOSE_LABEL := "Close"
const BUY_LABEL := "Buy"
const SHEET_BUTTON_SEPARATION := 8
## On a phone the panel is a bottom sheet: this much of the screen's height stays clear above it.
const SHEET_TOP_FRACTION := 0.12
## Dimmer than the desktop backdrop, so the map still shows above the sheet.
const SHEET_BACKDROP_COLOR := Color(0.05, 0.08, 0.06, 0.6)
const BACKDROP_COLOR := Color(0.05, 0.08, 0.06, 0.94)

var is_open := false
var selected: int = 0
## The outcome of the last Enter, shown under the products.
var status_text := ""

var _info: InformationManager
var _economy: EconomyManager
var _area_id: int = 0
var _title_label: Label
var _budget_label: Label
var _product_labels: Array[Label] = []
var _status_label: Label
var _body: RichTextLabel
var _hint_label: Label
var _profile := PhoneLayout.Profile.new()
var _margin: MarginContainer
var _backdrop: ColorRect
var _sheet: Panel
var _close_button: Button
var _buy_buttons: Array[Button] = []

## Bind the manager and economy of the loaded world. Call again after a load, which
## replaces both.
func setup(info: InformationManager, economy: EconomyManager, area_id: int) -> void:
	_info = info
	_economy = economy
	_area_id = area_id
	selected = 0
	status_text = ""
	refresh()

func _ready() -> void:
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)

## Re-size every text in the panel from TextScale's current step.
func apply_text_scale() -> void:
	_set_font_size(_title_label, TextScale.TITLE)
	_set_font_size(_budget_label, TextScale.BODY)
	for row: Label in _product_labels:
		_set_font_size(row, TextScale.BODY)
	_set_font_size(_status_label, TextScale.BODY)
	_body.add_theme_font_size_override("normal_font_size", TextScale.size(TextScale.BODY))
	_set_font_size(_hint_label, TextScale.SMALL)
	for button: Button in [_close_button] + _buy_buttons:
		button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))

## Fit the panel to the device (C46): touch devices get Buy and Close buttons; a phone gets a
## bottom sheet inside the safe area, with the dimmed map above it (tap there to close).
func set_layout(profile: PhoneLayout.Profile) -> void:
	_profile = profile
	_close_button.visible = profile.touch
	for button: Button in _buy_buttons:
		button.visible = profile.touch
	_hint_label.visible = not profile.touch
	if profile.compact:
		var top := get_viewport_rect().size.y * SHEET_TOP_FRACTION if is_inside_tree() \
				else size.y * SHEET_TOP_FRACTION
		_set_margins(profile.insets.left + PANEL_MARGIN / 2.0, top + profile.insets.top,
				profile.insets.right + PANEL_MARGIN / 2.0, profile.insets.bottom + PANEL_MARGIN / 2.0)
		_sheet.offset_left = profile.insets.left
		_sheet.offset_right = -profile.insets.right
		_sheet.offset_top = top
	else:
		_set_margins(PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN)
	_sheet.visible = profile.compact
	_backdrop.color = SHEET_BACKDROP_COLOR if profile.compact else BACKDROP_COLOR
	apply_text_scale()

## The Close button, the Buy buttons and the sheet margins, for tests.
func close_button() -> Button:
	return _close_button

func buy_buttons() -> Array[Button]:
	return _buy_buttons

func sheet_top() -> float:
	return float(_margin.get_theme_constant("margin_top"))

## Show the panel with the selection back on the first product.
func open() -> void:
	if is_open:
		return
	is_open = true
	selected = 0
	status_text = ""
	refresh()
	show()

func close() -> void:
	if not is_open:
		return
	is_open = false
	hide()
	closed.emit()

## Move the selection by `step`, stopping at the first and last product.
func move_selection(step: int) -> void:
	selected = clampi(selected + step, 0, PRODUCTS.size() - 1)
	refresh()

## Buy the selected product. Disabled products charge nothing. Returns whether it was bought.
func buy_selected() -> bool:
	var product: String = String(PRODUCTS[selected]["id"])
	var title: String = String(PRODUCTS[selected]["title"])
	if _info.holds(product, _area_id):
		status_text = "%s is already held." % title
	elif not _can_afford(product):
		status_text = "Not enough budget for %s." % title
	elif _info.purchase(product, _area_id):
		status_text = "Bought %s for $%d." % [title, _info.cost_of(product)]
		refresh()
		return true
	else:
		status_text = "%s could not be bought." % title
	refresh()
	return false

## Whether the product at `index` can be bought now: not held and affordable.
func is_product_enabled(index: int) -> bool:
	var product: String = String(PRODUCTS[index]["id"])
	return not _info.holds(product, _area_id) and _can_afford(product)

## The row text for the product at `index`: marker, name, price and bought state.
func product_row_text(index: int) -> String:
	var product: String = String(PRODUCTS[index]["id"])
	var state := "bought" if _info.holds(product, _area_id) else "not bought"
	return "%s%s — $%d — %s" % [
		SELECTION_MARK if index == selected else NO_MARK,
		PRODUCTS[index]["title"], _info.cost_of(product), state]

func budget_text() -> String:
	return "Budget: $%d" % _economy.budget

## The patch and corridor sections for what is held. Patches are numbered by size,
## largest first, identically for every layer; a layer not held shows as unknown.
func details_text() -> String:
	var overview: Array = _info.patch_overview(_area_id)
	var habitat: Dictionary = _by_patch(_info.layer(InformationManager.HABITAT_ASSESSMENT, _area_id))
	var has_population: bool = _info.holds(InformationManager.POPULATION_SURVEY, _area_id)
	var population: Dictionary = _by_patch(_info.layer(InformationManager.POPULATION_SURVEY, _area_id))
	var lines: PackedStringArray = []
	for patch: Dictionary in overview:
		lines.append("Patch %d: %s patch, %d tiles" % [
			patch["number"], patch["biome"], patch["tile_count"]])
		if habitat.has(patch["patch_id"]):
			var exact: Dictionary = habitat[patch["patch_id"]]
			lines.append("    Habitat: %s — quality %.1f of 100 over %d tiles" % [
				exact["band"], float(exact["quality"]), int(exact["tile_count"])])
		else:
			lines.append("    Habitat: %s" % patch["band"])
		lines.append("    Population: " + _population_text(
				has_population, population.get(patch["patch_id"], {})))
		lines.append("")
	lines.append("Corridors")
	lines.append_array(_corridor_lines())
	return "\n".join(lines)

## Redraw the rows, budget and details from the current state.
func refresh() -> void:
	if _info == null or _body == null:
		return
	_budget_label.text = budget_text()
	for i in PRODUCTS.size():
		_product_labels[i].text = product_row_text(i)
		_product_labels[i].add_theme_color_override("font_color",
				ENABLED_COLOR if is_product_enabled(i) else DISABLED_COLOR)
		_buy_buttons[i].disabled = not is_product_enabled(i)
	_status_label.text = status_text
	_body.text = details_text()

func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if not (event is InputEventKey and event.pressed):
		return
	var key := event as InputEventKey
	match key.keycode:
		KEY_ESCAPE, KEY_I:
			if not key.echo:
				close()
		KEY_UP:
			move_selection(-1)
		KEY_DOWN:
			move_selection(1)
		KEY_ENTER, KEY_KP_ENTER:
			if not key.echo:
				buy_selected()
		_:
			return   # not ours; Main's modal guard still swallows it
	if is_inside_tree():   # no viewport when built bare in tests
		get_viewport().set_input_as_handled()

## A tap on the dimmed map above the bottom sheet closes it, as Escape does.
func _gui_input(event: InputEvent) -> void:
	if not is_open or not _profile.compact:
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT and event.position.y < sheet_top():
		close()
		accept_event()

func _on_buy_button_pressed(index: int) -> void:
	selected = index
	buy_selected()

func _make_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE   # Enter buys the selected row; a focused button must not steal it
	button.visible = false
	return button

func _set_margins(left: float, top: float, right: float, bottom: float) -> void:
	_margin.add_theme_constant_override("margin_left", int(left))
	_margin.add_theme_constant_override("margin_top", int(top))
	_margin.add_theme_constant_override("margin_right", int(right))
	_margin.add_theme_constant_override("margin_bottom", int(bottom))

func _set_font_size(label: Label, base: int) -> void:
	label.add_theme_font_size_override("font_size", TextScale.size(base))

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	apply_text_scale()

func _can_afford(product: String) -> bool:
	return _economy.can_afford(_info.cost_of(product))

func _by_patch(layer: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for record: Dictionary in layer.get("patches", []):
		out[record["patch_id"]] = record
	return out

func _population_text(has_population: bool, record: Dictionary) -> String:
	if not has_population:
		return UNKNOWN_POPULATION
	if record.is_empty():
		return "none resident"
	var parts: PackedStringArray = []
	for species: Dictionary in record["species"]:
		var state: String = String(species["trend"])
		if bool(species.get("away", false)):
			state += ", " + AWAY_MARK
		parts.append("%s %d (%s)" % [species["species_id"], int(species["count"]), state])
	return ", ".join(parts)

func _corridor_lines() -> PackedStringArray:
	if not _info.holds(InformationManager.CORRIDOR_STUDY, _area_id):
		return PackedStringArray(["    " + NO_CORRIDOR_DATA])
	var lines: PackedStringArray = ["    " + CORRIDOR_SCOPE_LINE]
	var hotspots: Array = _info.layer(InformationManager.CORRIDOR_STUDY, _area_id).get("hotspots", [])
	if hotspots.is_empty():
		lines.append("    No deaths recorded on hazardous tiles.")
	for spot: Dictionary in hotspots:
		var tile: Vector2i = spot["tile"]
		lines.append("    Tile (%d, %d): %d deaths in %d attempts" % [
			tile.x, tile.y, int(spot["deaths"]), int(spot["attempts"])])
	return lines

func _build_ui() -> void:
	# STOP, not IGNORE: while open this sits over live gameplay and must not let
	# clicks fall through to the world beneath it.
	mouse_filter = Control.MOUSE_FILTER_STOP

	_backdrop = ColorRect.new()
	_backdrop.color = BACKDROP_COLOR
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE   # taps are read in _gui_input
	add_child(_backdrop)

	# The phone's bottom sheet: a lighter card from `sheet_top` down. Hidden on a desktop.
	_sheet = Panel.new()
	_sheet.add_theme_stylebox_override("panel", PhoneLayout.sheet_style())
	_sheet.set_anchors_preset(Control.PRESET_FULL_RECT)
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sheet.hide()
	add_child(_sheet)

	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_margins(PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN)
	add_child(_margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_margin.add_child(column)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", int(PANEL_MARGIN / 2.0))
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(header)

	_title_label = Label.new()
	_title_label.text = TITLE
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	# Touch twin of I / Escape. Hidden on a keyboard-only device, where the hint line says it.
	_close_button = _make_button(CLOSE_LABEL)
	_close_button.pressed.connect(close)
	header.add_child(_close_button)

	_budget_label = Label.new()
	column.add_child(_budget_label)

	for index in PRODUCTS.size():
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", SHEET_BUTTON_SEPARATION)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_child(line)
		var row := Label.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(row)
		_product_labels.append(row)
		# Touch twin of Up / Down / Enter: picking a row and buying it in one tap.
		var buy := _make_button(BUY_LABEL)
		buy.pressed.connect(_on_buy_button_pressed.bind(index))
		line.add_child(buy)
		_buy_buttons.append(buy)

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status_label)

	_body = RichTextLabel.new()
	_body.bbcode_enabled = false
	_body.scroll_active = true
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# No minimum height: the body gives way to the rows and hint at large steps.
	_body.custom_minimum_size = Vector2.ZERO
	column.add_child(_body)

	_hint_label = Label.new()
	_hint_label.text = InputWording.pick(CLOSE_HINT)
	_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_hint_label)

	apply_text_scale()
	hide()
