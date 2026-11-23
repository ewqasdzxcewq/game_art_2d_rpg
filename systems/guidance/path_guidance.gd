extends Node

# Paints translucent breadcrumb tiles from the player toward the next story waypoint,
# sticking to authored Road / woodland path / Bridge / mesa cut-through cells.

const CELL := 16
const REACH_DIST := 96.0
const CLEAR_DIST := 64.0
const REFRESH_INTERVAL := 0.75
const MOVE_CELLS_BEFORE_REFRESH := 3
const PATH_STEP := 2
const SKIP_NEAR_PLAYER := 2
const MAX_PAINT := 180
const MAX_SEARCH := 8000
const SNAP_RADIUS := 24
const MESA_TILES := [0, 1]
const SOLID_TUFT := Vector2(0, 2)
const GUIDE_COLOR := Color(0.45, 0.78, 1.0, 0.55)
const PULSE_DIM := Color(0.45, 0.78, 1.0, 0.28)
const PULSE_TIME := 0.9
const CARDINALS := [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]

# Cost weights: keep crumbs on the obvious crossings, not dirt rims.
const COST_PREFERRED := 1
const COST_BRIDGE := 1
const COST_MESA_CUT := 1
const COST_CONNECTOR := 8
const COST_RIM := 40

# Main pilgrimage spine (west spawn → king). Side checkpoints are omitted on purpose.
const WAYPOINT_PATHS := [
	"Middleground/Checkpoints/CheckpointDesert",
	"Middleground/Checkpoints/Checkpoint",
	"Middleground/Checkpoints/CheckpointObject",
	"Middleground/Checkpoints/CheckpointObject4",
	"Middleground/Mobs/KingDeviling",
]

var _walkable := {}
var _preferred := {}
var _bridge_cells := {}
var _mesa_cuts := {}
var _blocked := {}
var _desert: TileMap
var _green: TileMap
var _guidance: TileMap
var _floor: TileMap
var _waypoints := []
var _refresh_left := 0.0
var _last_player_cell := Vector2(INF, INF)
var _painted := []
var _ready_graph := false

onready var _root: Node = get_parent()

func _ready() -> void:
	_floor = _root.get_node("World/Desert Floor Tile") as TileMap
	_desert = _floor
	_green = _root.get_node("World/Greenland") as TileMap
	_build_guidance_map()
	_cache_waypoints()
	set_process(false)
	call_deferred("_finish_setup")

func _finish_setup() -> void:
	_build_graph()
	_ready_graph = true
	set_process(true)
	_refresh_path()
	_start_pulse()

func _process(delta: float) -> void:
	if not _ready_graph:
		return
	_refresh_left -= delta
	var player := _player()
	if player == null:
		return
	var cell := _world_to_cell(player.global_position)
	var moved := cell.distance_to(_last_player_cell)
	if moved >= MOVE_CELLS_BEFORE_REFRESH or _refresh_left <= 0.0:
		_last_player_cell = cell
		_refresh_left = REFRESH_INTERVAL
		_refresh_path()

func _build_guidance_map() -> void:
	_guidance = TileMap.new()
	_guidance.name = "Guidance"
	_guidance.cell_size = Vector2(CELL, CELL)
	_guidance.cell_quadrant_size = 32
	_guidance.position = _floor.position
	_guidance.z_index = -1
	_guidance.collision_layer = 0
	_guidance.collision_mask = 0
	_guidance.tile_set = _make_tile_set()
	_guidance.modulate = GUIDE_COLOR
	_root.get_node("World").add_child(_guidance)

func _make_tile_set() -> TileSet:
	var image := Image.new()
	image.create(CELL, CELL, false, Image.FORMAT_RGBA8)
	image.lock()
	var center := Vector2((CELL - 1) * 0.5, (CELL - 1) * 0.5)
	for y in CELL:
		for x in CELL:
			var dist := Vector2(x, y).distance_to(center) / (CELL * 0.5)
			var alpha := clamp(1.0 - dist * dist, 0.0, 1.0) * 0.85
			if dist > 0.92:
				alpha = 0.0
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	image.unlock()
	var texture := ImageTexture.new()
	texture.create_from_image(image, 0)
	var tile_set := TileSet.new()
	tile_set.create_tile(0)
	tile_set.tile_set_texture(0, texture)
	tile_set.tile_set_region(0, Rect2(0, 0, CELL, CELL))
	return tile_set

func _build_graph() -> void:
	var world: Node = _root.get_node("World")
	var water: TileMap = world.get_node("Water")
	var bridge: TileMap = world.get_node("Bridge")
	var road: TileMap = world.get_node("Desert Floor Tile/Road")
	var path: TileMap = world.get_node("Greenland/TileMap")
	var mesa: TileMap = world.get_node("Desert Floor Tile/Desert Mountain")
	var mesa_extra: TileMap = world.get_node("Desert Floor Tile/Desert Accessories")
	var cliff: TileMap = world.get_node("Greenland/Cliff")
	var crater: TileMap = world.get_node("Greenland/Creater")
	var grass: TileMap = world.get_node("Grass")

	_bridge_cells = _cells(bridge)
	_mesa_cuts.clear()
	for cell in mesa.get_used_cells_by_id(2):
		_mesa_cuts[cell] = true

	_blocked.clear()
	_merge(_blocked, _cells(water))
	for cell in _bridge_cells:
		_blocked.erase(cell)
	_merge(_blocked, _cells(mesa, MESA_TILES))
	_merge(_blocked, _cells(mesa_extra, MESA_TILES))
	_merge(_blocked, _solid_cells(cliff))
	_merge(_blocked, _solid_cells(crater))
	for cell in grass.get_used_cells():
		if grass.get_cellv(cell) == 0 and grass.get_cell_autotile_coord(int(cell.x), int(cell.y)) == SOLID_TUFT:
			_blocked[cell] = true
	for cell in _mesa_cuts:
		_blocked.erase(cell)

	_preferred.clear()
	_merge(_preferred, _cells(road))
	_merge(_preferred, _cells(path))
	# Bridges and mesa cut-throughs are first-class pathing assets.
	_merge(_preferred, _bridge_cells)
	_merge(_preferred, _mesa_cuts)
	# Close tiny authored gaps onto bridge / mesa-cut assets if a bank is short.
	_stitch_asset_approaches(_bridge_cells, 8)
	_stitch_asset_approaches(_mesa_cuts, 8)

	_walkable.clear()
	_merge(_walkable, _preferred)

	# Short connectors only: close 1-cell authored gaps between preferred cells.
	var connectors := {}
	var seeds := _preferred.keys()
	for cell in seeds:
		for dir in CARDINALS:
			var near: Vector2 = cell + dir
			if _walkable.has(near) or _blocked.has(near) or not _is_ground(near):
				continue
			# Only fill a gap when both sides are preferred (or bridge/mesa).
			var far: Vector2 = near + dir
			if _preferred.has(far):
				connectors[near] = true
	_merge(_walkable, connectors)

	# Expensive rim as last-resort glue — Dijkstra will avoid it when a real path exists.
	var rim := {}
	for cell in _walkable.keys():
		for dir in CARDINALS:
			var near: Vector2 = cell + dir
			if _walkable.has(near) or _blocked.has(near) or not _is_ground(near):
				continue
			rim[near] = true
	_merge(_walkable, rim)

func _stitch_asset_approaches(assets: Dictionary, max_gap: int) -> void:
	# BFS from every bridge/mesa-cut cell through open ground. When an authored
	# road/path is hit, mark that corridor preferred so guidance uses the asset.
	var authored := {}
	for cell in _preferred:
		if not assets.has(cell):
			authored[cell] = true
	if authored.empty() or assets.empty():
		return
	var queue := []
	var came_from := {}
	var depth := {}
	for cell in assets:
		queue.append(cell)
		came_from[cell] = cell
		depth[cell] = 0
	var qi := 0
	while qi < queue.size():
		var cell: Vector2 = queue[qi]
		qi += 1
		var d: int = depth[cell]
		if d >= max_gap:
			continue
		for dir in CARDINALS:
			var near: Vector2 = cell + dir
			if came_from.has(near):
				continue
			if assets.has(near):
				came_from[near] = cell
				depth[near] = d
				queue.append(near)
				continue
			if _blocked.has(near) or not _is_ground(near):
				continue
			came_from[near] = cell
			depth[near] = d + 1
			if authored.has(near):
				_mark_corridor(came_from, near)
			else:
				queue.append(near)

func _mark_corridor(came_from: Dictionary, end: Vector2) -> void:
	var cur: Vector2 = end
	while true:
		_preferred[cur] = true
		if not came_from.has(cur) or came_from[cur] == cur:
			break
		cur = came_from[cur]

func _cache_waypoints() -> void:
	_waypoints.clear()
	for path_name in WAYPOINT_PATHS:
		var node := _root.get_node_or_null(path_name) as Node2D
		if node != null:
			_waypoints.append(node)

func _start_pulse() -> void:
	# Godot 3 SceneTreeTween: 0 loops == infinite.
	var pulse := _guidance.create_tween()
	pulse.set_loops(0)
	pulse.tween_property(_guidance, "modulate", PULSE_DIM, PULSE_TIME).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_guidance, "modulate", GUIDE_COLOR, PULSE_TIME).set_trans(Tween.TRANS_SINE)

func _refresh_path() -> void:
	_clear_painted()
	var player := _player()
	if player == null or _waypoints.empty() or _walkable.empty():
		return
	var target := _next_waypoint(player.global_position)
	if target == null:
		return
	if player.global_position.distance_to(target.global_position) <= CLEAR_DIST:
		return

	var from_cell = _snap_walkable(_world_to_cell(player.global_position))
	var to_cell = _snap_walkable(_world_to_cell(target.global_position))
	if from_cell == null or to_cell == null:
		return

	var path: Array = _dijkstra_path(from_cell, to_cell)
	if path.size() < 2:
		return

	var painted := 0
	for i in range(SKIP_NEAR_PLAYER, path.size()):
		if (i - SKIP_NEAR_PLAYER) % PATH_STEP != 0:
			continue
		var cell: Vector2 = path[i]
		# Never paint expensive rim crumbs — only the obvious route.
		if _cell_cost(cell) >= COST_RIM:
			continue
		_guidance.set_cellv(cell, 0)
		_painted.append(cell)
		painted += 1
		if painted >= MAX_PAINT:
			break

func _dijkstra_path(start: Vector2, goal: Vector2) -> Array:
	if start == goal:
		return [start]
	# Dial buckets — costs are small integers (1..40).
	var buckets := {0: [start]}
	var best_g := {start: 0}
	var came_from := {}
	var min_g := 0
	var max_g := 0
	var visited := 0
	while visited < MAX_SEARCH:
		while min_g <= max_g and (not buckets.has(min_g) or buckets[min_g].empty()):
			buckets.erase(min_g)
			min_g += 1
		if min_g > max_g:
			return []
		var cell: Vector2 = buckets[min_g].pop_back()
		visited += 1
		if best_g.has(cell) and min_g > best_g[cell]:
			continue
		if cell == goal:
			return _reconstruct(came_from, start, goal)
		for dir in CARDINALS:
			var near: Vector2 = cell + dir
			if not _walkable.has(near):
				continue
			var ng: int = min_g + _cell_cost(near)
			if best_g.has(near) and ng >= best_g[near]:
				continue
			best_g[near] = ng
			came_from[near] = cell
			if not buckets.has(ng):
				buckets[ng] = []
			buckets[ng].append(near)
			if ng > max_g:
				max_g = ng
	return []

func _cell_cost(cell: Vector2) -> int:
	if _bridge_cells.has(cell) or _mesa_cuts.has(cell):
		return COST_BRIDGE if _bridge_cells.has(cell) else COST_MESA_CUT
	if _preferred.has(cell):
		return COST_PREFERRED
	# Connector gaps sit in walkable but not preferred/bridge/mesa.
	# Distinguish connectors (between preferred) from rim by neighbour count.
	var preferred_neighbours := 0
	for dir in CARDINALS:
		if _preferred.has(cell + dir) or _bridge_cells.has(cell + dir) or _mesa_cuts.has(cell + dir):
			preferred_neighbours += 1
	if preferred_neighbours >= 2:
		return COST_CONNECTOR
	return COST_RIM

func _reconstruct(came_from: Dictionary, start: Vector2, goal: Vector2) -> Array:
	var path := [goal]
	var cur: Vector2 = goal
	while cur != start:
		cur = came_from[cur]
		path.append(cur)
	path.invert()
	return path

func _next_waypoint(from: Vector2) -> Node2D:
	# Guide toward the nearest spine waypoint, or the one after it once reached.
	# (Do not return the first far waypoint — that pulls players backward to Desert.)
	var nearest_i := -1
	var nearest_d := INF
	for i in range(_waypoints.size()):
		var wp: Node2D = _waypoints[i]
		if not is_instance_valid(wp):
			continue
		var dist := from.distance_to(wp.global_position)
		if dist < nearest_d:
			nearest_d = dist
			nearest_i = i
	if nearest_i < 0:
		return null
	if nearest_d <= REACH_DIST:
		var next_i := nearest_i + 1
		if next_i >= _waypoints.size():
			return null
		return _waypoints[next_i]
	return _waypoints[nearest_i]

func _snap_walkable(cell: Vector2):
	if _walkable.has(cell) and _cell_cost(cell) < COST_RIM:
		return cell
	# Prefer snapping onto authored path / bridge / mesa cut.
	for radius in range(1, SNAP_RADIUS + 1):
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				if max(abs(x), abs(y)) != radius:
					continue
				var near := cell + Vector2(x, y)
				if _walkable.has(near) and _cell_cost(near) <= COST_CONNECTOR:
					return near
	for radius in range(1, SNAP_RADIUS + 1):
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				if max(abs(x), abs(y)) != radius:
					continue
				var near := cell + Vector2(x, y)
				if _walkable.has(near):
					return near
	return null

func _clear_painted() -> void:
	for cell in _painted:
		_guidance.set_cellv(cell, TileMap.INVALID_CELL)
	_painted.clear()

func _player() -> Node2D:
	var players := get_tree().get_nodes_in_group("player")
	if players.empty():
		return null
	return players[0] as Node2D

func _world_to_cell(global_pos: Vector2) -> Vector2:
	return _floor.world_to_map(_floor.to_local(global_pos))

func _is_ground(cell: Vector2) -> bool:
	if _bridge_cells.has(cell):
		return true
	if _desert.get_cellv(cell) != TileMap.INVALID_CELL:
		return true
	if _green.get_cellv(cell) != TileMap.INVALID_CELL:
		return true
	return false

func _cells(map: TileMap, tiles := []) -> Dictionary:
	var valid: Array = map.tile_set.get_tiles_ids() if tiles.empty() else tiles
	var cells := {}
	for cell in map.get_used_cells():
		if map.get_cellv(cell) in valid:
			cells[cell] = true
	return cells

func _solid_cells(map: TileMap) -> Dictionary:
	var shaped := {}
	for id in map.tile_set.get_tiles_ids():
		var coords := []
		for shape in map.tile_set.tile_get_shapes(id):
			coords.append(shape.autotile_coord)
		shaped[id] = coords
	var cells := {}
	for cell in map.get_used_cells():
		var id := map.get_cellv(cell)
		var coords: Array = shaped.get(id, [])
		if coords.empty():
			continue
		if map.tile_set.tile_get_tile_mode(id) == TileSet.SINGLE_TILE \
				or coords.has(map.get_cell_autotile_coord(int(cell.x), int(cell.y))):
			cells[cell] = true
	return cells

func _merge(into: Dictionary, cells: Dictionary) -> void:
	for cell in cells:
		into[cell] = true
