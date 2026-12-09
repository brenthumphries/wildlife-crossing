## Tests for AgentBillboards: direction rows under camera rotation, walking state, frame cycling.
extends GutTest

const RIGHT := Vector3.RIGHT
const FORWARD := Vector3.FORWARD
const ROW_COUNT := 8
const ROW_AWAY := 2
const ROW_LEFT := 4
const ROW_TOWARD := 6

func test_heading_rows_with_default_camera() -> void:
	assert_eq(AgentBillboards.direction_row(Vector3.RIGHT, RIGHT, FORWARD), 0)
	assert_eq(AgentBillboards.direction_row(Vector3.FORWARD, RIGHT, FORWARD), ROW_AWAY)
	assert_eq(AgentBillboards.direction_row(Vector3.LEFT, RIGHT, FORWARD), ROW_LEFT)
	assert_eq(AgentBillboards.direction_row(Vector3.BACK, RIGHT, FORWARD), ROW_TOWARD)

func test_row_follows_camera_rotation() -> void:
	# Camera turned a quarter turn: an animal heading world +x now moves toward the camera's left or right.
	var basis := Basis(Vector3.UP, deg_to_rad(90.0))
	var r := basis.x
	var f := -basis.z
	var row := AgentBillboards.direction_row(Vector3.RIGHT, r, f)
	assert_ne(row, 0, "row changes when the camera orbits")
	assert_true(row >= 0 and row < ROW_COUNT)

func test_row_ignores_tilt() -> void:
	var tilted_f := Vector3(0.0, -0.8, -0.6)
	assert_eq(AgentBillboards.direction_row(Vector3.FORWARD, RIGHT, tilted_f), ROW_AWAY)

func test_walking_and_heading() -> void:
	var a := {"coord": Vector2i(2, 2), "path": [Vector2i(1, 2), Vector2i(2, 2)], "idx": 1}
	assert_true(AgentBillboards.is_walking(a))
	var idle := {"coord": Vector2i(2, 2), "path": [], "idx": 0}
	assert_false(AgentBillboards.is_walking(idle))
	assert_almost_eq(AgentBillboards.agent_heading(idle).length(), 1.0, 0.001)
	assert_almost_eq(AgentBillboards.agent_heading(a).length(), 1.0, 0.001)

func test_frame_column_wraps() -> void:
	assert_eq(AgentBillboards.frame_column(0.0, 6.0, 6, 0), 0)
	assert_eq(AgentBillboards.frame_column(1.0, 6.0, 6, 0), 0)
	assert_eq(AgentBillboards.frame_column(0.0, 6.0, 6, 8), 2)

func test_metadata_covers_eight_species() -> void:
	var b := AgentBillboards.new()
	assert_eq(b.meta.get("species", {}).size(), 8)
	assert_true(b.has_species("elk"))
	assert_false(b.has_species("dodo"))
	assert_eq(int(b.meta["directions"]), ROW_COUNT)
	b.free()
