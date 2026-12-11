## Snowpack Survey: the snow-pit minigame overlay (minigame-ideas Batch 2
## item 5). The player has dug a pit at a candidate wolverine natal-den site
## and reads it with three field tools — a probe for total depth, a crystal
## card for grain type, a hand-hardness test — one layer at a time, then
## calls the site viable, marginal or not viable. On submit the whole profile
## is revealed and each denning criterion is laid out pass or fail beside
## the player's call. A wrong call is met with the reasoning, never a loss.
## All snow logic lives in `SnowpackProfile`; this script only draws and
## handles input.
##
## The pit is drawn with `_draw()` primitives and Labels — no scene, art or
## font — following `TelemetryMinigame` and `CreditsScreen`. Grain type is a
## hatch pattern in the field-book (IACS) symbols, not a colour: snow is
## white, and a six-colour pit would collide with what the data axis means
## everywhere else. Opened by `Main` on SNOWPACK_KEY onto its own
## CanvasLayer; `Main` treats it as modal while `is_open`.
class_name SnowpackMinigame
extends BaseScreen

signal closed()
signal verdict_submitted(player_verdict: SnowpackProfile.Verdict,
		true_verdict: SnowpackProfile.Verdict)

enum Tool { PROBE, CRYSTAL_CARD, HARDNESS_TEST }

# --- tuning ---------------------------------------------------------------------------
## Spacing of the grain-symbol hatch grid inside an examined layer, px.
@export var hatch_spacing_px := 14.0
## Half-size of a single hatch symbol, px.
@export var hatch_symbol_half_px := 3.0

# --- palette (art-direction §2) ---------------------------------------------------------
const PARCHMENT := Color("#F3EAD8")
const SNOW := Color("#E8EEF2")
const SNOW_BLUE_TINGE := Color("#C9DBE6")
const ALPINE_ROCK := Color("#8A8E97")
const FOREST_DEEP := Color("#2E4A36")
const GOLD := Color("#D8A93C")
const LOCKED_GREY := Color("#6B6E73")
## Field-book ink for hatch symbols, ruler ticks and hardness codes.
const INK := Color("#2E4A36")
## The orange→teal data axis, used only for the result banding: not viable
## sits at the fragmented end, viable at the connected end.
const DATA_AXIS: Array[Color] = [
	Color("#E08A3C"), Color("#D9A85C"), Color("#8FB07A"), Color("#2E8B8B"),
]
const BACKDROP_COLOR := Color(0.05, 0.08, 0.06, 0.94)
const VERDICT_RAMP_POSITION := {
	SnowpackProfile.Verdict.NOT_VIABLE: 0.0,
	SnowpackProfile.Verdict.MARGINAL: 0.5,
	SnowpackProfile.Verdict.VIABLE: 1.0,
}

# --- layout --------------------------------------------------------------------------------
const PANEL_MARGIN := 32.0
const COLUMN_GAP := 24.0
const PIT_STRETCH := 0.55
const SIDEBAR_STRETCH := 0.45
const SIDEBAR_SEPARATION := 10
const BUTTON_SEPARATION := 8
const PIT_PADDING := 20.0
const RULER_WIDTH := 44.0
const RULER_TICK_MINOR_CM := 10.0
const RULER_TICK_MAJOR_CM := 50.0
const RULER_TICK_MINOR_PX := 5.0
const RULER_TICK_MAJOR_PX := 10.0
const RULER_LABEL_OFFSET := Vector2(-30.0, 4.0)
const GROUND_BAR_HEIGHT := 8.0
const PIT_WALL_WIDTH := 2.0
const LAYER_BOUNDARY_WIDTH := 1.5
const HATCH_LINE_WIDTH := 1.2
const ICE_LENS_BAR_MAX_PX := 4.0
const HARDNESS_CODE_INSET := Vector2(-28.0, 0.0)
const THICKNESS_LABEL_INSET := Vector2(6.0, 0.0)
const LEGEND_HEIGHT := 128.0
## Minimums at step 1.0; the legend grows past them to fit the small font and the longest grain name.
const LEGEND_ROW_HEIGHT := 18.0
const LEGEND_COLUMN_WIDTH := 150.0
const LEGEND_SYMBOL_OFFSET := Vector2(10.0, 0.0)
const LEGEND_TEXT_OFFSET_X := 24.0
## Air around each legend entry, in px at step 1.0: between rows, and after a name before the next column.
const LEGEND_ROW_PAD := 4.0
const LEGEND_COLUMN_PAD := 16.0
const LEGEND_COLUMNS := 2
const BANNER_HEIGHT := 30.0
const BANNER_TEXT_OFFSET := Vector2(10.0, 0.0)
const CIRCLE_SEGMENTS := 12

# --- copy --------------------------------------------------------------------------------------
const TITLE_TEXT := "Snowpack Survey — wolverine den site"
const INTRO_TEXT := "You have dug a pit at a candidate natal-den site. Read the " \
		+ "layers with the three tools, then judge whether this snow will hold a " \
		+ "den — and still be here in May."
## On-screen twins of the 1 / 2 / 3, R and Escape keys; the verdict buttons already twin V / M / N.
const TOUCH_ACTIONS: Array = [
	["probe", "Probe"], ["crystal_card", "Crystal card"], ["hardness_test", "Hardness"],
	["new_site", "New site"], ["close", "Close"],
]
## Panel margin on a phone, in logical px: the safe-area inset is added to it.
const PHONE_MARGIN := 16.0
const CONTROLS_TEXT := "{1 probe · 2 crystal card · 3 hardness test · click the pit to " \
		+ "apply · V/M/N or the buttons to call it · R new site · Esc close|Tap a tool, tap the pit to " \
		+ "apply it, then tap a verdict button · New site and Close are below}"
const PROFILE_REVEALED_TEXT := "Profile revealed. {R for a new site, Esc to close.|Tap New site or Close.}"
const TOOL_NAMES := {
	Tool.PROBE: "Probe — reveals total depth",
	Tool.CRYSTAL_CARD: "Crystal card — reveals a layer's grain type",
	Tool.HARDNESS_TEST: "Hand-hardness test — reveals a layer's hardness",
}
const CRITERION_TITLES := {
	SnowpackProfile.CRITERION_DEPTH: "Depth",
	SnowpackProfile.CRITERION_STRUCTURE: "Structure",
	SnowpackProfile.CRITERION_PERSISTENCE: "Persistence",
}
const CRITERION_ORDER: Array[String] = [
	SnowpackProfile.CRITERION_DEPTH, SnowpackProfile.CRITERION_STRUCTURE,
	SnowpackProfile.CRITERION_PERSISTENCE,
]
const PASS_MARK := "✓"
const FAIL_MARK := "✗"
## Why spring snow, not winter snow, is the limiting factor. Shown with every
## result, right or wrong.
const DENNING_NOTE := "Wolverine kits are born in late winter and stay in the natal " \
		+ "den — a tunnel and chamber dug into the snow — until spring. So the " \
		+ "den only works where the pack is deep enough to dig, holds a roof, and " \
		+ "is still there in May. A site that melts out early is no den at all."
const AGREE_TEXT := "You called it right."
const DISAGREE_TEXT := "The site had a different answer — here is why."
const HARDNESS_LEGEND := "Hardness: F fist · 4F four fingers · 1F one finger · P pencil · K knife"

var is_open := false
var profile := SnowpackProfile.new()
var current_tool: Tool = Tool.PROBE
var depth_known := false
var grain_known: Array[bool] = []
var hardness_known: Array[bool] = []
var submitted := false
var player_verdict: SnowpackProfile.Verdict = SnowpackProfile.Verdict.MARGINAL

## Label -> base size in px; apply_text_scale() re-sizes each from TextScale.
var _label_bases: Dictionary = {}
var _scroll: ScrollContainer
var _seed_value: int = 0
var _debug: Node
var _pit_area: Control
var _legend_area: Control
var _banner_area: Control
var _title_label: Label
var _intro_label: Label
var _date_label: Label
var _tool_label: Label
var _result_label: Label
var _controls_label: Label
var _margin: MarginContainer
var _touch_row: HBoxContainer
var _touch_buttons: Dictionary = {}   # action name -> Button
var _verdict_buttons: Dictionary = {}

# --- lifecycle -----------------------------------------------------------------------------

## The `Debug` autoload is looked up by path, as `Main` does, so the script
## also parses under `--check-only`, where autoloads are absent.
func _ready() -> void:
	_debug = get_node_or_null("/root/Debug")
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)

## Re-size every Label, button and the fixed-height drawn areas from
## TextScale's current step, then redraw the custom-drawn text.
func apply_text_scale() -> void:
	for label: Label in _label_bases:
		label.add_theme_font_size_override("font_size", TextScale.size(_label_bases[label]))
	for button: Button in _verdict_buttons.values() + _touch_buttons.values():
		button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))
	_legend_area.custom_minimum_size = Vector2(0.0, _legend_height_px())
	_banner_area.custom_minimum_size = Vector2(0.0, BANNER_HEIGHT * TextScale.factor())
	_legend_area.queue_redraw()
	_banner_area.queue_redraw()
	queue_redraw()

## The size of the custom-drawn labels (ruler, legend, banner) at this step.
func _small_px() -> int:
	return TextScale.size(TextScale.SMALL)

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	apply_text_scale()

func _log(msg: String) -> void:
	if _debug:
		_debug.info(msg)

## Open the minigame on a fresh pit generated from `seed_value`. Safe to call
## while already open (R regenerates through it).
func start(seed_value: int) -> void:
	_seed_value = seed_value
	profile.generate(seed_value)
	current_tool = Tool.PROBE
	depth_known = false
	grain_known = []
	hardness_known = []
	for _layer: Dictionary in profile.layers:
		grain_known.append(false)
		hardness_known.append(false)
	submitted = false
	is_open = true
	_result_label.text = ""
	_set_buttons_enabled(true)
	_refresh_labels()
	show()
	_banner_area.queue_redraw()
	queue_redraw()
	_log("Snowpack Survey started (seed %d, surveyed %s)." % [seed_value, profile.survey_date])

func close() -> void:
	if not is_open:
		return
	is_open = false
	hide()
	closed.emit()

## Choose which tool the next pit click applies.
func select_tool(tool: Tool) -> void:
	current_tool = tool
	_refresh_labels()

## Apply the current tool at `depth_cm` below the surface. The probe reveals
## total depth wherever it is pushed in; the card and hardness test reveal
## one property of the layer at that depth. Nothing is consumed — every
## tool can be used as often as the player likes.
func apply_tool_at_depth(depth_cm: float) -> void:
	if submitted:
		return
	match current_tool:
		Tool.PROBE:
			depth_known = true
			_log("Snowpack Survey: probe reads %.0f cm." % profile.total_depth_cm())
		Tool.CRYSTAL_CARD:
			var index := profile.layer_index_at_depth(depth_cm)
			if index >= 0:
				grain_known[index] = true
				_log("Snowpack Survey: layer %d is %s." % [index + 1,
						SnowpackProfile.grain_name(profile.layers[index][SnowpackProfile.KEY_GRAIN])])
		Tool.HARDNESS_TEST:
			var index := profile.layer_index_at_depth(depth_cm)
			if index >= 0:
				hardness_known[index] = true
				_log("Snowpack Survey: layer %d is %s hard." % [index + 1,
						SnowpackProfile.hardness_name(profile.layers[index][SnowpackProfile.KEY_HARDNESS])])
	queue_redraw()

## Commit the player's call. Reveals everything and lays the reasoning out
## beside it; there is no penalty for a wrong call.
func submit_verdict(verdict: SnowpackProfile.Verdict) -> void:
	if submitted:
		return
	submitted = true
	player_verdict = verdict
	depth_known = true
	for i: int in range(grain_known.size()):
		grain_known[i] = true
		hardness_known[i] = true
	_result_label.text = result_text()
	_set_buttons_enabled(false)
	var truth := profile.evaluate()
	_log("Snowpack Survey: called %s, site is %s." % [
			SnowpackProfile.verdict_name(verdict), SnowpackProfile.verdict_name(truth)])
	verdict_submitted.emit(verdict, truth)
	_refresh_labels()
	_banner_area.queue_redraw()
	queue_redraw()

## True once a verdict has been submitted and the profile revealed.
func is_resolved() -> bool:
	return submitted

## The player's call against the truth, the three criteria with their
## details, and the denning note. Public so tests can assert the text
## without a scene tree.
func result_text() -> String:
	if not submitted:
		return ""
	var truth := profile.evaluate()
	var lines: Array[String] = []
	lines.append("Your call: %s · The site: %s" % [
			SnowpackProfile.verdict_name(player_verdict), SnowpackProfile.verdict_name(truth)])
	lines.append(AGREE_TEXT if player_verdict == truth else DISAGREE_TEXT)
	lines.append("")
	var report := profile.criteria_report()
	for key: String in CRITERION_ORDER:
		var entry: Dictionary = report[key]
		var mark := PASS_MARK if bool(entry[SnowpackProfile.REPORT_PASSED]) else FAIL_MARK
		lines.append("%s %s — %s" % [mark, String(CRITERION_TITLES[key]),
				String(entry[SnowpackProfile.REPORT_DETAIL])])
	lines.append("")
	lines.append(DENNING_NOTE)
	return "\n".join(lines)

# --- input ----------------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if not (event is InputEventKey and event.pressed):
		return
	var key := event as InputEventKey
	if key.echo:
		return
	match key.keycode:
		KEY_ESCAPE:
			close()
		KEY_R:
			start(_seed_value + 1)
		KEY_1, KEY_KP_1:
			select_tool(Tool.PROBE)
		KEY_2, KEY_KP_2:
			select_tool(Tool.CRYSTAL_CARD)
		KEY_3, KEY_KP_3:
			select_tool(Tool.HARDNESS_TEST)
		KEY_V:
			submit_verdict(SnowpackProfile.Verdict.VIABLE)
		KEY_M:
			submit_verdict(SnowpackProfile.Verdict.MARGINAL)
		KEY_N:
			submit_verdict(SnowpackProfile.Verdict.NOT_VIABLE)
		_:
			return   # not ours; Main's modal guard still swallows it
	get_viewport().set_input_as_handled()

## Clicks reach here because this Control is MOUSE_FILTER_STOP and the pit
## area itself ignores the mouse; the verdict buttons consume their own.
func _gui_input(event: InputEvent) -> void:
	if not is_open:
		return
	if not (event is InputEventMouseButton and event.pressed
			and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var pit := _pit_rect()
	var pos: Vector2 = (event as InputEventMouseButton).position
	if pit.has_point(pos):
		var depth_cm := (pos.y - pit.position.y) / pit.size.y * profile.total_depth_cm()
		apply_tool_at_depth(depth_cm)
	accept_event()

func _on_verdict_button_pressed(verdict: SnowpackProfile.Verdict) -> void:
	submit_verdict(verdict)

# --- drawing --------------------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKDROP_COLOR)
	if _pit_area == null:
		return
	_draw_pit(_local_rect_of(_pit_area))

## The pit wall: a parchment page, the ruler down the left, layers stacked
## surface-to-ground, and the rock line beneath. Unexamined layers are plain
## snow with no boundaries — the player learns the pack by working it.
func _draw_pit(area: Rect2) -> void:
	draw_rect(area, PARCHMENT)
	var pit := _pit_rect()
	var font := get_theme_default_font()
	var f := TextScale.factor()
	var total := profile.total_depth_cm()
	if total <= 0.0:
		return
	var px_per_cm := pit.size.y / total

	# Layers, surface down. Boundaries and content appear only once a layer
	# has been examined with either tool.
	var top_cm := 0.0
	for i: int in range(profile.layers.size()):
		var layer: Dictionary = profile.layers[i]
		var thickness := float(layer[SnowpackProfile.KEY_THICKNESS_CM])
		var rect := Rect2(pit.position.x, pit.position.y + top_cm * px_per_cm,
				pit.size.x, thickness * px_per_cm)
		draw_rect(rect, SNOW)
		var examined: bool = grain_known[i] or hardness_known[i]
		if examined:
			draw_line(rect.position, rect.position + Vector2(rect.size.x, 0.0),
					SNOW_BLUE_TINGE, LAYER_BOUNDARY_WIDTH)
			draw_line(rect.end - Vector2(rect.size.x, 0.0), rect.end,
					SNOW_BLUE_TINGE, LAYER_BOUNDARY_WIDTH)
		if grain_known[i]:
			_draw_hatch(rect, layer[SnowpackProfile.KEY_GRAIN])
		if hardness_known[i]:
			var code := SnowpackProfile.hardness_code(layer[SnowpackProfile.KEY_HARDNESS])
			draw_string(font, Vector2(rect.end.x, rect.get_center().y) + HARDNESS_CODE_INSET * f * f
					+ Vector2(0.0, _small_px() * 0.4), code,
					HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), INK)
		if examined and depth_known:
			draw_string(font, Vector2(rect.position.x, rect.get_center().y) + THICKNESS_LABEL_INSET * f
					+ Vector2(0.0, _small_px() * 0.4), "%.0f cm" % thickness,
					HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), ALPINE_ROCK)
		top_cm += thickness

	# Pit wall and the ground beneath.
	draw_rect(pit, SNOW_BLUE_TINGE, false, PIT_WALL_WIDTH)
	draw_rect(Rect2(pit.position.x, pit.end.y, pit.size.x, GROUND_BAR_HEIGHT), ALPINE_ROCK)

	# Ruler: ticks only once the probe has been used, otherwise a bare bar
	# with a question mark — the scale is what the probe buys you.
	var ruler_x := pit.position.x - RULER_TICK_MAJOR_PX
	draw_line(Vector2(pit.position.x, pit.position.y), Vector2(pit.position.x, pit.end.y),
			INK, PIT_WALL_WIDTH)
	if depth_known:
		var cm := 0.0
		while cm <= total:
			var y := pit.position.y + cm * px_per_cm
			var is_major := fmod(cm, RULER_TICK_MAJOR_CM) == 0.0
			var tick := RULER_TICK_MAJOR_PX if is_major else RULER_TICK_MINOR_PX
			draw_line(Vector2(pit.position.x - tick, y), Vector2(pit.position.x, y),
					INK, LAYER_BOUNDARY_WIDTH)
			if is_major:
				draw_string(font, Vector2(ruler_x, y) + RULER_LABEL_OFFSET * f, "%d" % int(cm),
						HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), INK)
			cm += RULER_TICK_MINOR_CM
		draw_string(font, Vector2(pit.position.x - RULER_WIDTH * f, pit.end.y + GROUND_BAR_HEIGHT
				+ _small_px()), "%.0f cm total" % total,
				HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), INK)
	else:
		draw_string(font, Vector2(ruler_x, pit.get_center().y) + RULER_LABEL_OFFSET * f, "?",
				HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), INK)

## The field-book symbol for `grain`, tiled across `rect` on a regular grid;
## an ice lens is one solid bar the width of the pit, because that is what
## it is. Symbols that would spill outside the layer are skipped.
func _draw_hatch(rect: Rect2, grain: SnowpackProfile.Grain) -> void:
	if grain == SnowpackProfile.Grain.ICE_LENS:
		var bar_h := minf(ICE_LENS_BAR_MAX_PX, rect.size.y)
		draw_rect(Rect2(rect.position.x, rect.get_center().y - bar_h * 0.5,
				rect.size.x, bar_h), INK)
		return
	var half := hatch_symbol_half_px
	var y := rect.position.y + hatch_spacing_px * 0.5
	var row := 0
	while y + half <= rect.end.y:
		# Offset alternate rows so the pattern reads as texture, not a grid.
		var x := rect.position.x + hatch_spacing_px * (0.5 if row % 2 == 0 else 1.0)
		while x + half <= rect.end.x:
			_draw_symbol(self, Vector2(x, y), grain, half)
			x += hatch_spacing_px
		y += hatch_spacing_px
		row += 1

## One IACS-style grain symbol centred on `c`: + new snow, • rounded,
## □ faceted, Λ depth hoar, ○ melt-freeze crust.
func _draw_symbol(canvas: CanvasItem, c: Vector2, grain: SnowpackProfile.Grain, half: float) -> void:
	match grain:
		SnowpackProfile.Grain.NEW_SNOW:
			canvas.draw_line(c - Vector2(half, 0.0), c + Vector2(half, 0.0), INK, HATCH_LINE_WIDTH)
			canvas.draw_line(c - Vector2(0.0, half), c + Vector2(0.0, half), INK, HATCH_LINE_WIDTH)
		SnowpackProfile.Grain.ROUNDED:
			canvas.draw_circle(c, half * 0.5, INK)
		SnowpackProfile.Grain.FACETED:
			canvas.draw_rect(Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0)),
					INK, false, HATCH_LINE_WIDTH)
		SnowpackProfile.Grain.DEPTH_HOAR:
			canvas.draw_line(c + Vector2(-half, half), c + Vector2(0.0, -half), INK, HATCH_LINE_WIDTH)
			canvas.draw_line(c + Vector2(0.0, -half), c + Vector2(half, half), INK, HATCH_LINE_WIDTH)
		SnowpackProfile.Grain.MELT_FREEZE_CRUST:
			canvas.draw_arc(c, half, 0.0, TAU, CIRCLE_SEGMENTS, INK, HATCH_LINE_WIDTH)
		SnowpackProfile.Grain.ICE_LENS:
			canvas.draw_line(c - Vector2(half, 0.0), c + Vector2(half, 0.0), INK, HATCH_LINE_WIDTH * 2.0)

## One legend row's height: the small font's line plus padding, never under the step-1.0 minimum.
func _legend_row_px() -> float:
	var font := get_theme_default_font()
	return maxf(LEGEND_ROW_HEIGHT * TextScale.factor(),
			font.get_height(_small_px()) + LEGEND_ROW_PAD * TextScale.factor())

## One legend column's width: symbol gutter, the longest grain name and padding, never under the minimum.
func _legend_column_px() -> float:
	var font := get_theme_default_font()
	var widest := 0.0
	for grain: SnowpackProfile.Grain in SnowpackProfile.Grain.values():
		widest = maxf(widest, font.get_string_size(SnowpackProfile.grain_name(grain),
				HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px()).x)
	var f := TextScale.factor()
	return maxf(LEGEND_COLUMN_WIDTH * f, (LEGEND_TEXT_OFFSET_X + LEGEND_COLUMN_PAD) * f + widest)

func _legend_rows() -> int:
	return ceili(float(SnowpackProfile.Grain.values().size()) / float(LEGEND_COLUMNS))

## The width the legend wraps to: the placeholder's laid-out width, or its two columns before the first layout.
func _legend_width_px() -> float:
	if _legend_area != null and _legend_area.size.x > 0.0:
		return _legend_area.size.x
	return _legend_column_px() * LEGEND_COLUMNS

## The hardness line's box at the legend's width: it wraps rather than running past the pane's right edge.
func _hardness_size_px() -> Vector2:
	var avail := maxf(_legend_width_px() - LEGEND_SYMBOL_OFFSET.x * 0.5 * TextScale.factor(), 1.0)
	return get_theme_default_font().get_multiline_string_size(HARDNESS_LEGEND,
			HORIZONTAL_ALIGNMENT_LEFT, avail, _small_px())

## The legend area's height: every grain row plus the wrapped hardness line, never under the minimum.
func _legend_height_px() -> float:
	var row_h := _legend_row_px()
	var line_h := get_theme_default_font().get_height(_small_px())
	var hardness_bottom := _legend_rows() * row_h + (row_h - line_h) * 0.5 + _hardness_size_px().y
	return maxf(LEGEND_HEIGHT * TextScale.factor(), hardness_bottom + (row_h - line_h) * 0.5)

## The text box of each legend entry (grain names, then the wrapped hardness line), relative to
## the legend area's top left: the same placement the drawing uses.
func legend_entry_rects() -> Array[Rect2]:
	var font := get_theme_default_font()
	var line_h := font.get_height(_small_px())
	var f := TextScale.factor()
	var row_h := _legend_row_px()
	var col_w := _legend_column_px()
	var rects: Array[Rect2] = []
	var grains: Array = SnowpackProfile.Grain.values()
	for i: int in range(grains.size()):
		var top := floori(float(i) / float(LEGEND_COLUMNS)) * row_h + (row_h - line_h) * 0.5
		var width := font.get_string_size(SnowpackProfile.grain_name(grains[i]),
				HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px()).x
		rects.append(Rect2(Vector2((i % LEGEND_COLUMNS) * col_w + LEGEND_TEXT_OFFSET_X * f, top),
				Vector2(width, line_h)))
	rects.append(Rect2(Vector2(LEGEND_SYMBOL_OFFSET.x * 0.5 * f, _legend_rows() * row_h + (row_h - line_h) * 0.5),
			_hardness_size_px()))
	return rects

## Every grain symbol with its name, plus the wrapped hardness codes, so the pit reads without a
## key in the player's head. Painted on the legend placeholder itself (its `draw` signal), so it
## scrolls and clips with the pane instead of being drawn at a rect that can go stale.
func _draw_legend() -> void:
	var canvas := _legend_area
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), PARCHMENT)
	var font := get_theme_default_font()
	var grains: Array = SnowpackProfile.Grain.values()
	var rects := legend_entry_rects()
	var row_h := _legend_row_px()
	var col_w := _legend_column_px()
	var ascent := font.get_ascent(_small_px())
	for i: int in range(grains.size()):
		var origin := Vector2((i % LEGEND_COLUMNS) * col_w,
				(floori(float(i) / float(LEGEND_COLUMNS)) + 0.5) * row_h)
		var grain: SnowpackProfile.Grain = grains[i]
		if grain == SnowpackProfile.Grain.ICE_LENS:
			canvas.draw_rect(Rect2(origin + LEGEND_SYMBOL_OFFSET - Vector2(hatch_symbol_half_px * 1.5,
					ICE_LENS_BAR_MAX_PX * 0.5), Vector2(hatch_symbol_half_px * 3.0,
					ICE_LENS_BAR_MAX_PX)), INK)
		else:
			_draw_symbol(canvas, origin + LEGEND_SYMBOL_OFFSET, grain, hatch_symbol_half_px)
		canvas.draw_string(font, rects[i].position + Vector2(0.0, ascent),
				SnowpackProfile.grain_name(grain), HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), INK)
	var hardness: Rect2 = rects[grains.size()]
	canvas.draw_multiline_string(font, hardness.position + Vector2(0.0, ascent), HARDNESS_LEGEND,
			HORIZONTAL_ALIGNMENT_LEFT, hardness.size.x, _small_px(), -1, INK)

## The result band: the true verdict's position on the data axis. Painted on the banner placeholder
## itself, which sits in the scrolled column below the date label, so it cannot overlap it.
func _draw_banner() -> void:
	if not submitted:
		return
	var canvas := _banner_area
	var truth := profile.evaluate()
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), ramp_color(float(VERDICT_RAMP_POSITION[truth])))
	var font := get_theme_default_font()
	canvas.draw_string(font, BANNER_TEXT_OFFSET + Vector2(0.0, canvas.size.y * 0.5 + _small_px() * 0.35),
			"Site verdict: %s" % SnowpackProfile.verdict_name(truth),
			HORIZONTAL_ALIGNMENT_LEFT, -1, _small_px(), PARCHMENT)

## A colour along the orange→teal data axis for `t` in 0..1.
static func ramp_color(t: float) -> Color:
	var clamped := clampf(t, 0.0, 1.0)
	var segments := DATA_AXIS.size() - 1
	var scaled := clamped * float(segments)
	var index := mini(int(floorf(scaled)), segments - 1)
	return DATA_AXIS[index].lerp(DATA_AXIS[index + 1], scaled - float(index))

## The layer stack's rect inside the pit area: ruler on the left, padding
## all round, room for the ground bar and its caption below.
func _pit_rect() -> Rect2:
	var area := _local_rect_of(_pit_area)
	var inner := area.grow(-PIT_PADDING)
	var f := TextScale.factor()
	return Rect2(inner.position.x + RULER_WIDTH * f, inner.position.y,
			inner.size.x - RULER_WIDTH * f,
			inner.size.y - GROUND_BAR_HEIGHT - _small_px() * 2.0)

## A child Control's rect in this Control's own drawing space.
func _local_rect_of(child: Control) -> Rect2:
	var r := child.get_global_rect()
	r.position -= global_position
	return r

func _refresh_labels() -> void:
	if submitted:
		_date_label.text = "Surveyed %s · %d layers in the pit" \
				% [profile.survey_date, profile.layers.size()]
		_tool_label.text = InputWording.pick(PROFILE_REVEALED_TEXT)
	else:
		_date_label.text = "Surveyed %s" % profile.survey_date
		_tool_label.text = "Tool: " + String(TOOL_NAMES[current_tool])

func _set_buttons_enabled(enabled: bool) -> void:
	for button: Button in _verdict_buttons.values():
		button.disabled = not enabled

# --- construction -----------------------------------------------------------------------

func _build_ui() -> void:
	# STOP, as CreditsScreen: this is a modal over live gameplay and clicks must
	# not fall through to segment picking beneath it.
	mouse_filter = Control.MOUSE_FILTER_STOP

	var margin := MarginContainer.new()
	_margin = margin
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	PhoneLayout.set_margins(margin, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN)
	add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(COLUMN_GAP))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(row)

	# The pit view is a placeholder Control: it reserves the space and
	# `_draw()` paints into its rect, so layout stays with the containers.
	_pit_area = Control.new()
	_pit_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pit_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pit_area.size_flags_stretch_ratio = PIT_STRETCH
	_pit_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pit_area.resized.connect(_on_area_resized)
	row.add_child(_pit_area)

	var sidebar := VBoxContainer.new()
	sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sidebar.size_flags_stretch_ratio = SIDEBAR_STRETCH
	sidebar.add_theme_constant_override("separation", SIDEBAR_SEPARATION)
	sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sidebar)

	# The sidebar's reading copy scrolls so a large text step never pushes it off
	# screen; the tool line, verdict buttons and controls line stay pinned below it.
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sidebar.add_child(_scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", SIDEBAR_SEPARATION)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(content)


	_title_label = _make_label(TITLE_TEXT, TextScale.TITLE)
	content.add_child(_title_label)
	_intro_label = _make_label(INTRO_TEXT, TextScale.BODY)
	content.add_child(_intro_label)
	_date_label = _make_label("", TextScale.BODY)
	content.add_child(_date_label)

	# The active tool and the verdict buttons are pinned below the scroll, not
	# inside it: at the larger text steps the title and intro are taller than the
	# window, and anything inside the scroll would sit below the fold.
	_tool_label = _make_label("", TextScale.BODY)
	_tool_label.add_theme_color_override("font_color", GOLD)
	sidebar.add_child(_tool_label)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", BUTTON_SEPARATION)
	buttons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sidebar.add_child(buttons)
	for verdict: SnowpackProfile.Verdict in [SnowpackProfile.Verdict.VIABLE,
			SnowpackProfile.Verdict.MARGINAL, SnowpackProfile.Verdict.NOT_VIABLE]:
		var button := Button.new()
		button.text = SnowpackProfile.verdict_name(verdict)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_verdict_button_pressed.bind(verdict))
		buttons.add_child(button)
		_verdict_buttons[verdict] = button

	_banner_area = Control.new()
	_banner_area.custom_minimum_size = Vector2(0.0, BANNER_HEIGHT)
	_banner_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_area.draw.connect(_draw_banner)
	content.add_child(_banner_area)

	_result_label = _make_label("", TextScale.BODY)
	_result_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_result_label)

	_legend_area = Control.new()
	_legend_area.custom_minimum_size = Vector2(0.0, LEGEND_HEIGHT)
	_legend_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_legend_area.draw.connect(_draw_legend)
	_legend_area.resized.connect(_on_legend_resized)
	content.add_child(_legend_area)

	_controls_label = _make_label(InputWording.pick(CONTROLS_TEXT), TextScale.BODY)
	_controls_label.add_theme_color_override("font_color", ALPINE_ROCK)
	sidebar.add_child(_controls_label)

	_touch_row = HBoxContainer.new()
	_touch_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_touch_row.visible = false
	sidebar.add_child(_touch_row)
	for entry: Array in TOUCH_ACTIONS:
		var button := PhoneLayout.touch_button(String(entry[1]))
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_touch_action.bind(String(entry[0])))
		_touch_row.add_child(button)
		_touch_buttons[String(entry[0])] = button

	apply_text_scale()
	hide()

## Fit the minigame to the device (C46): touch devices get buttons for the tool, new-site and close
## keys and drop the key hints; margins keep clear of the safe area.
func set_layout(profile: PhoneLayout.Profile) -> void:
	_touch_row.visible = profile.touch
	_controls_label.visible = not profile.touch
	if profile.compact:
		PhoneLayout.set_margins(_margin, profile.insets.left + PHONE_MARGIN, profile.insets.top + PHONE_MARGIN,
				profile.insets.right + PHONE_MARGIN, profile.insets.bottom + PHONE_MARGIN)
	else:
		PhoneLayout.set_margins(_margin, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN, PANEL_MARGIN)
	apply_text_scale()

## The on-screen buttons by action name (probe, crystal_card, hardness_test, new_site, close), for tests.
func touch_buttons() -> Dictionary:
	return _touch_buttons

func _on_touch_action(action: String) -> void:
	match action:
		"probe":
			select_tool(Tool.PROBE)
		"crystal_card":
			select_tool(Tool.CRYSTAL_CARD)
		"hardness_test":
			select_tool(Tool.HARDNESS_TEST)
		"new_site":
			start(_seed_value + 1)
		"close":
			close()

func _make_label(text: String, base_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label_bases[label] = base_size
	label.add_theme_color_override("font_color", PARCHMENT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func _on_area_resized() -> void:
	queue_redraw()

## The legend wraps to its own width, so its height follows every resize; setting the same
## minimum again is a no-op, which stops this from looping.
func _on_legend_resized() -> void:
	_legend_area.custom_minimum_size = Vector2(0.0, _legend_height_px())
	_legend_area.queue_redraw()
