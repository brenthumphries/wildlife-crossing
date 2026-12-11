## Crossing-location-selection controller for the Y2Y world-select map:
## selection-mode lifecycle, continuous world→segment zoom with hysteresis,
## locked sub-area gating, and Escape exit (crossing-location-selection PRD P0;
## roadmap Phase 2; ADR 0013 naming; ADR 0002 flat-to-flat zoom measure). At
## segment zoom the card grid gives way to the live world: this controller
## frames the world view and draws nothing over it (ADR 0021). The thresholds
## and the tile size they read both come through the WorldView seam (ADR 0023),
## so a 3D view measures at its camera's focus with its own values (C56). Zoom comes from
## the mouse wheel, a Mac trackpad's two-finger scroll (pan gesture) and its
## pinch (magnify gesture); all three step through `zoom_in()`/`zoom_out()`.
## C30: hovering a card shows a name + summary tooltip, and every label takes its
## size from TextScale, re-applied live on `text_scale_changed`.
class_name WorldSelectController
extends Control

signal selection_mode_entered()
signal selection_mode_exited()
signal segment_mode_entered(sub_area_id: int)
signal segment_mode_exited()
signal sub_area_focused(sub_area_id: int)
signal zoom_blocked(sub_area_id: int)
## A left click in segment mode, in screen (viewport) pixels. The controller
## does no picking itself: the owner resolves it through the world view.
signal segment_clicked(screen_position: Vector2)
## The hover highlight changed: the tiles of the dangerous segment under the
## cursor, or empty when it was cleared (PRD rule 9). Hex coordinates.
signal hover_highlight_changed(tiles: Array)

enum Mode { INACTIVE, WORLD, SEGMENT }

## 32×32 px hex bounding box at 1× zoom; the zoom thresholds measure the
## flat-to-flat width — the shorter hex axis (ADR 0013 B3, art-direction §3).
const BASE_TILE_FLAT_TO_FLAT_PX := 32.0
const ZOOM_MIN := 0.05                     # full-Y2Y world view
const ZOOM_MAX := 1.5
const ZOOM_STEP := 1.25                    # multiplicative scroll-wheel step
## Pan-gesture delta.y that makes one zoom step. A macOS two-finger swipe streams
## many small deltas; accumulating them keeps one swipe to a few steps. Tune by feel.
const PAN_DELTA_PER_STEP := 4.0
## A measured tile within this of a threshold counts as on it: a 3D view reads
## its tile back through float32 camera positions, so 20 px comes back 19.9999.
const THRESHOLD_TOLERANCE_PX := 0.01
## A locked sub-area is blocked at its boundary: on-screen tile size is held at
## or below the segment-mode deactivate threshold, so segment-level resolution
## is unreachable inside it (PRD rule 5). This is the value with no world view
## attached; `locked_max_tile_px()` reads the view's own threshold.
const LOCKED_MAX_TILE_PX := float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)

# --- world-map card layout: color-fill placeholder, or real art where a
# sub-area's `card_image` is set (roadmap decision logged 2026-09-15 — see
# roadmap.md). Drawn at world zoom only; it fades out across the hysteresis
# band and segment mode shows the live world instead (ADR 0021) ---
const CARD_SIZE := Vector2(240.0, 84.0)
const CARD_GAP := 12.0
const GRID_COLS := 3
const GRID_ORIGIN := Vector2(48.0, 72.0)
const COLOR_BACKDROP := Color(0.08, 0.10, 0.09, 0.96)
const COLOR_UNLOCKED := Color(0.20, 0.50, 0.22)
const COLOR_LOCKED := Color(0.42, 0.42, 0.42)     # desaturated treatment
const COLOR_LOCK_GLYPH := Color(0.15, 0.15, 0.15)
const COLOR_TEXT := Color(0.92, 0.92, 0.88)
const COLOR_TEXT_DIM := Color(0.70, 0.70, 0.70)
const COLOR_LABEL_SCRIM := Color(0.0, 0.0, 0.0, 0.45)   # legibility backing over card art
const CARD_TEXT_INSET := 8.0
const CARD_MAX_NAME_LINES := 3
const HEADER_MARGIN := 12.0                       # gap under the header zone before the grid
const EXIT_LABEL := "Exit map"
## A HUD zone wider than this share of the screen is a top bar, not a corner panel (C46).
const FULL_WIDTH_ZONE_FRACTION := 0.7
## The header's own zone (ATT-168): top-centre, between the HUD's clock panel and
## budget panel, on a backing like theirs. Its edges come from the HUD panels'
## real rectangles (`attach_reserved_zones`), never from a fixed pixel.
const HEADER_ZONE_GAP := 12.0                     # clear space between the header zone and each HUD panel
const HEADER_MIN_WIDTH := 160.0                   # narrowest the zone gets when the panels leave little room
const GRID_BOTTOM_MARGIN := 12.0
## Layout height assumed before the control has a size (1280x720 viewport).
const FALLBACK_HEIGHT := 720.0
const TOOLTIP_WIDTH := 260.0                      # at TextScale step 1.0
const TOOLTIP_PAD := 8.0
const TOOLTIP_CURSOR_OFFSET := Vector2(16.0, 16.0)
const COLOR_TOOLTIP_BG := Color(0.05, 0.07, 0.06, 0.95)

# --- hover tooltip: the cached connectivity label beside the cursor ---
const TOOLTIP_OFFSET := Vector2(16.0, 20.0)       # cursor → tooltip top-left
const TOOLTIP_PADDING := Vector2(8.0, 4.0)
const COLOR_TOOLTIP_BACKING := Color(0.05, 0.07, 0.06, 0.85)
## On touch a tooltip sits wholly above the finger, which would cover one drawn
## at the mouse offsets: its bottom edge this far above the touch point, and
## below the finger by the same gap when there is no room above (C45).
const TOUCH_TOOLTIP_CLEARANCE := 48.0
## How far left of the finger a touch tooltip starts, so it centres roughly on it.
const TOUCH_TOOLTIP_LEFT := 40.0

## The corridor map (C50): its outline and label colours, and how long the fly-in takes.
const COLOR_OUTLINE_LOCKED := Color(0.86, 0.86, 0.84, 0.55)
const COLOR_OUTLINE_OPEN := Color("#E3B94F")
const COLOR_OUTLINE_HOVER := Color(1.0, 1.0, 1.0, 0.95)
const OUTLINE_WIDTH := 1.5
const OUTLINE_WIDTH_OPEN := 3.0
## A sub-area's label is drawn once its outline spans this many pixels, so the overview stays legible.
const LABEL_MIN_OUTLINE_PX := 26.0
const FLY_IN_SECONDS := 1.1
## The zoom the fly-in ends on, as a multiple of the zoom that starts segment mode's reveal.
const FLY_IN_ZOOM_MARGIN := 1.02

var _profile := PhoneLayout.Profile.new()
var _exit_button: Button
var mode := Mode.INACTIVE
var zoom := ZOOM_MIN
var focused_sub_area_id := 0
## Tiles of the dangerous segment under the cursor; empty when nothing is
## highlighted. Only ever non-empty in segment mode.
var hover_tiles: Array[Vector2i] = []
## Short connectivity label for the highlighted segment; empty when nothing is
## highlighted or the segment has no cached score. Cleared with the highlight.
var hover_label := ""

var _sub_areas: Dictionary = {}
var _unlocked: Dictionary = {}
## sub-area id -> Texture2D, loaded in setup() so `_draw` never loads (see card_texture).
var _card_textures: Dictionary = {}
# Summary sources: segment records (id → record) and a `(sub_area_id) -> int`
# resolver for completed crossings, both supplied by Main.
var _segments: Dictionary = {}
var _crossings_in: Callable
var _hovered_card_id := 0
var _hover_position := Vector2.ZERO

# Gesture input not yet turned into whole zoom steps: pan delta.y, and the natural
# log of the magnify factors (logs add where factors multiply).
var _pan_pending := 0.0
var _magnify_pending := 0.0

# The world view this controller frames while the live world shows through
# (ADR 0021, ADR 0023 seam), the sub-area id → tiles resolver Main supplies, and
# the player's own framing, saved on reveal and restored when it ends.
var _world_view: WorldView = null
var _world_tiles_of: Callable
# Hover picking, supplied by Main: screen position → segment record ({} when
# none), and tile coordinate → whether that tile is impassable or hazardous.
var _hover_pick: Callable
var _tile_is_dangerous: Callable
# Segment id → cached connectivity label ("" when unscored), supplied by the
# connectivity overlay; a read of its cache, never a calculation.
var _hover_label_of: Callable
var _hover_screen_position := Vector2.ZERO
# Supplied by Main: `() -> Array[Rect2]`, the HUD's top-left and top-right panels
# in screen pixels. The header sits between them.
var _reserved_zones: Callable
var _reserved_zones_seen: Array[Rect2] = []
var _framing_saved := false
## The corridor map view (C50), or null: the card grid is the fallback when the map file is missing.
var _corridor_view: CorridorMapView = null
var _corridor: CorridorMap = null
var _hovered_sub_area_id := 0
## The zoom a fly-in is easing toward, or 0 when none runs.
var _fly_goal_zoom := 0.0
# Supplied by Main: `(event: InputEvent) -> void`, the InputRouter's feed. Touch
# on this screen goes there; its intents come back as tap_at / inspect_at /
# zoom_by_factor / end_touch_inspect (C45).
var _route_touch: Callable
# True while the hover facts on screen came from a finger, not the mouse.
var _touch_inspect := false
var _saved_framing: Dictionary = {}

func _ready() -> void:
	_build_exit_button()
	var bus := get_node_or_null("/root/EventBus")
	if bus:
		bus.sub_area_unlocked.connect(_on_event_bus_sub_area_unlocked)
		bus.text_scale_changed.connect(_on_event_bus_text_scale_changed)
	if _sub_areas.is_empty():
		var registry := get_node_or_null("/root/SpeciesRegistry")
		if registry:
			setup(registry.sub_areas)
	hide()

## Fit the screen to the device (C46): touch devices get an on-screen Exit button (Escape's twin)
## and the header says "tap" and "pinch"; the header and the cards keep inside the safe area.
func set_layout(profile: PhoneLayout.Profile) -> void:
	_profile = profile
	_build_exit_button()
	_exit_button.visible = profile.touch
	PhoneLayout.pin(_exit_button, Control.PRESET_BOTTOM_LEFT, Hud.STACK_MARGIN, profile.insets)
	_exit_button.grow_vertical = Control.GROW_DIRECTION_BEGIN
	queue_redraw()

# The cards stop above the Exit button, so the two never overlap.
func _grid_bottom_margin() -> float:
	if not _profile.touch:
		return GRID_BOTTOM_MARGIN
	return GRID_BOTTOM_MARGIN + PhoneLayout.min_touch_px() + Hud.STACK_MARGIN + _profile.insets.bottom

## The on-screen Exit button, for tests.
func exit_button() -> Button:
	return _exit_button

func _build_exit_button() -> void:
	if _exit_button != null:
		return
	_exit_button = Button.new()
	_exit_button.text = EXIT_LABEL
	_exit_button.focus_mode = Control.FOCUS_NONE
	_exit_button.visible = false
	_exit_button.add_theme_font_size_override("font_size", TextScale.size(TextScale.BODY))
	_exit_button.pressed.connect(exit_selection_mode)
	add_child(_exit_button)

## Provide sub-area records (id → record, the SpeciesRegistry.sub_areas shape)
## and derive the starting lock state from each record's `starts_unlocked`.
func setup(sub_areas: Dictionary) -> void:
	_sub_areas = sub_areas
	_unlocked = {}
	_card_textures = {}
	var ids: Array = sub_areas.keys()
	ids.sort()
	for id: int in ids:
		var path := card_image_path(id)
		if not path.is_empty():
			_card_textures[id] = load(path)
	for id: int in ids:
		_unlocked[id] = bool(sub_areas[id].get("starts_unlocked", false))
	focused_sub_area_id = 0
	for id: int in ids:
		if _unlocked[id]:
			focused_sub_area_id = id
			break
	if focused_sub_area_id == 0 and not ids.is_empty():
		focused_sub_area_id = ids[0]

## Hand this controller what the hover summary counts: `segments` (id → record,
## the SpeciesRegistry.segments shape) and `crossings_in(sub_area_id) -> int`,
## the number of completed crossings in that sub-area.
func attach_summary_source(segments: Dictionary, crossings_in: Callable) -> void:
	_segments = segments
	_crossings_in = crossings_in

## The hover text for a sub-area: its name, then either a locked note or the
## number of dangerous segments and existing crossings.
func summary_text(sub_area_id: int) -> String:
	var area_name := String(_sub_areas.get(sub_area_id, {}).get("name", str(sub_area_id)))
	if not is_sub_area_unlocked(sub_area_id):
		return "%s\nLocked — build trust to open this area." % area_name
	var segment_count := 0
	for seg: Dictionary in _segments.values():
		if int(seg.get("sub_area_id", -1)) == sub_area_id:
			segment_count += 1
	var crossing_count := 0
	if _crossings_in.is_valid():
		crossing_count = int(_crossings_in.call(sub_area_id))
	return "%s\n%d %s · %d existing %s" % [area_name,
			segment_count, "segment" if segment_count == 1 else "segments",
			crossing_count, "crossing" if crossing_count == 1 else "crossings"]

## Enter crossing-location-selection mode at the full Y2Y world view (PRD rule 1).
func enter_selection_mode() -> void:
	if mode != Mode.INACTIVE:
		return
	mode = Mode.WORLD
	zoom = ZOOM_MIN
	_fly_goal_zoom = 0.0
	_sync_corridor()
	_pan_pending = 0.0
	_magnify_pending = 0.0
	show()
	queue_redraw()
	selection_mode_entered.emit()

## Leave selection mode entirely from any state (PRD rule 13 — the Escape
## path). Pass `cancelled = false` on the confirm→construction hand-off, where
## the exit is not a cancellation and no `selection_cancelled` is relayed.
func exit_selection_mode(cancelled: bool = true) -> void:
	if mode == Mode.INACTIVE:
		return
	if mode == Mode.SEGMENT:
		segment_mode_exited.emit()
	mode = Mode.INACTIVE
	clear_hover()
	_hovered_card_id = 0
	_hovered_sub_area_id = 0
	_fly_goal_zoom = 0.0
	_touch_inspect = false
	_sync_world_view()   # restores the player's framing before anyone hears of the exit
	hide()
	selection_mode_exited.emit()
	if cancelled and is_inside_tree():
		var bus := get_node_or_null("/root/EventBus")
		if bus:
			bus.selection_cancelled.emit()

## On-screen tile size (flat-to-flat px) — the measure the segment-mode
## thresholds read. While the live world is framed it is the world view's own
## measure at its focus, through the seam; over the card grid, where no world
## shows, it is the size the zoom asks for.
func tile_px() -> float:
	if _framing_saved and _world_view != null:
		return _world_view.on_screen_tile_px()
	return requested_tile_px()

## The tile size the current zoom asks the world view for.
func requested_tile_px() -> float:
	return BASE_TILE_FLAT_TO_FLAT_PX * zoom

## The tile size at which segment mode starts: the world view's value, or the
## 2D constant with no view attached.
func activate_px() -> float:
	if _world_view != null:
		return _world_view.segment_zoom_activate_px()
	return float(SimulationConstants.SEGMENT_ZOOM_ACTIVATE_PX)

## The tile size below which segment mode ends (the hysteresis floor).
func deactivate_px() -> float:
	if _world_view != null:
		return _world_view.segment_zoom_deactivate_px()
	return float(SimulationConstants.SEGMENT_ZOOM_DEACTIVATE_PX)

## The largest tile a locked focus may show: the deactivate threshold.
func locked_max_tile_px() -> float:
	return deactivate_px()

## Set the zoom level, clamping to global limits and to the locked-sub-area
## boundary; updates segment mode with hysteresis.
func set_zoom(value: float) -> void:
	if mode == Mode.INACTIVE:
		return
	var clamped := clampf(value, ZOOM_MIN, ZOOM_MAX)
	if not is_sub_area_unlocked(focused_sub_area_id):
		var locked_max := locked_max_tile_px() / BASE_TILE_FLAT_TO_FLAT_PX
		if clamped > locked_max:
			clamped = locked_max
			zoom_blocked.emit(focused_sub_area_id)
	zoom = clamped
	_sync_corridor()
	# Frame first, so the mode reads the tile the player will see; then, if the
	# mode change ended the reveal, put the player's view back.
	_sync_world_view()
	_update_mode()
	if not _wants_world():
		_sync_world_view()
	queue_redraw()

func zoom_in() -> void:
	set_zoom(zoom * ZOOM_STEP)

func zoom_out() -> void:
	set_zoom(zoom / ZOOM_STEP)

## Whole zoom steps in `pan_delta_y` of accumulated pan-gesture travel: positive
## zooms in, negative zooms out, truncated toward zero so a part-step waits for
## more travel. Godot's macOS pan delta.y is positive for scroll-down, the wheel's
## WHEEL_DOWN direction, so a negative delta (scroll up) zooms in as the wheel does.
static func pan_zoom_steps(pan_delta_y: float) -> int:
	return -int(pan_delta_y / PAN_DELTA_PER_STEP)

## Whole zoom steps in `log_factor`, the summed natural log of magnify-gesture
## factors: positive (factor above 1, fingers apart) zooms in, negative zooms out.
## One step is a pinch by ZOOM_STEP, so a pinch zooms about as far as it spreads.
static func magnify_zoom_steps(log_factor: float) -> int:
	return int(log_factor / log(ZOOM_STEP))

# Accumulate a pan gesture and apply the whole zoom steps it has earned.
func _apply_pan(delta_y: float) -> void:
	if _pan_pending * delta_y < 0.0:
		_pan_pending = 0.0   # the swipe reversed: drop the leftover of the old direction
	_pan_pending += delta_y
	var steps := pan_zoom_steps(_pan_pending)
	_pan_pending += steps * PAN_DELTA_PER_STEP
	_zoom_by_steps(steps)

# Accumulate a magnify gesture and apply the whole zoom steps it has earned.
func _apply_magnify(factor: float) -> void:
	if factor <= 0.0:
		return
	var log_factor := log(factor)
	if _magnify_pending * log_factor < 0.0:
		_magnify_pending = 0.0
	_magnify_pending += log_factor
	var steps := magnify_zoom_steps(_magnify_pending)
	_magnify_pending -= steps * log(ZOOM_STEP)
	_zoom_by_steps(steps)

func _zoom_by_steps(steps: int) -> void:
	for _i: int in absi(steps):
		if steps > 0:
			zoom_in()
		else:
			zoom_out()

## How far the live world has replaced the card grid, 0..1: 0 at world zoom
## (at or below `deactivate_px()`) and whenever focus is locked, rising
## linearly across the hysteresis band, and 1 throughout segment mode. There is
## no loading step between the two — the cards fade as the world comes up.
func world_reveal() -> float:
	if mode == Mode.SEGMENT:
		return 1.0
	if mode != Mode.WORLD or not is_sub_area_unlocked(focused_sub_area_id):
		return 0.0
	return clampf((tile_px() - deactivate_px()) / (activate_px() - deactivate_px()), 0.0, 1.0)

## Opacity of this controller's own backdrop and card grid: the complement of
## `world_reveal()`. 0 in segment mode, so nothing it draws covers the world or
## the connectivity overlay above it.
func card_layer_alpha() -> float:
	if mode == Mode.INACTIVE:
		return 0.0
	return 1.0 - world_reveal()

## Show the whole corridor as real relief behind this controller's outlines and labels, in
## place of the card grid (C50, ADR 0025). Locked sub-areas get the desaturated treatment.
func attach_corridor_map(map: CorridorMap) -> void:
	if _corridor_view != null:
		_corridor_view.queue_free()
		_corridor_view = null
	_corridor = map
	if map == null:
		queue_redraw()
		return
	_corridor_view = CorridorMapView.new()
	_corridor_view.name = "CorridorMapView"
	_corridor_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_corridor_view)
	_corridor_view.set_map(map, _locked_ids())
	_sync_corridor()
	queue_redraw()

## Whether the corridor map stands in for the card grid.
func has_corridor_map() -> bool:
	return _corridor_view != null

## The corridor view, for the shot tool and the tests.
func corridor_view() -> CorridorMapView:
	return _corridor_view

func _locked_ids() -> Array:
	var ids: Array = []
	for id: int in _sub_areas:
		if not is_sub_area_unlocked(id):
			ids.append(id)
	ids.sort()
	return ids

## How far the camera has flown from the whole corridor toward the focused sub-area, 0..1: the
## zoom's position between ZOOM_MIN and the zoom where the live world starts to show, on a log scale.
func corridor_fly() -> float:
	var end_zoom := deactivate_px() / BASE_TILE_FLAT_TO_FLAT_PX
	return clampf(log(zoom / ZOOM_MIN) / log(end_zoom / ZOOM_MIN), 0.0, 1.0)

# Point the corridor view at the current zoom and focus, fade it out as the live world comes up.
func _sync_corridor() -> void:
	if _corridor_view == null:
		return
	var alpha := card_layer_alpha()
	_corridor_view.modulate.a = alpha
	_corridor_view.viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS \
			if alpha > 0.0 else SubViewport.UPDATE_DISABLED
	_corridor_view.set_locked(_locked_ids())
	_corridor_view.set_fly(corridor_fly(), _corridor.centre_of(focused_sub_area_id))

## Pick a sub-area on the corridor map: focus it, and if it is open fly in to its live world.
## A locked one only takes the focus (the camera drifts toward it, no closer than the lock allows).
func select_sub_area(sub_area_id: int) -> void:
	if mode != Mode.WORLD or not _sub_areas.has(sub_area_id):
		return
	set_focused_sub_area(sub_area_id)
	if is_sub_area_unlocked(sub_area_id):
		_fly_goal_zoom = activate_px() / BASE_TILE_FLAT_TO_FLAT_PX * FLY_IN_ZOOM_MARGIN
	else:
		_fly_goal_zoom = 0.0
		zoom_blocked.emit(sub_area_id)
	_sync_corridor()
	queue_redraw()

## Advance a running fly-in by `delta` seconds: the zoom eases toward its goal on a log scale.
func advance_fly(delta: float) -> void:
	if _fly_goal_zoom <= 0.0 or mode != Mode.WORLD:
		_fly_goal_zoom = 0.0
		return
	var span := log(_fly_goal_zoom / ZOOM_MIN)
	var rate := span / FLY_IN_SECONDS
	var next := zoom * exp(rate * delta)
	if next >= _fly_goal_zoom or rate <= 0.0:
		next = _fly_goal_zoom
		_fly_goal_zoom = 0.0
	set_zoom(next)

## Hand this controller the world view to frame while the live world shows
## through (ADR 0021). `tiles_of(sub_area_id) -> Array` returns the hex
## coordinates of the sub-area to frame. The view's own framing is saved when
## the reveal starts and restored, exactly, when it ends.
func attach_world_view(view: WorldView, tiles_of: Callable) -> void:
	_world_view = view
	_world_tiles_of = tiles_of
	_framing_saved = false
	_sync_world_view()

## Hand this controller the HUD panels the header must stay clear of:
## `zones() -> Array[Rect2]` returns their rectangles in screen pixels. The HUD
## sits on a layer above this one, so the header takes the gap they leave.
func attach_reserved_zones(zones: Callable) -> void:
	_reserved_zones = zones
	queue_redraw()

## The header zone's rectangle in screen pixels, for panels that must stay clear of it.
func header_zone_rect() -> Rect2:
	return _card_layout()["header_rect"]

## Hand this controller the hover resolvers (PRD rules 8–9). `pick(screen_position)
## -> Dictionary` returns the segment record under a screen point, or {};
## `is_dangerous(coord: Vector2i) -> bool` is true for an `is_impassable` or
## `is_hazardous` tile. The controller highlights only segments with at least
## one such tile, so plain terrain highlights nothing.
func attach_hover_picker(pick: Callable, is_dangerous: Callable) -> void:
	_hover_pick = pick
	_tile_is_dangerous = is_dangerous

## Hand this controller the tooltip label source: `label_of(segment_id: String)
## -> String` returns the segment's short connectivity label from the overlay's
## cached scores, or "" when it has none.
func attach_hover_label(label_of: Callable) -> void:
	_hover_label_of = label_of

## Update the hover highlight for a cursor at `screen_position` (screen pixels).
## Segment mode only; anywhere else it clears.
func update_hover(screen_position: Vector2) -> void:
	_update_card_hover(screen_position)
	if mode != Mode.SEGMENT or not _hover_pick.is_valid() or not _tile_is_dangerous.is_valid():
		clear_hover()
		return
	var seg: Dictionary = _hover_pick.call(screen_position)
	var tiles: Array[Vector2i] = []
	var dangerous := false
	for pair: Array in seg.get("tiles", []):
		var coord := Vector2i(int(pair[0]), int(pair[1]))
		tiles.append(coord)
		dangerous = dangerous or bool(_tile_is_dangerous.call(coord))
	if not dangerous:
		tiles.clear()
	_hover_screen_position = screen_position
	_set_hover_label(_label_for(seg) if dangerous else "")
	_set_hover_tiles(tiles)
	if not hover_label.is_empty():
		queue_redraw()   # the tooltip follows the cursor

## Which card is under `screen_position`, or 0. Only while the card grid shows.
func card_at(screen_position: Vector2) -> int:
	if mode != Mode.WORLD or card_layer_alpha() <= 0.0:
		return 0
	if _corridor_view != null:
		return _corridor_view.sub_area_at_screen(screen_position)
	var layout := _card_layout()
	for id: int in layout["rects"]:
		if (layout["rects"][id] as Rect2).has_point(screen_position):
			return id
	return 0

func _update_card_hover(screen_position: Vector2) -> void:
	var id := card_at(screen_position)
	if id == _hovered_card_id and (id == 0 or screen_position == _hover_position):
		return
	_hovered_card_id = id
	_hovered_sub_area_id = id
	_hover_position = screen_position
	queue_redraw()

## The HUD panels resize a frame after a text-scale change; redraw when they move.
func _process(delta: float) -> void:
	if mode == Mode.INACTIVE:
		return
	if _fly_goal_zoom > 0.0:
		advance_fly(delta)
	if _corridor_view != null and _corridor_view.camera_moving():
		queue_redraw()   # the outlines follow the camera
	if not _reserved_zones.is_valid():
		return
	var zones: Array[Rect2] = []
	zones.assign(_reserved_zones.call())
	if zones != _reserved_zones_seen:
		_reserved_zones_seen = zones
		queue_redraw()

func _on_event_bus_text_scale_changed(_factor: float) -> void:
	queue_redraw()

# --- touch (C45): the InputRouter's intents while this screen is open ---------

## Hand this controller the router's feed: `route(event: InputEvent) -> void`.
func attach_touch_router(route: Callable) -> void:
	_route_touch = route

## A finger tapped at `screen_position`. In segment mode it picks the road
## there, as a click does. On the card grid it pins that card's summary (the
## hover tooltip), and a second tap on it, or a tap off it, takes it down.
func tap_at(screen_position: Vector2) -> void:
	if mode == Mode.SEGMENT:
		end_touch_inspect()
		segment_clicked.emit(screen_position)
		return
	if mode != Mode.WORLD:
		return
	var id := card_at(screen_position)
	if _corridor_view != null and id != 0:
		end_touch_inspect()
		select_sub_area(id)
	elif id != 0 and id != _hovered_card_id:
		inspect_at(screen_position)
	else:
		end_touch_inspect()

## A long-press at `screen_position`: show what hovering there shows (the
## road's highlight and connectivity label, or a card's summary). It stays up
## until the next tap, drag or pinch.
func inspect_at(screen_position: Vector2) -> void:
	_touch_inspect = true
	update_hover(screen_position)
	queue_redraw()

## Take down any fact a finger put up.
func end_touch_inspect() -> void:
	if not _touch_inspect:
		return
	_touch_inspect = false
	clear_hover()
	_hovered_card_id = 0
	queue_redraw()

## A pinch by `factor` (> 1 spreads, zooming in), in whole zoom steps as a
## trackpad pinch is.
func zoom_by_factor(factor: float) -> void:
	end_touch_inspect()
	_apply_magnify(factor)

## Top-left of a `box`-sized tooltip for a finger at `finger`: wholly above it
## with TOUCH_TOOLTIP_CLEARANCE to spare, or below it by the same gap when that
## would leave the top of the screen. Callers still clamp it to the screen.
static func touch_tooltip_position(finger: Vector2, box: Vector2) -> Vector2:
	var y := finger.y - TOUCH_TOOLTIP_CLEARANCE - box.y
	if y < 0.0:
		y = finger.y + TOUCH_TOOLTIP_CLEARANCE
	return Vector2(finger.x - TOUCH_TOOLTIP_LEFT, y)

## True while the facts on screen were put up by a finger.
func is_touch_inspect() -> bool:
	return _touch_inspect

## Drop the hover highlight.
func clear_hover() -> void:
	var none: Array[Vector2i] = []
	_set_hover_label("")
	_set_hover_tiles(none)

func _label_for(seg: Dictionary) -> String:
	if not _hover_label_of.is_valid() or not seg.has("id"):
		return ""
	return String(_hover_label_of.call(String(seg["id"])))

func _set_hover_label(label: String) -> void:
	if label == hover_label:
		return
	hover_label = label
	queue_redraw()

## Font size of the hover tooltip, at the live text-scale step.
static func tooltip_font_size() -> int:
	return TextScale.size(TextScale.SMALL)

## Screen rect of the hover tooltip for a label of `text_size`, kept inside this
## control; an empty rect when there is no label.
func tooltip_rect(text_size: Vector2) -> Rect2:
	if hover_label.is_empty():
		return Rect2()
	var box := text_size + TOOLTIP_PADDING * 2.0
	var pos := _hover_screen_position + TOOLTIP_OFFSET
	if _touch_inspect:
		pos = touch_tooltip_position(_hover_screen_position, box)
	pos.x = clampf(pos.x, 0.0, maxf(0.0, size.x - box.x))
	pos.y = clampf(pos.y, 0.0, maxf(0.0, size.y - box.y))
	return Rect2(pos, box)

func _set_hover_tiles(tiles: Array[Vector2i]) -> void:
	if tiles == hover_tiles:
		return
	hover_tiles = tiles
	hover_highlight_changed.emit(hover_tiles)

## Set which sub-area the view is centred on (the scene layer decides this from
## camera position); re-applies the lock clamp against the new focus.
func set_focused_sub_area(sub_area_id: int) -> void:
	if not _sub_areas.has(sub_area_id) or sub_area_id == focused_sub_area_id:
		return
	focused_sub_area_id = sub_area_id
	sub_area_focused.emit(sub_area_id)
	set_zoom(zoom)
	_sync_corridor()

func is_sub_area_unlocked(sub_area_id: int) -> bool:
	return bool(_unlocked.get(sub_area_id, false))

## The sub-area's `res://` card-art path, or "" when it still uses the
## placeholder color fill (schema: `data-schemas.md` §4 `card_image`). The
## field is JSON `null` for every sub-area without art yet, not absent, so
## the null case is handled explicitly rather than relying on `Dictionary.get`'s
## missing-key default.
func card_image_path(sub_area_id: int) -> String:
	var value = _sub_areas.get(sub_area_id, {}).get("card_image")
	return "" if value == null else String(value)

## The sub-area's card art, loaded ahead of time by `setup()`, or null when it
## has none. It is loaded there and not inside `_draw` because a texture loaded
## for the first time mid-draw is drawn solid white in that frame (ATT-180).
func card_texture(sub_area_id: int) -> Texture2D:
	return _card_textures.get(sub_area_id) as Texture2D

## Mark a sub-area unlocked. Lock state is *driven* by the permissions system
## (Phase 5); this controller only reflects it (PRD non-goal).
func unlock_sub_area(sub_area_id: int) -> void:
	_unlocked[sub_area_id] = true
	_sync_corridor()
	_sync_world_view()
	queue_redraw()

func _on_event_bus_sub_area_unlocked(sub_area_id: int, _entity_id: String) -> void:
	unlock_sub_area(sub_area_id)

# Apply the segment-mode state machine with hysteresis: activate at
# ≥ activate_px() in an unlocked sub-area, deactivate below deactivate_px()
# or when focus lands on a locked sub-area. Both read tile_px(). Leaving also
# honours the request: a view that cannot show a tile below the floor (a 3D
# boom at its farthest on a very tall screen) must not hold the player in.
func _update_mode() -> void:
	if mode == Mode.WORLD:
		if tile_px() >= activate_px() - THRESHOLD_TOLERANCE_PX \
				and is_sub_area_unlocked(focused_sub_area_id):
			mode = Mode.SEGMENT
			segment_mode_entered.emit(focused_sub_area_id)
	elif mode == Mode.SEGMENT:
		var smallest := minf(tile_px(), requested_tile_px())
		if smallest < deactivate_px() - THRESHOLD_TOLERANCE_PX \
				or not is_sub_area_unlocked(focused_sub_area_id):
			mode = Mode.WORLD
			clear_hover()
			segment_mode_exited.emit()

# Frame the world view from this controller's zoom while any of the live
# world shows, centred on the focused sub-area. When the reveal ends, put back
# the framing the player had. The thresholds then read what the view reports,
# so a view that shows a different size than asked (a 3D boom at its limit) is
# judged by the tile on screen, never by the request.
func _sync_world_view() -> void:
	if _world_view == null:
		return
	if _wants_world():
		if not _framing_saved:
			_saved_framing = _world_view.capture_framing()
			_framing_saved = true
		var tiles: Array = []
		if _world_tiles_of.is_valid():
			tiles = _world_tiles_of.call(focused_sub_area_id)
		_world_view.frame_tiles(tiles, requested_tile_px())
	elif _framing_saved:
		_world_view.restore_framing(_saved_framing)
		_framing_saved = false

# Whether the live world should show: always in segment mode, and in world mode
# once the zoom asks for more than the deactivate size over an unlocked focus.
func _wants_world() -> bool:
	if mode == Mode.SEGMENT:
		return true
	return mode == Mode.WORLD and is_sub_area_unlocked(focused_sub_area_id) \
			and requested_tile_px() > deactivate_px()

func _unhandled_input(event: InputEvent) -> void:
	if mode == Mode.INACTIVE:
		return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		exit_selection_mode()
		if is_inside_tree():
			accept_event()

## Mouse handling lives here rather than in `_unhandled_input` because
## `WorldSelectMap.tscn` sets `mouse_filter = MOUSE_FILTER_STOP`: while this
## screen is visible it consumes its own mouse events, so they never reach
## `Main._unhandled_input()`.
##
## Roadmap Phase 2, decision logged 2026-08-06: the world map ships look-only,
## so a click on the opaque card grid must not fall through to a world camera
## the player cannot see. That stop-all-clicks behaviour now applies to world
## view only. Since ADR 0021 segment mode shows the live world, driven by this
## controller's zoom, so the drawn map and the camera agree: a left click there
## is announced as `segment_clicked` for the owner to pick against that camera.
##
## Scroll-to-zoom works in both modes and every other press is swallowed. A Mac
## trackpad reports two-finger scroll as `InputEventPanGesture` and pinch as
## `InputEventMagnifyGesture`, not as wheel buttons, so both zoom here too.
## The controller is hidden while `Mode.INACTIVE`, and a hidden Control is excluded
## from mouse picking, so normal play (build-mode tile clicks) is unaffected.
func _gui_input(event: InputEvent) -> void:
	if mode == Mode.INACTIVE:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if _route_touch.is_valid():
			_route_touch.call(event)
		if is_inside_tree():
			accept_event()
		return
	# Mouse events emulated from a finger: the touch path above owns them, so a
	# pinch's first finger never also "clicks" a road.
	if (event is InputEventMouseButton or event is InputEventMouseMotion) \
			and event.device == InputEvent.DEVICE_ID_EMULATION:
		if is_inside_tree():
			accept_event()
		return
	if event is InputEventMouseMotion:
		_touch_inspect = false
		update_hover(event.position)
		return
	if event is InputEventPanGesture or event is InputEventMagnifyGesture:
		if event is InputEventPanGesture:
			_apply_pan(event.delta.y)
		else:
			_apply_magnify(event.factor)
		if is_inside_tree():
			accept_event()
		return
	if not (event is InputEventMouseButton and event.pressed):
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom_in()
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom_out()
	elif event.button_index == MOUSE_BUTTON_LEFT and mode == Mode.SEGMENT:
		segment_clicked.emit(event.position)
	elif event.button_index == MOUSE_BUTTON_LEFT and mode == Mode.WORLD and _corridor_view != null:
		var picked := card_at(event.position)
		if picked != 0:
			select_sub_area(picked)
	# Every press, wheel or not, stops here — nothing falls through to the world.
	if is_inside_tree():
		accept_event()

# --- world-zoom card rendering (segment mode draws only the header) ---

func _draw() -> void:
	if mode == Mode.INACTIVE or _sub_areas.is_empty():
		return
	var font := ThemeDB.fallback_font
	var card_alpha := card_layer_alpha()
	var layout := _card_layout()
	if card_alpha > 0.0 and _corridor_view != null:
		_draw_corridor_overlay(font, card_alpha)
	elif card_alpha > 0.0:
		_draw_card_grid(font, card_alpha, layout)
	# Backed like the HUD's clusters: over the live world the panel keeps it readable.
	var header_size := TextScale.size(TextScale.SMALL)
	var zone: Rect2 = layout["header_rect"]
	var style := StyleBoxFlat.new()
	style.bg_color = Hud.PANEL_COLOR
	style.set_corner_radius_all(Hud.PANEL_CORNER_RADIUS)
	draw_style_box(style, zone)
	var text_pos := zone.position + Vector2(float(Hud.PANEL_PADDING),
			float(Hud.PANEL_PADDING) + font.get_ascent(header_size))
	draw_multiline_string(font, text_pos, layout["header"], HORIZONTAL_ALIGNMENT_CENTER,
			layout["header_width"], header_size, -1, COLOR_TEXT)
	if card_alpha > 0.0 and _hovered_card_id != 0:
		_draw_tooltip(font, _hovered_card_id)
	_draw_hover_tooltip(font)

# The 12 outlines over the relief, each labelled with its name once it is big enough to read.
# Open sub-areas glow gold; locked ones stay a quiet pale line (the terrain under them is desaturated).
func _draw_corridor_overlay(font: Font, alpha: float) -> void:
	var font_size := TextScale.size(TextScale.SMALL)
	var ids: Array = _sub_areas.keys()
	ids.sort()
	var placed: Array[Rect2] = []
	# Open and hovered sub-areas claim their label first, so a crowded stretch never hides them.
	var order: Array = ids.filter(func(i: int) -> bool: return is_sub_area_unlocked(i) or i == _hovered_sub_area_id)
	order.append_array(ids.filter(func(i: int) -> bool: return not order.has(i)))
	for id: int in order:
		var outline := _corridor_view.outline_on_screen(id)
		if outline.size() < 3:
			continue
		var open := is_sub_area_unlocked(id)
		var colour := COLOR_OUTLINE_OPEN if open else COLOR_OUTLINE_LOCKED
		var width := OUTLINE_WIDTH_OPEN if open else OUTLINE_WIDTH
		if id == _hovered_sub_area_id:
			colour = COLOR_OUTLINE_HOVER
			width = OUTLINE_WIDTH_OPEN
		draw_polyline(outline, _faded(colour, alpha), width, true)
		var box := Rect2(outline[0], Vector2.ZERO)
		for p: Vector2 in outline:
			box = box.expand(p)
		if maxf(box.size.x, box.size.y) < LABEL_MIN_OUTLINE_PX and not open:
			continue
		_draw_outline_label(font, font_size, id, open, alpha, placed)

func _draw_outline_label(font: Font, font_size: int, id: int, open: bool, alpha: float,
		placed: Array[Rect2]) -> void:
	var label := String(_sub_areas[id].get("name", str(id)))
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var anchor := _corridor_view.cell_to_screen(_corridor.centre_of(id))
	if anchor == Vector2.INF:
		return
	var pad := Vector2(5.0, 2.0)
	var rect := Rect2(anchor - Vector2(text_size.x * 0.5, 0.0) - pad,
			text_size + pad * 2.0)
	for other: Rect2 in placed:
		if other.intersects(rect):
			return
	placed.append(rect)
	draw_rect(rect, _faded(COLOR_LABEL_SCRIM, alpha))
	draw_string(font, rect.position + pad + Vector2(0.0, font.get_ascent(font_size)), label,
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size,
			_faded(COLOR_TEXT if open else COLOR_TEXT_DIM, alpha))
	if not open:
		_draw_lock_glyph(rect.position + Vector2(-20.0, -2.0), alpha)

func _draw_hover_tooltip(font: Font) -> void:
	if hover_label.is_empty():
		return
	var font_size := tooltip_font_size()
	var text_size := font.get_string_size(
			hover_label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var rect := tooltip_rect(text_size)
	draw_rect(rect, COLOR_TOOLTIP_BACKING)
	var baseline := rect.position + TOOLTIP_PADDING + Vector2(0.0, font.get_ascent(font_size))
	draw_string(font, baseline, hover_label, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			font_size, COLOR_TEXT)

## The header for the current mode: names the focused area, says what to do next,
## and keeps the px/tile readout and the Esc hint (ATT-176).
func _header_text() -> String:
	var area_name := String(_sub_areas.get(focused_sub_area_id, {}).get("name", str(focused_sub_area_id)))
	if _profile.touch:
		if mode == Mode.WORLD and _corridor_view != null:
			return "Yellowstone to Yukon — tap an open sub-area to fly in, or pinch to zoom"
		if mode == Mode.WORLD:
			return "%s — pinch to zoom in, then pick a road to cross (%.1f px/tile)" \
					% [area_name, tile_px()]
		return "%s — tap a road to pick it (%.1f px/tile) · pinch to zoom" % [area_name, tile_px()]
	if mode == Mode.WORLD and _corridor_view != null:
		return "Yellowstone to Yukon — click an open sub-area to fly in, or scroll to zoom · Esc to exit"
	if mode == Mode.WORLD:
		return "%s — zoom in to pick a road to cross (%.1f px/tile) · Esc to exit" \
				% [area_name, tile_px()]
	return "%s — click a road to pick it (%.1f px/tile) · scroll or pinch to zoom · Esc to exit" \
			% [area_name, tile_px()]

## The header zone: the gap between the HUD's left and right panels, at the HUD's
## top margin, tall enough for the header wrapped to that width (ATT-168).
## Returns { rect: Rect2, text_width: float, panels_bottom: float } (the lowest edge of the HUD panels, 0 when none). Without HUD panels it spans the
## control between the HUD margins.
func _header_zone(font: Font, header: String, width: float) -> Dictionary:
	var left := Hud.STACK_MARGIN + _profile.insets.left
	var right := width - Hud.STACK_MARGIN - _profile.insets.right
	var top := Hud.STACK_MARGIN + _profile.insets.top
	var panels_bottom := 0.0
	if _reserved_zones.is_valid():
		var zones: Array = _reserved_zones.call()
		for zone: Rect2 in zones:
			panels_bottom = maxf(panels_bottom, zone.end.y)
			if zone.size.x > width * FULL_WIDTH_ZONE_FRACTION:
				top = maxf(top, zone.end.y + HEADER_ZONE_GAP)   # the phone's top bar: sit below it
			elif zone.get_center().x < width * 0.5:
				left = maxf(left, zone.end.x + HEADER_ZONE_GAP)
			else:
				right = minf(right, zone.position.x - HEADER_ZONE_GAP)
	if right - left < HEADER_MIN_WIDTH:   # the panels leave no room: keep a readable strip
		right = left + HEADER_MIN_WIDTH
	var pad := float(Hud.PANEL_PADDING)
	var text_width := right - left - pad * 2.0
	var header_h := font.get_multiline_string_size(header, HORIZONTAL_ALIGNMENT_CENTER,
			text_width, TextScale.size(TextScale.SMALL)).y
	return { "rect": Rect2(left, top, right - left, header_h + pad * 2.0),
			"text_width": text_width, "panels_bottom": panels_bottom }

# Header zone, and the card grid it pushes down: card size scales with TextScale,
# then shrinks vertically if needed so every row fits the control (1280x720 at the
# largest step). Returns { header, header_width, header_rect, card_size, rects: id → Rect2 }.
func _card_layout() -> Dictionary:
	var font := ThemeDB.fallback_font
	var width := size.x if size.x > 0.0 else GRID_ORIGIN.x * 2.0 + GRID_COLS * (CARD_SIZE.x * TextScale.factor() + CARD_GAP)
	var height := size.y if size.y > 0.0 else FALLBACK_HEIGHT
	var header := _header_text()
	var header_zone := _header_zone(font, header, width)
	var header_rect: Rect2 = header_zone["rect"]
	# The grid starts below the header zone and below the HUD's top panels, which sit
	# on a layer above it and would cover the top-left cards (ATT-168).
	var top := maxf(header_rect.end.y, float(header_zone["panels_bottom"])) + HEADER_MARGIN
	var ids: Array = _sub_areas.keys()
	ids.sort()
	var rows := maxi(1, int(ceil(ids.size() / float(GRID_COLS))))
	var card := CARD_SIZE * TextScale.factor()
	var col_w := maxf((width - GRID_ORIGIN.x * 2.0 - CARD_GAP * (GRID_COLS - 1)) / GRID_COLS, 1.0)
	card.x = minf(card.x, col_w)
	var row_h := (height - top - _grid_bottom_margin() - CARD_GAP * (rows - 1)) / rows
	card.y = minf(card.y, maxf(row_h, 1.0))
	# Every name must fit inside its card: never shorter than the tallest wrapped name plus the insets.
	card.y = maxf(card.y, _tallest_name_height(font, card.x - CARD_TEXT_INSET * 2.0) + CARD_TEXT_INSET * 2.0)
	var rects := {}
	for i: int in ids.size():
		var col := i % GRID_COLS
		var row := (rows - 1) - int(floor(i / float(GRID_COLS)))   # south at the bottom, north on top
		rects[ids[i]] = Rect2(Vector2(GRID_ORIGIN.x + col * (card.x + CARD_GAP),
				top + row * (card.y + CARD_GAP)), card)
	return { "header": header, "header_width": header_zone["text_width"], "header_rect": header_rect, "card_size": card, "rects": rects }

## The height of the tallest sub-area name wrapped to `text_width` at the current small size,
## capped at CARD_MAX_NAME_LINES lines.
func _tallest_name_height(font: Font, text_width: float) -> float:
	var tallest := 0.0
	for sub_area: Dictionary in _sub_areas.values():
		var label := String(sub_area.get("name", ""))
		tallest = maxf(tallest, font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_LEFT,
				text_width, TextScale.size(TextScale.SMALL), CARD_MAX_NAME_LINES).y)
	return tallest

func _draw_card_grid(font: Font, alpha: float, layout: Dictionary) -> void:
	var backdrop := COLOR_BACKDROP
	backdrop.a *= alpha
	draw_rect(Rect2(Vector2.ZERO, size), backdrop)
	for id: int in layout["rects"]:
		_draw_sub_area_card(font, layout["rects"][id], id, alpha)

func _draw_sub_area_card(font: Font, rect: Rect2, sub_area_id: int, alpha: float) -> void:
	var unlocked := is_sub_area_unlocked(sub_area_id)
	var texture := card_texture(sub_area_id)
	var has_art := texture != null
	if has_art:
		# Reuse the existing locked/unlocked colors as a tint rather than a fill —
		# COLOR_LOCKED darkens the art to the same desaturated-lock treatment the
		# placeholder cards use (PRD rule 5), with no shader needed.
		draw_texture_rect(texture, rect, false,
				_faded(Color.WHITE if unlocked else COLOR_LOCKED, alpha))
	else:
		draw_rect(rect, _faded(COLOR_UNLOCKED if unlocked else COLOR_LOCKED, alpha))
	if sub_area_id == focused_sub_area_id or sub_area_id == _hovered_card_id:
		draw_rect(rect, _faded(Color.WHITE, alpha), false, 2.0)
	var label := String(_sub_areas[sub_area_id].get("name", str(sub_area_id)))
	var font_size := TextScale.size(TextScale.SMALL)
	var text_width := rect.size.x - CARD_TEXT_INSET * 2.0
	var label_h := font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_LEFT,
			text_width, font_size, CARD_MAX_NAME_LINES).y
	if has_art:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, label_h + CARD_TEXT_INSET)),
				_faded(COLOR_LABEL_SCRIM, alpha))
	draw_multiline_string(font, rect.position + Vector2(CARD_TEXT_INSET,
			CARD_TEXT_INSET + font.get_ascent(font_size)), label, HORIZONTAL_ALIGNMENT_LEFT,
			text_width, font_size, CARD_MAX_NAME_LINES,
			_faded(COLOR_TEXT if unlocked else COLOR_TEXT_DIM, alpha))
	if not unlocked:
		_draw_lock_glyph(rect.position + rect.size - Vector2(24.0, 26.0), alpha)

# The hover tooltip: name and summary in a wrapped panel beside the cursor,
# clamped inside the control so it never runs off the viewport.
func _draw_tooltip(font: Font, sub_area_id: int) -> void:
	var font_size := TextScale.size(TextScale.SMALL)
	var text_width := TextScale.size(roundi(TOOLTIP_WIDTH))
	var text := summary_text(sub_area_id)
	var text_size := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT,
			text_width, font_size)
	var panel := Vector2(text_width, text_size.y) + Vector2.ONE * TOOLTIP_PAD * 2.0
	var pos := _hover_position + TOOLTIP_CURSOR_OFFSET
	if _touch_inspect:
		pos = touch_tooltip_position(_hover_position, panel)
	var bounds := size if size != Vector2.ZERO else Vector2(1280.0, FALLBACK_HEIGHT)
	pos = pos.clamp(Vector2.ZERO, (bounds - panel).max(Vector2.ZERO))
	draw_rect(Rect2(pos, panel), COLOR_TOOLTIP_BG)
	draw_multiline_string(font, pos + Vector2(TOOLTIP_PAD, TOOLTIP_PAD + font.get_ascent(font_size)),
			text, HORIZONTAL_ALIGNMENT_LEFT, text_width, font_size, -1, COLOR_TEXT)

# A small padlock: shackle arc over a body rect (the lock indicator, PRD rule 5).
func _draw_lock_glyph(at: Vector2, alpha: float) -> void:
	var color := _faded(COLOR_LOCK_GLYPH, alpha)
	draw_arc(at + Vector2(8.0, 4.0), 5.0, PI, TAU, 12, color, 2.0)
	draw_rect(Rect2(at + Vector2(1.0, 4.0), Vector2(14.0, 11.0)), color)

# `color` with its alpha scaled by the card layer's fade.
static func _faded(color: Color, alpha: float) -> Color:
	return Color(color, color.a * alpha)
