## Designer-tunable constants for the simulation clock, agent rendering, animal
## goal-selection, and population dynamics (data-schemas §10; ADRs 0009/0010/0011).
## No magic numbers inline.
class_name SimulationConstants
extends RefCounted

# --- clock / time ---
const SIM_TICK_SECONDS := 0.1              # real seconds per sim tick at 1x
const SEASON_REAL_MINUTES := 15            # real minutes per season at 1x
const DAYS_PER_SEASON := 90                # in-game days per season
const TICKS_PER_DAY := 100                 # sim ticks per in-game day (0.1 s/tick, architecture §4)

# --- zoom / feedback ---
const SEGMENT_ZOOM_ACTIVATE_PX := 16       # tile flat-to-flat px to enter segment mode
const SEGMENT_ZOOM_DEACTIVATE_PX := 12     # hysteresis: px to leave segment mode
# The 3D view measures the same thing at the camera's focus (ADR 0023), but the far
# edge of a tilted view reads smaller. Re-tuned in C56 so that at the default tilt
# the farthest tile in view reads at the 2D values (16 and 12) when these trip.
const SEGMENT_ZOOM_3D_ACTIVATE_PX := 20    # tile flat-to-flat px at the focus to enter segment mode in 3D
const SEGMENT_ZOOM_3D_DEACTIVATE_PX := 15  # hysteresis: px at the focus to leave segment mode in 3D
const CROSSING_FEEDBACK_COALESCE_SECONDS := 2.0  # "+N" coalescing window

# --- progression ---
const TRUST_THRESHOLD_DEFAULT := 100

# --- agent rendering (ADR 0009) ---
const MAX_AGENTS_PER_VISIBLE_PATCH := 8    # rendered cap per species per visible patch
const AGENT_REPRESENTATION := 25           # count units per rendered agent
const INITIAL_SEED_FRACTION := 0.6         # fraction of capacity used to seed count
const SEED_FLOOR_IF_HABITABLE := 1         # min starting count for a resident species

# --- goal selection (ADR 0010) ---
const WANDERLUST_PROB := 0.5               # chance idle animal targets another patch
const GOAL_QUALITY_FLOOR := 10             # floor added to quality in goal weighting
const REPATH_INTERVAL_TICKS := 200         # soft re-path cadence
const IDLE_DWELL_TICKS := 50               # forage dwell at a reached goal
const FORAGE_RADIUS_TILES := 3             # local-forage wander radius
const MOTIVATION_DISTANCE_MULT := 1.0      # baseline goal-distance willingness
const MIGRATION_MOTIVATION_MULT := 1.5     # extra goal-distance willingness in a migration season (Q9 proposal)

# --- seasonal presence (Q9, decided 2026-10-16; roadmap Phase 4 Decision logged) ---
# Both tables are keyed by a species' `seasonal_pattern` (data-schemas §3). Season
# names are literals, not SeasonManager constants, so this file stays free of
# dependencies on the systems that read it.
# Seasons a pattern is away from the world. Only hibernators leave, and only in
# winter; elk and pronghorn (seasonal_migration) stay all year.
const ABSENCE_SEASONS := {
	"resident": [],
	"seasonal_migration": [],
	"elevational_migration": [],
	"hibernates": ["winter"],
}
# Seasons a pattern migrates in (goal-distance willingness rises by MIGRATION_MOTIVATION_MULT).
const MIGRATION_SEASONS := {
	"resident": [],
	"seasonal_migration": ["spring", "fall"],
	"elevational_migration": ["spring", "fall"],
	"hibernates": [],
}
# Uncovered hazards cost this multiple of base move cost: animals detour around a
# road when a safe route exists, but still risk one when the goal is otherwise
# unreachable (simulation-design §2; default 4.0). NOTE: specified in
# simulation-design §2 but absent from data-schemas §10 — added here to close that
# gap; reconcile §10 when that doc is next edited.
const HAZARD_AVOIDANCE_MULT := 4.0

# --- population dynamics (ADR 0011) ---
const CAPACITY_PER_HABITAT_TILE := 0.5     # base carrying-capacity density
const QUALITY_CAPACITY_FLOOR_FRAC := 0.5   # floor on the quality factor scaling capacity
const RECOVERY_APPROACH_FRAC := 0.2        # fraction of the gap to capacity closed per month
const RECOVERY_MIN_STEP := 1               # minimum monthly recovery
const DECLINE_STEP := 2                     # gentle monthly count loss in a sub-viable patch
const RE_ESTABLISH_SEED := 2               # immigration seed on local re-establishment

# --- 3D view: hex geometry (ADR 0023 decision 5) ---
# Shared by the placeholder prisms and every later tile and crossing asset.
# Pointy-top, origin at the hex centre on its top surface.
const HEX_FLAT_TO_FLAT := 2.0              # world units between opposite flat sides (about 1 km)
const HEX_SKIRT := 1.0                     # world units of side wall below the top surface
const HEX_ELEVATION_STEP := 0.25           # world units per unit of a world file's `elevation`

# --- 3D view: orbit camera limits (ADR 0023 "Camera") ---
# Pitch is the boom's angle above the ground plane. The top edge of the view
# looks CAMERA_FOV_DEG / 2 above the boom, so CAMERA_PITCH_MIN_DEG must stay
# above half the field of view or the horizon comes into view (a test pins it).
const CAMERA_FOV_DEG := 40.0               # vertical field of view
const CAMERA_PITCH_MIN_DEG := 35.0         # shallowest tilt: the top edge still looks 15 deg below the horizon
const CAMERA_PITCH_MAX_DEG := 82.0         # steepest tilt: almost straight down, short of the look-at pole
const CAMERA_PITCH_DEFAULT_DEG := 55.0     # opening tilt
const CAMERA_DISTANCE_MIN := 8.0           # closest boom length: a tile fills about a fifth of the view height
const CAMERA_DISTANCE_MAX := 260.0         # farthest boom length: a whole 80-hex sub-area fits across
const CAMERA_ZOOM_STEP := 1.15             # boom length factor per wheel notch
const CAMERA_PAN_GESTURE_ZOOM_PER_UNIT := 0.25  # zoom notches per unit of trackpad two-finger scroll
const CAMERA_DRAG_THRESHOLD_PX := 6.0      # a left press moves this far before it becomes a pan
const CAMERA_DRAG_ROTATE_DEG_PER_PX := 0.3 # right-drag: yaw per pixel of horizontal travel
const CAMERA_DRAG_TILT_DEG_PER_PX := 0.25  # middle-drag or two-finger vertical drag: pitch per pixel
const CAMERA_KEY_ROTATE_DEG_PER_SECOND := 90.0  # Q / E
const CAMERA_KEY_PAN_VIEWS_PER_SECOND := 0.6    # arrows and edge scroll: fraction of the visible ground height per second
const CAMERA_EDGE_SCROLL_MARGIN_PX := 10.0 # pointer this close to a window edge pans
const CAMERA_TERRAIN_CLEARANCE := 0.75     # the camera stays this far above the terrain under it
const CAMERA_PIVOT_MARGIN := 2.0           # the pivot may sit this far outside the sub-area's outer tile centres
