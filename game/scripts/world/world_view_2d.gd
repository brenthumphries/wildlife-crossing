## The 2D world view: the placeholder sheared axial-to-pixel projection and a
## Camera2D, behind the WorldView seam (ADR 0023 step 4). The projection
## statics here are the single source of truth for 2D drawing.
class_name WorldView2D
extends WorldView

## Distance between neighbouring tile centres in world (canvas) pixels, so a
## hex's flat-to-flat width is this too. On-screen tile size is this times
## the camera zoom.
const TILE_PX := 24.0
const TILE_FLAT_TO_FLAT_PX := TILE_PX
## Each row of the pointy-top layout sits half a tile right of the one above...
const ROW_SHEAR := 0.5
## ...and this fraction of a tile below it (about sqrt(3)/2, ADR 0023 decision 5).
const ROW_STEP := 0.87

## The camera this view frames through. Null leaves framing a no-op and the
## screen equal to the world, which is what the pure tests use.
var camera: Camera2D

func _init(view_camera: Camera2D = null) -> void:
	camera = view_camera

## The centre of tile `c` in world (canvas) pixels. The basis is sheared, so
## naive `c * TILE_PX` lands in the wrong place and drifts as `c.y` grows.
static func px_at_coord(c: Vector2i) -> Vector2:
	return Vector2(c.x * TILE_PX + c.y * TILE_PX * ROW_SHEAR, c.y * TILE_PX * ROW_STEP)

## Inverse of `px_at_coord`: the tile under a point in world (canvas) pixels.
## Inverts the sheared basis then rounds.
static func coord_at_px(p: Vector2) -> Vector2i:
	var r := p.y / (TILE_PX * ROW_STEP)
	var q := (p.x - r * TILE_PX * ROW_SHEAR) / TILE_PX
	return Vector2i(roundi(q), roundi(r))

## The centre of the projected bounding box of `coords`, in world pixels.
## ZERO when empty.
static func centre_px(coords: Array) -> Vector2:
	if coords.is_empty():
		return Vector2.ZERO
	var first := px_at_coord(coords[0])
	var bounds := Rect2(first, Vector2.ZERO)
	for c: Vector2i in coords:
		bounds = bounds.expand(px_at_coord(c))
	return bounds.get_center()

## The tile under `screen_position` when the canvas is drawn through `canvas`
## (the viewport's canvas transform, which carries the camera). Pure.
static func tile_under(screen_position: Vector2, canvas: Transform2D) -> Vector2i:
	return coord_at_px(canvas.affine_inverse() * screen_position)

func tile_to_world(c: Vector2i) -> Vector3:
	var p := px_at_coord(c)
	return Vector3(p.x, p.y, 0.0)

func screen_to_tile(screen_position: Vector2) -> Vector2i:
	return tile_under(screen_position, canvas_transform())

func frame_tiles(coords: Array, on_screen_tile_px: float) -> void:
	if camera == null:
		return
	var scale := on_screen_tile_px / TILE_FLAT_TO_FLAT_PX
	camera.zoom = Vector2(scale, scale)
	if not coords.is_empty():
		camera.position = centre_px(coords)

func on_screen_tile_px() -> float:
	if camera == null:
		return TILE_FLAT_TO_FLAT_PX
	return TILE_FLAT_TO_FLAT_PX * camera.zoom.x

func capture_framing() -> Dictionary:
	if camera == null:
		return {}
	return { "position": camera.position, "zoom": camera.zoom }

func restore_framing(framing: Dictionary) -> void:
	if camera == null or framing.is_empty():
		return
	camera.position = framing["position"]
	camera.zoom = framing["zoom"]

## The viewport's canvas transform (camera included) once the camera is in
## the tree; identity before that.
func canvas_transform() -> Transform2D:
	if camera != null and camera.is_inside_tree():
		return camera.get_viewport().get_canvas_transform()
	return Transform2D.IDENTITY
