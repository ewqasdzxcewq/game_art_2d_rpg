extends Node2D

const MiniDeviling = preload("res://entities/enemies/mini_poring/mini_deviling.tscn")
const Marauder = preload("res://entities/enemies/marauder/marauder.tscn")
const TreeScene = preload("res://world/props/trees/tree.tscn")
const StumpScene = preload("res://world/props/trees/cut_trees.tscn")
const TILE_SIZE := 16
const ARENA_WIDTH := 96
const ARENA_HEIGHT := 64
const ARENA_SIZE := Vector2(ARENA_WIDTH * TILE_SIZE, ARENA_HEIGHT * TILE_SIZE)
const FOREST_MARGIN := 12
const GRASS_TILE := 0
const DIRT_TILE := 2
const GRASS_FILL := Vector2(1, 1)
const DIRT_PERIOD := 9.0
const DIRT_THRESHOLD := 0.28
const DECOR_ATLAS := 0
const DECOR_TUFT := 1
const FLOWER_COORDS := [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 2)]
const DECOR_OFFSET := 1000.0
const DECOR_CLUSTER := 0.25
const DECOR_DENSITY := 0.3
const DECOR_SPARSE := 0.02
const TUFT_SHARE := 0.6
const TRUNK_CLEAR := Rect2(-2, -1, 5, 2)
const BORDER_THICKNESS := 32.0
const TREELINE_SPACING := 72.0
const TREELINE_JITTER := 6.0
const TOP_ROWS := [-8.0, -40.0]
const SIDE_ROWS := [56.0, 128.0]
const SIDE_ROW_START := 48.0
const STUMP_ROW := 24.0
const BOTTOM_ROW := 160.0
const CLEARING_RADIUS := 240.0
const CLUSTER_MIN := 10
const CLUSTER_MAX := 14
const CLUSTER_TRIES := 120
const CLUSTER_MARGIN := 160.0
const CLUSTER_SPACING := 260.0
const CLUSTER_RADIUS := 44.0
const TRUNK_SPACING := 76.0
const PROPS_MIN := 2
const PROPS_MAX := 4
const STUMP_CHANCE := 0.35
const SPAWN_MARGIN := 96.0
const SPAWN_MIN_DISTANCE := 220.0
const SPAWN_MAX_DISTANCE := 360.0
const SPAWN_RADIUS := 40.0
const SPAWN_TRIES := 12
const SPAWN_WARNING := 0.6
const SPAWN_RING_RADIUS := 18.0
const SPAWN_FILL := Color(0.88, 0.24, 0.26, 0.25)
const SPAWN_EDGE := Color(0.88, 0.24, 0.26, 0.8)
const WORLD_LAYER := 1
const SPAWN_FADE_TIME := 0.4
const FIRST_WAVE_MOBS := 4
const MOBS_PER_WAVE := 2
const MAX_ALIVE := 12
const SPAWN_INTERVAL := 2.0
const SPAWN_INTERVAL_STEP := 0.15
const MIN_SPAWN_INTERVAL := 0.6
const WAVE_BREAK := 3.0
const MARAUDER_WAVE := 2
const MARAUDER_CHANCE_STEP := 0.08
const MAX_MARAUDER_CHANCE := 0.5
const HEALTH_STEP := 0.2
const SPEED_STEP := 0.05
const MAX_SPEED_SCALE := 1.6
const COOLDOWN_STEP := 0.05
const MIN_COOLDOWN_SCALE := 0.5
const DAMAGE_STEP := 0.08
const TINT_STEP := 0.06
const MAX_TINT := 0.5
const MINI_POINTS := 10
const MARAUDER_POINTS := 30
const WAVE_BONUS := 50
const BANNER_FADE := 0.3
const BANNER_TIME := 1.5
const POPUP_OFFSET := Vector2(0, -40)

var wave := 0
var score := 0
var best := 0
var to_spawn := 0
var alive := 0
var pending := []
var game_over := false
var banner_tween: SceneTreeTween
var spawn_shape := CircleShape2D.new()
var spawn_query := Physics2DShapeQueryParameters.new()

onready var floor_map: TileMap = $Floor
onready var grass_map: TileMap = $Floor/Grass
onready var decor_map: TileMap = $Floor/Decor
onready var ground_variation: Polygon2D = $GroundVariation
onready var props: YSort = $Middleground/Props
onready var mobs: YSort = $Middleground/Mobs
onready var player = $Middleground/Player
onready var camera: Camera2D = $Middleground/Player/Camera2D
onready var border: StaticBody2D = $Border
onready var spawn_timer: Timer = $SpawnTimer
onready var score_label: Label = $CanvasLayer/Score
onready var banner: Label = $CanvasLayer/Banner

func _ready() -> void:
	best = Game.get_best_score()
	PlayerStats.connect("no_health", self, "_on_player_died")
	spawn_shape.radius = SPAWN_RADIUS
	spawn_query.set_shape(spawn_shape)
	spawn_query.collision_layer = WORLD_LAYER
	var forest := Rect2(-Vector2.ONE * FOREST_MARGIN * TILE_SIZE, ARENA_SIZE + Vector2.ONE * FOREST_MARGIN * TILE_SIZE * 2)
	camera.limit_left = int(forest.position.x)
	camera.limit_top = int(forest.position.y)
	camera.limit_right = int(forest.end.x)
	camera.limit_bottom = int(forest.end.y)
	ground_variation.polygon = PoolVector2Array([forest.position, Vector2(forest.end.x, forest.position.y), forest.end, Vector2(forest.position.x, forest.end.y)])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	_paint_map(rng)
	_build_border()
	_build_treeline(forest, rng)
	_build_clusters(rng)
	_next_wave()

func _exit_tree() -> void:
	if score > best:
		Game.set_best_score(score)

func _physics_process(delta: float) -> void:
	if pending.empty():
		return
	for spawn in pending:
		spawn.time -= delta
	while not pending.empty() and pending[0].time <= 0.0:
		_spawn_mob(pending.pop_front().position)
	update()

func _draw() -> void:
	for spawn in pending:
		var progress: float = 1.0 - spawn.time / SPAWN_WARNING
		draw_circle(spawn.position, SPAWN_RING_RADIUS * progress, SPAWN_FILL)
		draw_arc(spawn.position, SPAWN_RING_RADIUS, 0.0, TAU, 24, SPAWN_EDGE, 1.5)

func _paint_map(rng: RandomNumberGenerator) -> void:
	var noise := OpenSimplexNoise.new()
	noise.seed = rng.randi()
	noise.period = DIRT_PERIOD
	var span := FOREST_MARGIN + 1
	for x in range(-span, ARENA_WIDTH + span):
		for y in range(-span, ARENA_HEIGHT + span):
			if noise.get_noise_2d(x, y) < DIRT_THRESHOLD:
				grass_map.set_cell(x, y, GRASS_TILE)
	grass_map.update_bitmask_region()
	for x in range(-span, ARENA_WIDTH + span):
		for y in range(-span, ARENA_HEIGHT + span):
			if grass_map.get_cell_autotile_coord(x, y) != GRASS_FILL:
				floor_map.set_cell(x, y, DIRT_TILE)
				continue
			var chance := DECOR_DENSITY if noise.get_noise_2d(x + DECOR_OFFSET, y) > DECOR_CLUSTER else DECOR_SPARSE
			if rng.randf() >= chance:
				continue
			if rng.randf() < TUFT_SHARE:
				decor_map.set_cell(x, y, DECOR_TUFT)
			else:
				decor_map.set_cell(x, y, DECOR_ATLAS, false, false, false, FLOWER_COORDS[rng.randi() % FLOWER_COORDS.size()])

func _build_border() -> void:
	var half := BORDER_THICKNESS / 2.0
	var horizontal := Vector2(ARENA_SIZE.x / 2.0 + BORDER_THICKNESS, half)
	var vertical := Vector2(half, ARENA_SIZE.y / 2.0 + BORDER_THICKNESS)
	_add_border_shape(Vector2(ARENA_SIZE.x / 2.0, -half), horizontal)
	_add_border_shape(Vector2(ARENA_SIZE.x / 2.0, ARENA_SIZE.y + half), horizontal)
	_add_border_shape(Vector2(-half, ARENA_SIZE.y / 2.0), vertical)
	_add_border_shape(Vector2(ARENA_SIZE.x + half, ARENA_SIZE.y / 2.0), vertical)

func _add_border_shape(at: Vector2, extents: Vector2) -> void:
	var rect := RectangleShape2D.new()
	rect.extents = extents
	var shape := CollisionShape2D.new()
	shape.shape = rect
	shape.position = at
	border.add_child(shape)

func _build_treeline(forest: Rect2, rng: RandomNumberGenerator) -> void:
	for y in TOP_ROWS:
		_add_row(Vector2(forest.position.x, y), Vector2(forest.end.x, y), TreeScene, rng)
	_add_row(Vector2(forest.position.x, ARENA_SIZE.y + STUMP_ROW), Vector2(forest.end.x, ARENA_SIZE.y + STUMP_ROW), StumpScene, rng)
	_add_row(Vector2(forest.position.x, ARENA_SIZE.y + BOTTOM_ROW), Vector2(forest.end.x, ARENA_SIZE.y + BOTTOM_ROW), TreeScene, rng)
	for inset in SIDE_ROWS:
		for x in [-inset, ARENA_SIZE.x + inset]:
			_add_row(Vector2(x, SIDE_ROW_START), Vector2(x, ARENA_SIZE.y + BOTTOM_ROW), TreeScene, rng)

func _add_row(from: Vector2, to: Vector2, scene: PackedScene, rng: RandomNumberGenerator) -> void:
	var steps := int(from.distance_to(to) / TREELINE_SPACING)
	for i in steps + 1:
		var jitter := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * TREELINE_JITTER
		_add_prop(scene, from.linear_interpolate(to, float(i) / steps) + jitter)

func _build_clusters(rng: RandomNumberGenerator) -> void:
	var centers := []
	var trunks := []
	var target := rng.randi_range(CLUSTER_MIN, CLUSTER_MAX)
	for _i in CLUSTER_TRIES:
		if centers.size() >= target:
			return
		var point := Vector2(
			rng.randf_range(CLUSTER_MARGIN, ARENA_SIZE.x - CLUSTER_MARGIN),
			rng.randf_range(CLUSTER_MARGIN, ARENA_SIZE.y - CLUSTER_MARGIN)
		)
		if point.distance_to(ARENA_SIZE / 2.0) < CLEARING_RADIUS + CLUSTER_RADIUS or _crowded(point, centers, CLUSTER_SPACING):
			continue
		centers.append(point)
		for _j in rng.randi_range(PROPS_MIN, PROPS_MAX):
			var spot := point + Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * CLUSTER_RADIUS
			if _crowded(spot, trunks, TRUNK_SPACING):
				continue
			trunks.append(spot)
			_add_prop(StumpScene if rng.randf() < STUMP_CHANCE else TreeScene, spot)

func _crowded(point: Vector2, others: Array, spacing: float) -> bool:
	for other in others:
		if point.distance_to(other) < spacing:
			return true
	return false

func _add_prop(scene: PackedScene, at: Vector2) -> void:
	var prop = scene.instance()
	prop.position = at
	props.add_child(prop)
	var cell := decor_map.world_to_map(at)
	for x in range(TRUNK_CLEAR.position.x, TRUNK_CLEAR.end.x):
		for y in range(TRUNK_CLEAR.position.y, TRUNK_CLEAR.end.y):
			decor_map.set_cellv(cell + Vector2(x, y), TileMap.INVALID_CELL)

func _next_wave() -> void:
	if game_over:
		return
	wave += 1
	to_spawn = FIRST_WAVE_MOBS + (wave - 1) * MOBS_PER_WAVE
	spawn_timer.start(max(SPAWN_INTERVAL - (wave - 1) * SPAWN_INTERVAL_STEP, MIN_SPAWN_INTERVAL))
	_show_banner("Wave %d" % wave)
	_update_score()

func _on_SpawnTimer_timeout() -> void:
	if alive + pending.size() >= MAX_ALIVE:
		return
	var point = _find_spawn_position()
	if point == null:
		return
	pending.append({ "position": point, "time": SPAWN_WARNING })
	update()
	to_spawn -= 1
	if to_spawn == 0:
		spawn_timer.stop()

func _spawn_mob(spawn_position: Vector2) -> void:
	if game_over:
		return
	var level := wave - 1
	var is_marauder := wave >= MARAUDER_WAVE and randf() < min(level * MARAUDER_CHANCE_STEP, MAX_MARAUDER_CHANCE)
	var mob = (Marauder if is_marauder else MiniDeviling).instance()
	var stats = mob.get_node("Stats")
	stats.max_health = int(ceil(stats.max_health * (1.0 + level * HEALTH_STEP)))
	mob.max_speed = int(mob.max_speed * min(1.0 + level * SPEED_STEP, MAX_SPEED_SCALE))
	mob.attack_cooldown *= max(1.0 - level * COOLDOWN_STEP, MIN_COOLDOWN_SCALE)
	var hitbox = mob.get_node("Hitbox")
	hitbox.damage = int(round(hitbox.damage * (1.0 + level * DAMAGE_STEP)))
	mob.get_node("VisibilityEnabler2D").physics_process_parent = false
	mob.xp_reward = 0
	var tint := 1.0 - min(level * TINT_STEP, MAX_TINT)
	mob.modulate = Color(1, tint, tint, 0)
	mob.position = spawn_position
	stats.connect("no_health", self, "_on_mob_killed", [mob, MARAUDER_POINTS if is_marauder else MINI_POINTS])
	mobs.add_child(mob)
	mob.reset_physics_interpolation()
	mob.create_tween().tween_property(mob, "modulate:a", 1.0, SPAWN_FADE_TIME)
	alive += 1

func _find_spawn_position():
	var space := get_world_2d().direct_space_state
	for _i in SPAWN_TRIES:
		var offset := Vector2(rand_range(SPAWN_MIN_DISTANCE, SPAWN_MAX_DISTANCE), 0.0).rotated(rand_range(0.0, TAU))
		var point: Vector2 = player.global_position + offset
		point.x = clamp(point.x, SPAWN_MARGIN, ARENA_SIZE.x - SPAWN_MARGIN)
		point.y = clamp(point.y, SPAWN_MARGIN, ARENA_SIZE.y - SPAWN_MARGIN)
		if point.distance_to(player.global_position) < SPAWN_MIN_DISTANCE:
			continue
		spawn_query.transform = Transform2D(0.0, point)
		if space.intersect_shape(spawn_query, 1).empty():
			return point
	return null

func _on_mob_killed(mob: Node2D, points: int) -> void:
	alive -= 1
	var gained := points * wave
	score += gained
	Game.popup_label(mob.global_position + POPUP_OFFSET, "+%d" % gained, Game.EMBER)
	_update_score()
	if to_spawn == 0 and alive == 0 and pending.empty():
		_clear_wave()

func _clear_wave() -> void:
	if game_over:
		return
	score += WAVE_BONUS * wave
	_update_score()
	player.refill_gourd()
	_show_banner("Wave %d cleared!" % wave)
	get_tree().create_timer(WAVE_BREAK, false).connect("timeout", self, "_next_wave")

func _on_player_died() -> void:
	game_over = true
	spawn_timer.stop()
	pending.clear()
	update()
	_show_banner("Game Over\nScore %d" % score, true)

func _update_score() -> void:
	score_label.text = "Wave %d   Score %d   Best %d" % [wave, score, max(best, score)]

func _show_banner(text: String, stay := false) -> void:
	banner.text = text
	if banner_tween:
		banner_tween.kill()
	banner_tween = create_tween()
	banner_tween.tween_property(banner, "modulate:a", 1.0, BANNER_FADE).from(0.0)
	if stay:
		return
	banner_tween.tween_interval(BANNER_TIME)
	banner_tween.tween_property(banner, "modulate:a", 0.0, BANNER_FADE)
