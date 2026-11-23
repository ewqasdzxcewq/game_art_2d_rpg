extends Node2D

const TILE_SIZE := 16
const BORDER_THICKNESS := 32.0
const DEFAULT_WIDTH := 96
const DEFAULT_HEIGHT := 64

export var map_width := DEFAULT_WIDTH
export var map_height := DEFAULT_HEIGHT

onready var floor_map: TileMap = $Floor
onready var overlay_map: TileMap = $Floor/Overlay
onready var solid_map: TileMap = $Floor/Solid
onready var decor_map: TileMap = $Floor/Decor
onready var desert_decor_map: TileMap = $Floor/DesertDecor
onready var props: YSort = $Middleground/Props
onready var player = $Middleground/Player
onready var camera: Camera2D = $Middleground/Player/Camera2D
onready var border: StaticBody2D = $Border
onready var spawn: Position2D = $Spawn
onready var ground_variation: Polygon2D = $GroundVariation

func _ready() -> void:
	_apply_spawn()
	rebuild_border()
	_update_camera_limits()
	_update_ground_variation()

func arena_size() -> Vector2:
	return Vector2(map_width * TILE_SIZE, map_height * TILE_SIZE)

func _apply_spawn() -> void:
	if player == null or spawn == null:
		return
	player.position = spawn.position
	player.use_checkpoint = false

func rebuild_border() -> void:
	for child in border.get_children():
		child.queue_free()
	var size := arena_size()
	var half := BORDER_THICKNESS / 2.0
	var horizontal := Vector2(size.x / 2.0 + BORDER_THICKNESS, half)
	var vertical := Vector2(half, size.y / 2.0 + BORDER_THICKNESS)
	_add_border_shape(Vector2(size.x / 2.0, -half), horizontal)
	_add_border_shape(Vector2(size.x / 2.0, size.y + half), horizontal)
	_add_border_shape(Vector2(-half, size.y / 2.0), vertical)
	_add_border_shape(Vector2(size.x + half, size.y / 2.0), vertical)

func _add_border_shape(at: Vector2, extents: Vector2) -> void:
	var rect := RectangleShape2D.new()
	rect.extents = extents
	var shape := CollisionShape2D.new()
	shape.shape = rect
	shape.position = at
	border.add_child(shape)

func _update_camera_limits() -> void:
	if camera == null:
		return
	var size := arena_size()
	camera.limit_left = 0
	camera.limit_top = 0
	camera.limit_right = int(size.x)
	camera.limit_bottom = int(size.y)

func _update_ground_variation() -> void:
	if ground_variation == null:
		return
	var size := arena_size()
	ground_variation.polygon = PoolVector2Array([
		Vector2.ZERO,
		Vector2(size.x, 0),
		size,
		Vector2(0, size.y),
	])

func layer_maps() -> Dictionary:
	return {
		"Floor": floor_map,
		"Overlay": overlay_map,
		"Solid": solid_map,
		"Decor": decor_map,
		"DesertDecor": desert_decor_map,
	}
