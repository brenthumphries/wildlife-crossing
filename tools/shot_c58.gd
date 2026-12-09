## Render the C58 contact sheet: every tile model side by side under the renderer's own light.
## Needs a window. From the repo root:
##   godot --path game -s ../tools/shot_c58.gd -- --out=docs/plan/sprint/shots/C58
extends SceneTree

const SPACING := 3.0
const COLUMNS := 8
const WINDOW_SIZE := Vector2i(1600, 900)
const MAX_WIDTH := 1600
const SETTLE_FRAMES := 12
const LABEL_PIXEL_SIZE := 0.011
const LABEL_DROP := 1.75
## Where the camera looks from: the game's opening tilt, backed off to fit the sheet.
const SHEET_DISTANCE := 30.0

var _out_dir := "docs/plan/sprint/shots/C58"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			_out_dir = arg.substr("--out=".length())
	_run.call_deferred()

func _run() -> void:
	DisplayServer.window_set_size(WINDOW_SIZE)
	var holder := WorldRenderer3D.new()  # only for its light and environment
	root.add_child(holder)
	await process_frame
	holder.base.visible = false
	var names: Array[String] = []
	for id: String in WorldRenderer3D.TILE_VARIANTS:
		names.append("tile_" + id)
	for id: String in WorldRenderer3D.TILE_VARIANTS:
		if int(WorldRenderer3D.TILE_VARIANTS[id]) > 1:
			names.append("tile_" + id + "_v2")
	names.append("crossing_overpass_forest")
	var sheet := Node3D.new()
	root.add_child(sheet)
	var rows := ceili(float(names.size()) / COLUMNS)
	for i in names.size():
		var scene := load(WorldRenderer3D.MODEL_DIR + names[i] + ".glb") as PackedScene
		var node := scene.instantiate() as Node3D
		node.position = Vector3((i % COLUMNS - (COLUMNS - 1) * 0.5) * SPACING, 0.0,
				(i / COLUMNS - (rows - 1) * 0.5) * SPACING * 1.4)
		sheet.add_child(node)
		var label := Label3D.new()
		label.text = names[i].trim_prefix("tile_").replace("crossing_","").replace("_v2", " 2").replace("_", " ")
		label.pixel_size = LABEL_PIXEL_SIZE
		label.modulate = Color("#2E4A36")
		label.outline_size = 0
		label.rotation_degrees.x = -90.0
		label.position = node.position + Vector3(0.0, 0.0, LABEL_DROP)
		sheet.add_child(label)
	var camera := Camera3D.new()
	camera.fov = SimulationConstants.CAMERA_FOV_DEG
	root.add_child(camera)
	var pitch := deg_to_rad(SimulationConstants.CAMERA_PITCH_DEFAULT_DEG)
	camera.position = Vector3(0.0, sin(pitch), cos(pitch)) * SHEET_DISTANCE
	camera.look_at(Vector3.ZERO, Vector3.UP)
	for i in SETTLE_FRAMES:
		await process_frame
	var image := root.get_texture().get_image()
	if image.get_width() > MAX_WIDTH:
		image.resize(MAX_WIDTH, image.get_height() * MAX_WIDTH / image.get_width())
	var dir := ProjectSettings.globalize_path("res://").path_join("..").path_join(_out_dir)
	DirAccess.make_dir_recursive_absolute(dir)
	image.save_png(dir.path_join("contact-sheet.png"))
	print("C58 contact sheet saved, %d models" % names.size())
	quit(0)
