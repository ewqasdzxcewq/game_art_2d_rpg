extends SceneTree

# Bakes the story world's generated layers. Re-run after editing the world's tile layers:
# godot --no-window --path . -s res://tools/bake_world_detail.gd

const world_path := "res://levels/campaign/world.tscn"
const DETAIL_PATH := "res://levels/campaign/world_detail.tscn"
const PROPS_PATH := "res://levels/campaign/world_props.tscn"
const DesertMesa = preload("res://world/tilesets/desert_mesa.tres")
const DesertDecor = preload("res://world/tilesets/desert_decor.tres")
const WoodlandGround = preload("res://world/tilesets/woodland_ground.tres")
const WoodlandDecor = preload("res://world/tilesets/woodland_decor.tres")
const GroundMaterial = preload("res://vfx/ground_variation.tres")
const TreeScene = preload("res://world/props/trees/tree.tscn")

const SEED := 1119
const CELL := 16
const QUADRANT := 32
const SPARSE_QUADRANT := 64
const ORIGIN := Vector2(1952, 64)
const CAMERA_CELLS := Rect2(-222, -79, 775, 309)
const WOODLAND_START_X := 3088.0
const BIOME_REACH := 6
const NEIGHBOURS := [
	Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0),
	Vector2(1, 0), Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1),
]

const MESA_TILES := [0, 1]
const MESA_LIP_ROW := 2
const MESA_FACE_ROW := 3
const MUD_TILES := [0, 1]
const SOLID_TUFT := Vector2(0, 2)
const GRASS := 0
const DIRT := 2
const GRASS_FILL := Vector2(1, 1)
const THICKET_TINT := Color(0.42, 0.6, 0.48)
const THICKET_TUFT_TINT := Color(0.5, 0.7, 0.56)
const THICKET_BUSH := Vector2(2, 2)
const THICKET_TUFT_CHANCE := 0.7
const THICKET_BUSH_CHANCE := 0.05

const SHADOW_NEAR := 0
const SHADOW_FAR := 1
const SHADOW_NEAR_ALPHA := 0.34
const SHADOW_FAR_ALPHA := 0.16

const DECOR_PERIOD := 10.0
const DECOR_CLUSTER := 0.3
const DECOR_DENSITY := 0.1
const DECOR_SPARSE := 0.006
const MESA_PEBBLE_CHANCE := 0.025
const DESERT_PLANTS := 0
const DESERT_PEBBLES := 1
const DESERT_VARIANTS := [9, 8]
const PEBBLE_SHARE := 0.65
const DECOR_ATLAS := 0
const DECOR_TUFT := 1
const FLOWER_COORDS := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 2)]
const TUFT_SHARE := 0.55

const TREE_SPACING := 6
const TREE_MIN_DEPTH := 3
const TREE_MAX_DEPTH := 10
const MAX_TREES := 250
const TREE_JITTER := 3.0

var ground := {}
var blocked := {}


func _initialize() -> void:
	var world: Node = load(world_path).instance()
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var noise := OpenSimplexNoise.new()
	noise.seed = SEED
	noise.period = DECOR_PERIOD
	noise.octaves = 2

	var desert := _cells(world.get_node("World/Desert Floor Tile"))
	var green := _cells(world.get_node("World/Greenland"))
	var water := _cells(world.get_node("World/Water"))
	var bridge := _cells(world.get_node("World/Bridge"))
	var crater := _cells(world.get_node("World/Greenland/Creater"))
	var cliff := _cells(world.get_node("World/Greenland/Cliff"))
	var road := _cells(world.get_node("World/Desert Floor Tile/Road"))
	var path := _cells(world.get_node("World/Greenland/TileMap"))
	var desert_decor_cells := _cells(world.get_node("World/Desert Floor Tile/TileMap"))
	var mesa := _cells(world.get_node("World/Desert Floor Tile/Desert Mountain"))
	_merge(mesa, _cells(world.get_node("World/Desert Floor Tile/Desert Accessories"), MESA_TILES))
	var walls := _solid_cells(world.get_node("World/Greenland/Cliff"))
	_merge(walls, _solid_cells(world.get_node("World/Greenland/Creater")))

	var grass_layer: TileMap = world.get_node("World/Grass")
	var grass_cells := _cells(grass_layer)
	var thicket := {}
	for cell in grass_cells:
		if grass_layer.get_cellv(cell) == 0 and grass_layer.get_cell_autotile_coord(int(cell.x), int(cell.y)) == SOLID_TUFT \
				and not (cliff.has(cell) or crater.has(cell) or water.has(cell)):
			thicket[cell] = true

	var occupied := {}
	for map in _tile_maps(world.get_node("World")):
		_merge(occupied, _cells(map))
	var desert_void := {}
	var forest_void := {}
	for x in range(int(CAMERA_CELLS.position.x), int(CAMERA_CELLS.end.x)):
		for y in range(int(CAMERA_CELLS.position.y), int(CAMERA_CELLS.end.y)):
			var cell := Vector2(x, y)
			if occupied.has(cell):
				continue
			if ORIGIN.x + x * CELL >= WOODLAND_START_X or _near(green, cell, BIOME_REACH):
				forest_void[cell] = true
			else:
				desert_void[cell] = true
	_merge(thicket, forest_void)

	var water_solid := {}
	for cell in water:
		if not bridge.has(cell):
			water_solid[cell] = true

	_merge(ground, desert)
	_merge(ground, green)
	for layer in [mesa, desert_void, water, bridge, thicket, walls]:
		_merge(blocked, layer)

	var void_mesa := _tile_map("VoidMesa", DesertMesa)
	var mesa_ring := {}
	for cell in desert_void:
		void_mesa.set_cellv(cell, 0)
		for offset in NEIGHBOURS:
			if mesa.has(cell + offset) and not desert_void.has(cell + offset):
				mesa_ring[cell + offset] = true
	for cell in mesa_ring:
		void_mesa.set_cellv(cell, 0)
	void_mesa.update_bitmask_region()
	for cell in mesa_ring:
		void_mesa.set_cellv(cell, TileMap.INVALID_CELL)
	_settle_mesa_rows(void_mesa)

	var trail := {}
	for patch in _patches(_cells(world.get_node("World/Greenland/Mud"), MUD_TILES)):
		if not _touches(patch, crater):
			_merge(trail, patch)
	var lip := {}
	for cell in trail:
		for offset in NEIGHBOURS:
			var near: Vector2 = cell + offset
			if not trail.has(near) and _is_open(near) and green.has(near) \
					and not (crater.has(near) or cliff.has(near) or path.has(near)):
				lip[near] = true
	var lip_context := {}
	for cell in lip:
		for offset in NEIGHBOURS:
			if not trail.has(cell + offset) and not lip.has(cell + offset):
				lip_context[cell + offset] = true
	var trail_dirt := _tile_map("TrailDirt", WoodlandGround)
	var trail_edges := _tile_map("TrailEdges", WoodlandGround)
	for cell in trail:
		trail_dirt.set_cellv(cell, DIRT)
	for cell in lip:
		trail_dirt.set_cellv(cell, DIRT)
		trail_edges.set_cellv(cell, GRASS)
	for cell in lip_context:
		trail_edges.set_cellv(cell, GRASS)
	trail_edges.update_bitmask_region()
	for cell in lip_context:
		trail_edges.set_cellv(cell, TileMap.INVALID_CELL)

	var thickets := _tile_map("Thickets", WoodlandGround)
	thickets.modulate = THICKET_TINT
	for cell in thicket:
		thickets.set_cellv(cell, GRASS)
	thickets.update_bitmask_region()
	var void_ground := _tile_map("VoidGround", WoodlandGround)
	for cell in forest_void:
		if thickets.get_cell_autotile_coord(int(cell.x), int(cell.y)) != GRASS_FILL:
			_place(void_ground, cell, GRASS, GRASS_FILL)
	var thicket_tufts := _tile_map("ThicketTufts", WoodlandDecor)
	thicket_tufts.modulate = THICKET_TUFT_TINT
	for cell in thicket:
		if thickets.get_cell_autotile_coord(int(cell.x), int(cell.y)) != GRASS_FILL:
			continue
		var roll := rng.randf()
		if roll < THICKET_BUSH_CHANCE:
			_place(thicket_tufts, cell, DECOR_ATLAS, THICKET_BUSH)
		elif roll < THICKET_TUFT_CHANCE:
			_place(thicket_tufts, cell, DECOR_ATLAS, SOLID_TUFT)

	var desert_decor := _tile_map("DesertDecor", DesertDecor, SPARSE_QUADRANT)
	for cell in desert:
		if green.has(cell) or road.has(cell) or desert_decor_cells.has(cell) or not _is_open(cell):
			continue
		if _roll(rng, noise, cell):
			var tile: int = DESERT_PEBBLES if rng.randf() < PEBBLE_SHARE else DESERT_PLANTS
			_place(desert_decor, cell, tile, Vector2(rng.randi() % DESERT_VARIANTS[tile], 0))
	for cell in mesa:
		if _mesa_top(mesa, cell) and rng.randf() < MESA_PEBBLE_CHANCE:
			_place(desert_decor, cell, DESERT_PEBBLES, Vector2(rng.randi() % DESERT_VARIANTS[DESERT_PEBBLES], 0))

	var woodland_decor := _tile_map("WoodlandDecor", WoodlandDecor, SPARSE_QUADRANT)
	for cell in green:
		if path.has(cell) or grass_cells.has(cell) or cliff.has(cell) or crater.has(cell) \
				or trail.has(cell) or lip.has(cell) or not _is_open(cell):
			continue
		if _roll(rng, noise, cell):
			if rng.randf() < TUFT_SHARE:
				woodland_decor.set_cellv(cell, DECOR_TUFT)
			else:
				_place(woodland_decor, cell, DECOR_ATLAS, FLOWER_COORDS[rng.randi() % FLOWER_COORDS.size()])

	var casters := {}
	for layer in [mesa, desert_void, thicket, walls]:
		_merge(casters, layer)
	var near := {}
	var far := {}
	var side := {}
	for cell in casters:
		var below: Vector2 = cell + Vector2.DOWN
		if _is_open(below):
			near[below] = true
			if _is_open(below + Vector2.DOWN):
				far[below + Vector2.DOWN] = true
		if _is_open(cell + Vector2.RIGHT):
			side[cell + Vector2.RIGHT] = true
	var shadows := _tile_map("CastShadows", _shadow_tile_set(), SPARSE_QUADRANT)
	for cell in side:
		shadows.set_cell(int(cell.x), int(cell.y), SHADOW_FAR, false, false, true)
	for cell in far:
		shadows.set_cellv(cell, SHADOW_FAR)
	for cell in near:
		shadows.set_cellv(cell, SHADOW_NEAR)

	var detail := Node2D.new()
	detail.name = "WorldDetail"
	for layer in [void_mesa, void_ground, trail_dirt, trail_edges, thickets, thicket_tufts, desert_decor, woodland_decor, shadows]:
		detail.add_child(layer)
	detail.add_child(_collision_body("WaterCollision", water_solid))
	var void_cells := desert_void.duplicate()
	_merge(void_cells, forest_void)
	detail.add_child(_collision_body("VoidCollision", void_cells))
	var variation := Polygon2D.new()
	variation.name = "GroundVariation"
	var bounds := Rect2(ORIGIN + CAMERA_CELLS.position * CELL, CAMERA_CELLS.size * CELL)
	variation.polygon = PoolVector2Array([bounds.position, Vector2(bounds.end.x, bounds.position.y), bounds.end, Vector2(bounds.position.x, bounds.end.y)])
	variation.material = GroundMaterial
	variation.z_index = -2
	detail.add_child(variation)

	var props := YSort.new()
	props.name = "WorldProps"
	var props_origin: Vector2 = ORIGIN - world.get_node("Middleground").position
	var tree_cells := _tree_cells(thicket, rng)
	for i in tree_cells.size():
		var tree: Node2D = TreeScene.instance()
		tree.name = "Tree%d" % i
		tree.position = props_origin + (tree_cells[i] + Vector2(0.5, 0.5)) * CELL + Vector2(rng.randf_range(-TREE_JITTER, TREE_JITTER), rng.randf_range(-TREE_JITTER, TREE_JITTER))
		props.add_child(tree)

	print("void: %d desert, %d forest | thicket %d | trails %d | decor %d desert, %d woodland | shadows %d | trees %d" % [
		desert_void.size(), forest_void.size(), thicket.size(), trail.size(), desert_decor.get_used_cells().size(),
		woodland_decor.get_used_cells().size(), shadows.get_used_cells().size(), props.get_child_count()])
	Directory.new().make_dir_recursive(DETAIL_PATH.get_base_dir())
	_save(detail, DETAIL_PATH)
	_save(props, PROPS_PATH)
	detail.free()
	props.free()
	world.free()
	quit()


func _is_open(cell: Vector2) -> bool:
	return ground.has(cell) and not blocked.has(cell)


func _roll(rng: RandomNumberGenerator, noise: OpenSimplexNoise, cell: Vector2) -> bool:
	var chance := DECOR_DENSITY if noise.get_noise_2dv(cell) > DECOR_CLUSTER else DECOR_SPARSE
	return rng.randf() < chance


func _patches(cells: Dictionary) -> Array:
	var patches := []
	var seen := {}
	for start in cells:
		if seen.has(start):
			continue
		var patch := {start: true}
		var stack := [start]
		seen[start] = true
		while not stack.empty():
			var cell: Vector2 = stack.pop_back()
			for offset in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
				var near: Vector2 = cell + offset
				if cells.has(near) and not seen.has(near):
					seen[near] = true
					patch[near] = true
					stack.append(near)
		patches.append(patch)
	return patches


func _touches(patch: Dictionary, cells: Dictionary) -> bool:
	for cell in patch:
		for offset in NEIGHBOURS:
			if cells.has(cell + offset):
				return true
	return false


func _mesa_top(mesa: Dictionary, cell: Vector2) -> bool:
	for offset in [Vector2.UP, Vector2.LEFT, Vector2.RIGHT, Vector2.DOWN, Vector2.DOWN * 2]:
		if not mesa.has(cell + offset):
			return false
	return true


func _settle_mesa_rows(map: TileMap) -> void:
	for cell in map.get_used_cells():
		var coord := map.get_cell_autotile_coord(int(cell.x), int(cell.y))
		if coord.y == MESA_FACE_ROW or coord.y == 0:
			continue
		var below: Vector2 = cell + Vector2.DOWN
		var lip := map.get_cellv(below) != TileMap.INVALID_CELL \
				and map.get_cell_autotile_coord(int(below.x), int(below.y)).y == MESA_FACE_ROW
		_place(map, cell, 0, Vector2(coord.x, MESA_LIP_ROW if lip else 1))


func _tree_cells(thicket: Dictionary, rng: RandomNumberGenerator) -> Array:
	var depth := {}
	var frontier := []
	for cell in thicket:
		for offset in NEIGHBOURS:
			if not thicket.has(cell + offset):
				depth[cell] = 1
				frontier.append(cell)
				break
	var candidates := []
	for level in range(2, TREE_MAX_DEPTH + 1):
		var next := []
		for cell in frontier:
			for offset in NEIGHBOURS:
				var near: Vector2 = cell + offset
				if thicket.has(near) and not depth.has(near):
					depth[near] = level
					next.append(near)
					if level >= TREE_MIN_DEPTH:
						candidates.append(near)
		frontier = next
	for i in range(candidates.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap: Vector2 = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = swap
	var grid := {}
	var picked := []
	for cell in candidates:
		if picked.size() >= MAX_TREES:
			break
		var bucket: Vector2 = (cell / TREE_SPACING).floor()
		if _crowded(grid, bucket, cell):
			continue
		if not grid.has(bucket):
			grid[bucket] = []
		grid[bucket].append(cell)
		picked.append(cell)
	return picked


func _crowded(grid: Dictionary, bucket: Vector2, cell: Vector2) -> bool:
	for offset in NEIGHBOURS + [Vector2.ZERO]:
		for other in grid.get(bucket + offset, []):
			if cell.distance_to(other) < TREE_SPACING:
				return true
	return false


func _place(map: TileMap, cell: Vector2, tile: int, coord: Vector2) -> void:
	map.set_cell(int(cell.x), int(cell.y), tile, false, false, false, coord)


func _shadow_tile_set() -> TileSet:
	var image := Image.new()
	image.create(CELL * 2, CELL, false, Image.FORMAT_RGBA8)
	image.lock()
	for y in CELL:
		var fade := float(y) / (CELL - 1)
		for x in CELL:
			image.set_pixel(x, y, Color(0, 0, 0, lerp(SHADOW_NEAR_ALPHA, SHADOW_FAR_ALPHA, fade)))
			image.set_pixel(x + CELL, y, Color(0, 0, 0, lerp(SHADOW_FAR_ALPHA, 0.0, fade)))
	image.unlock()
	var texture := ImageTexture.new()
	texture.create_from_image(image, 0)
	var tile_set := TileSet.new()
	for id in [SHADOW_NEAR, SHADOW_FAR]:
		tile_set.create_tile(id)
		tile_set.tile_set_texture(id, texture)
		tile_set.tile_set_region(id, Rect2(id * CELL, 0, CELL, CELL))
	return tile_set


func _tile_map(layer_name: String, tile_set: TileSet, quadrant := QUADRANT) -> TileMap:
	var map := TileMap.new()
	map.name = layer_name
	map.tile_set = tile_set
	map.cell_size = Vector2(CELL, CELL)
	map.cell_quadrant_size = quadrant
	map.position = ORIGIN
	map.z_index = -2
	map.collision_layer = 0
	map.collision_mask = 0
	return map


func _collision_body(body_name: String, cells: Dictionary) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.name = body_name
	var rects := _merged_rects(cells)
	for i in rects.size():
		var rect: Rect2 = rects[i]
		var shape := RectangleShape2D.new()
		shape.extents = rect.size * CELL / 2.0
		var node := CollisionShape2D.new()
		node.name = "Shape%d" % i
		node.shape = shape
		node.position = ORIGIN + (rect.position + rect.size / 2.0) * CELL
		body.add_child(node)
	return body


func _merged_rects(cells: Dictionary) -> Array:
	var rows := {}
	for cell in cells:
		if not rows.has(cell.y):
			rows[cell.y] = []
		rows[cell.y].append(cell.x)
	var ys := rows.keys()
	ys.sort()
	var rects := []
	var open := {}
	var previous_y := INF
	for y in ys:
		var xs: Array = rows[y]
		xs.sort()
		var runs := []
		var start: float = xs[0]
		for i in xs.size():
			if i == xs.size() - 1 or xs[i + 1] != xs[i] + 1:
				runs.append(Vector2(start, xs[i]))
				if i < xs.size() - 1:
					start = xs[i + 1]
		var next_open := {}
		for run in runs:
			if y == previous_y + 1 and open.has(run):
				var rect: Rect2 = open[run]
				rect.size.y += 1
				next_open[run] = rect
				open.erase(run)
			else:
				next_open[run] = Rect2(run.x, y, run.y - run.x + 1, 1)
		rects += open.values()
		open = next_open
		previous_y = y
	return rects + open.values()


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


func _tile_maps(node: Node) -> Array:
	var maps := []
	for child in node.get_children():
		if child.filename != "":
			continue
		if child is TileMap:
			maps.append(child)
		maps += _tile_maps(child)
	return maps


func _near(cells: Dictionary, cell: Vector2, reach: int) -> bool:
	for x in range(-reach, reach + 1):
		for y in range(-reach, reach + 1):
			if cells.has(cell + Vector2(x, y)):
				return true
	return false


func _merge(into: Dictionary, cells: Dictionary) -> void:
	for cell in cells:
		into[cell] = true


func _save(root: Node, path: String) -> void:
	for child in root.get_children():
		_own(child, root)
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(path, packed)
	print("%s: %s" % [path, "saved" if error == OK else "error %d" % error])


func _own(node: Node, root: Node) -> void:
	node.owner = root
	if node.filename != "":
		return
	for child in node.get_children():
		_own(child, root)
