extends "res://entities/enemies/enemy.gd"

const MiniDeviling = preload("res://entities/enemies/mini_poring/mini_deviling.tscn")
const StompDust = preload("res://vfx/stomp_dust.tscn")
const BossBar = preload("res://ui/hud/boss_bar.tscn")
const GlowTexture = preload("res://vfx/light_soft.png")
const BOSS_NAME := "Deviling King"
const BAR_LAYER := 5
const WORLD_LAYER := 1
const PHASE_THRESHOLDS := [0.6, 0.3]
const PHASE_TINTS := [Color(0.82, 0.68, 0.7), Color(0.72, 0.56, 0.6), Color(0.62, 0.44, 0.5)]
const ROAR_TEXTS := ["The King is enraged!", "The King is desperate!"]
const TINT_TIME := 1.5
const RESET_TIME := 3.0
const MIN_WINDUP := 0.5
const ATTACK_RANGES := [0.0, 110.0, 125.0, 380.0]
const SLAM_DAMAGE := 22
const SLAM_RADIUS := 65.0
const SLAM_REACH := 125.0
const SLAM_WINDUP := 0.7
const SLAM_RECOVERY := 0.3
const SLAM_SHAKE := 0.45
const STOMP_DAMAGE := 18
const STOMP_RADIUS := 145.0
const OUTER_STOMP_RADIUS := 230.0
const STOMP_WINDUP := 1.0
const STOMP_GAP := 0.45
const STOMP_ACTIVE := 0.15
const STOMP_RECOVERY := 0.9
const STOMP_SHAKE := 0.7
const CHARGE_DAMAGE := 26
const CHARGE_RADIUS := 85.0
const CHARGE_SPEED := 420.0
const CHARGE_TIME := 0.55
const CHARGE_WINDUP := 0.8
const CHARGE_RECOVERY := 0.6
const CHARGE_STUN := 1.4
const CHARGE_PREFER_DISTANCE := 280.0
const CHARGE_HEIGHT := Vector2(0, -22)
const ROAR_TIME := 1.2
const ROAR_SLOWMO := 0.4
const ROAR_SLOWMO_SCALE := 0.3
const ROAR_PUSH_RADIUS := 190.0
const ROAR_PUSH := 380.0
const DEATH_SLOWMO := 0.8
const DEATH_SLOWMO_SCALE := 0.3
const SUMMON_COUNT := 3
const SUMMON_DISTANCE := 190.0
const SUMMON_FADE := 0.4
const LATE_COOLDOWN_SCALE := 0.7
const LATE_SPEED_SCALE := 1.25
const LATE_WINDUP_SCALE := 0.8
const WINDUP_TINT := Color(1, 0.45, 0.45)
const TELEGRAPH_FILL := Color(0.88, 0.24, 0.26, 0.22)
const TELEGRAPH_EDGE := Color(0.95, 0.3, 0.3, 0.85)
const TELEGRAPH_FAINT := Color(0.95, 0.3, 0.3, 0.35)
const GLOW_COLOR := Color(1, 0.3, 0.25, 0)
const GLOW_ALPHA := 0.55
const GLOW_SCALE := 2.9
const GLOW_OFFSET := Vector2(0, -43)
const LABEL_OFFSET := Vector2(0, -216)

enum { NONE, SLAM, STOMP, CHARGE }

export(AudioStream) var boss_music

var engaged := false
var roaring := false
var charging := false
var phase := 0
var current_attack := NONE
var next_attack := SLAM
var last_attack := NONE
var repeats := 0
var follow_up := NONE
var telegraph_progress := 0.0
var stomp_radius := STOMP_RADIUS
var charge_direction := Vector2.RIGHT
var charge_time := 0.0
var cooldown_scale := 1.0
var windup_scale := 1.0
var world_music: AudioStream
var world_tint := Color.white
var adds := []
var attack_tween: SceneTreeTween
var boss_bar: Control
var telegraph := Node2D.new()
var glow := Sprite.new()

onready var base_speed := max_speed
onready var stomp_hitbox = $StompHitbox
onready var stomp_shape: CollisionShape2D = $StompHitbox/CollisionShape2D

func _ready() -> void:
	receives_knockback = false
	heavy_staggers = false
	stomp_hitbox.damage = _scaled(STOMP_DAMAGE)
	telegraph.z_index = -1
	telegraph.connect("draw", self, "_draw_telegraph")
	add_child(telegraph)
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.material = additive
	glow.texture = GlowTexture
	glow.modulate = GLOW_COLOR
	glow.scale = Vector2.ONE * GLOW_SCALE
	glow.position = GLOW_OFFSET
	glow.z_index = -1
	add_child(glow)
	player_detection_zone.connect("body_exited", self, "_on_player_lost")

func _physics_process(delta: float) -> void:
	if dead:
		return
	if charging:
		_rush(delta)
		return
	if state != CHASE or phase < 1 or cooldown > 0.0 or next_attack == CHARGE:
		return
	var player = player_detection_zone.player
	if player != null and global_position.distance_to(player.global_position) > CHARGE_PREFER_DISTANCE:
		next_attack = CHARGE
		attack_range = ATTACK_RANGES[CHARGE]

func seek_player() -> void:
	.seek_player()
	if state != CHASE or engaged:
		return
	engaged = true
	world_music = Game.get_music()
	var tints := get_tree().get_nodes_in_group("world_tint")
	if not tints.empty():
		world_tint = tints[0].color
	Game.shake(0.6)
	Game.play_music(boss_music)
	_tint_world(PHASE_TINTS[phase])
	get_tree().call_group("camera", "focus", self)
	_show_bar()
	_pick_next_attack()

func _can_attack() -> bool:
	return not roaring

func start_attack(player: Node2D) -> void:
	_start(next_attack, player, false)

func _start(kind: int, player: Node2D, chained: bool) -> void:
	repeats = repeats + 1 if kind == last_attack else 0
	last_attack = kind
	current_attack = kind
	state = ATTACK
	velocity = Vector2.ZERO
	if phase >= 2 and not chained:
		if kind == SLAM:
			follow_up = SLAM
		elif kind == CHARGE:
			follow_up = STOMP
	match kind:
		SLAM:
			_slam(player)
		STOMP:
			_stomp()
		CHARGE:
			_charge(player)

func _slam(player: Node2D) -> void:
	hitbox.position = (player.global_position - global_position).limit_length(SLAM_REACH)
	hitbox_collision.shape.radius = SLAM_RADIUS
	hitbox.damage = _scaled(SLAM_DAMAGE)
	sprite.flip_h = hitbox.position.x < 0
	_play("attack", true)
	var tween := _attack_tween()
	tween.tween_method(self, "_set_telegraph", 0.0, 1.0, SLAM_WINDUP)
	tween.parallel().tween_property(glow, "modulate:a", GLOW_ALPHA, SLAM_WINDUP)
	tween.tween_callback(self, "_slam_impact")

func _slam_impact() -> void:
	_set_telegraph(0.0)
	glow.modulate.a = 0.0
	Game.shake(SLAM_SHAKE)
	_spawn_dust(global_position + hitbox.position, SLAM_RADIUS / STOMP_RADIUS)

func attack_animation_finished() -> void:
	if dead or current_attack != SLAM:
		return
	_recover(SLAM_RECOVERY)

func _stomp() -> void:
	stomp_radius = STOMP_RADIUS
	_play("idle", true)
	var windup := _windup(STOMP_WINDUP)
	var tween := _attack_tween()
	tween.tween_method(self, "_set_telegraph", 0.0, 1.0, windup)
	tween.parallel().tween_property(sprite, "modulate", WINDUP_TINT, windup)
	tween.parallel().tween_property(glow, "modulate:a", GLOW_ALPHA, windup)
	tween.tween_callback(self, "_stomp_impact", [STOMP_RADIUS])
	if phase >= 1:
		tween.tween_method(self, "_set_telegraph", 0.0, 1.0, STOMP_GAP)
		tween.tween_callback(self, "_stomp_impact", [OUTER_STOMP_RADIUS])
	tween.tween_interval(STOMP_RECOVERY)
	tween.tween_callback(self, "_end_boss_attack")

func _stomp_impact(radius: float) -> void:
	_set_telegraph(0.0)
	stomp_radius = OUTER_STOMP_RADIUS
	sprite.modulate = Color.white
	glow.modulate.a = 0.0
	stomp_shape.shape.radius = radius
	stomp_shape.set_deferred("disabled", false)
	get_tree().create_timer(STOMP_ACTIVE, false).connect("timeout", stomp_shape, "set_deferred", ["disabled", true])
	Game.flash(sprite)
	Game.shake(STOMP_SHAKE)
	_spawn_dust(global_position, radius / STOMP_RADIUS)

func _charge(player: Node2D) -> void:
	charge_direction = global_position.direction_to(player.global_position)
	sprite.flip_h = charge_direction.x < 0
	_play("idle", true)
	var windup := _windup(CHARGE_WINDUP)
	var tween := _attack_tween()
	tween.tween_method(self, "_set_telegraph", 0.0, 1.0, windup)
	tween.parallel().tween_property(sprite, "modulate", WINDUP_TINT, windup)
	tween.parallel().tween_property(glow, "modulate:a", GLOW_ALPHA, windup)
	tween.tween_callback(self, "_start_rush")

func _start_rush() -> void:
	_set_telegraph(0.0)
	charging = true
	charge_time = CHARGE_TIME
	hitbox.position = CHARGE_HEIGHT
	hitbox_collision.shape.radius = CHARGE_RADIUS
	hitbox.damage = _scaled(CHARGE_DAMAGE)
	hitbox_collision.set_deferred("disabled", false)
	_play("run", true)
	Game.shake(0.3, charge_direction)

func _rush(delta: float) -> void:
	charge_time -= delta
	var collision := move_and_collide(charge_direction * CHARGE_SPEED * delta)
	if collision and not (collision.collider is KinematicBody2D):
		_stun()
	elif charge_time <= 0.0:
		_end_rush(0.0 if follow_up != NONE else CHARGE_RECOVERY)

func _stun() -> void:
	follow_up = NONE
	Game.shake(0.6, charge_direction)
	Game.hitstop(0.06)
	Game.popup_label(global_position + LABEL_OFFSET, "Stunned", Game.SKY)
	_spawn_dust(global_position, 0.8)
	_end_rush(CHARGE_STUN)

func _end_rush(recovery: float) -> void:
	charging = false
	hitbox_collision.set_deferred("disabled", true)
	sprite.modulate = Color.white
	glow.modulate.a = 0.0
	_play("idle", true)
	_recover(recovery)

func _recover(time: float) -> void:
	var tween := _attack_tween()
	tween.tween_interval(time)
	tween.tween_callback(self, "_end_boss_attack")

func _end_boss_attack() -> void:
	current_attack = NONE
	var player = player_detection_zone.player
	if follow_up != NONE and player != null:
		var kind := follow_up
		follow_up = NONE
		_start(kind, player, true)
		return
	follow_up = NONE
	cooldown = attack_cooldown * cooldown_scale
	_pick_next_attack()
	state = CHASE

func _pick_next_attack() -> void:
	var options := [SLAM, STOMP]
	if phase >= 1:
		options.append(CHARGE)
	if repeats >= 1:
		options.erase(last_attack)
	next_attack = options[randi() % options.size()]
	attack_range = ATTACK_RANGES[next_attack]

func _windup(time: float) -> float:
	return max(time * windup_scale, MIN_WINDUP)

func _scaled(damage: int) -> int:
	return int(round(damage * damage_scale))

func _attack_tween() -> SceneTreeTween:
	if attack_tween:
		attack_tween.kill()
	attack_tween = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	return attack_tween

func _stop_attack() -> void:
	if attack_tween:
		attack_tween.kill()
	charging = false
	current_attack = NONE
	follow_up = NONE
	_set_telegraph(0.0)
	glow.modulate.a = 0.0
	sprite.modulate = Color.white
	hitbox_collision.set_deferred("disabled", true)
	stomp_shape.set_deferred("disabled", true)

func _set_telegraph(value: float) -> void:
	telegraph_progress = value
	telegraph.update()

func _draw_telegraph() -> void:
	if telegraph_progress <= 0.0:
		return
	match current_attack:
		SLAM:
			telegraph.draw_circle(hitbox.position, SLAM_RADIUS * telegraph_progress, TELEGRAPH_FILL)
			telegraph.draw_arc(hitbox.position, SLAM_RADIUS, 0.0, TAU, 40, TELEGRAPH_EDGE, 2.0)
		STOMP:
			telegraph.draw_circle(Vector2.ZERO, stomp_radius * telegraph_progress, TELEGRAPH_FILL)
			telegraph.draw_arc(Vector2.ZERO, stomp_radius, 0.0, TAU, 64, TELEGRAPH_EDGE, 2.0)
			if phase >= 1 and stomp_radius < OUTER_STOMP_RADIUS:
				telegraph.draw_arc(Vector2.ZERO, OUTER_STOMP_RADIUS, 0.0, TAU, 64, TELEGRAPH_FAINT, 2.0)
		CHARGE:
			var lane := Rect2(0.0, -CHARGE_RADIUS, CHARGE_SPEED * CHARGE_TIME + CHARGE_RADIUS, CHARGE_RADIUS * 2.0)
			telegraph.draw_set_transform(CHARGE_HEIGHT, charge_direction.angle(), Vector2.ONE)
			telegraph.draw_rect(Rect2(lane.position, Vector2(lane.size.x * telegraph_progress, lane.size.y)), TELEGRAPH_FILL)
			telegraph.draw_rect(lane, TELEGRAPH_EDGE, false, 2.0)
			telegraph.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _on_Hurtbox_area_entered(area: Area2D) -> void:
	if roaring:
		return
	._on_Hurtbox_area_entered(area)
	if dead or phase >= PHASE_THRESHOLDS.size():
		return
	if stats.health <= stats.max_health * PHASE_THRESHOLDS[phase]:
		_roar()

func _roar() -> void:
	phase += 1
	roaring = true
	_stop_attack()
	state = ATTACK
	velocity = Vector2.ZERO
	_play("idle", true)
	if phase >= 2:
		cooldown_scale = LATE_COOLDOWN_SCALE
		windup_scale = LATE_WINDUP_SCALE
		max_speed = int(base_speed * LATE_SPEED_SCALE)
	Game.hitstop(ROAR_SLOWMO, ROAR_SLOWMO_SCALE)
	Game.flash(sprite, 0.5)
	Game.shake(0.8)
	Game.popup_label(global_position + LABEL_OFFSET, ROAR_TEXTS[phase - 1], Game.BLOOD)
	_tint_world(PHASE_TINTS[phase])
	_push_player()
	get_tree().call_group("player", "add_gourd")
	if phase == 1:
		call_deferred("_summon")
	var tween := _attack_tween()
	tween.tween_interval(ROAR_TIME)
	tween.tween_callback(self, "_end_roar")

func _end_roar() -> void:
	roaring = false
	_end_boss_attack()

func _push_player() -> void:
	for player in get_tree().get_nodes_in_group("player"):
		var offset: Vector2 = player.global_position - global_position
		if offset.length() < ROAR_PUSH_RADIUS:
			player.push(offset.normalized() * ROAR_PUSH)

func _summon() -> void:
	var space := get_world_2d().direct_space_state
	var angle := randf() * TAU
	for i in SUMMON_COUNT:
		var point := global_position + Vector2(SUMMON_DISTANCE, 0).rotated(angle + TAU * i / SUMMON_COUNT)
		if not space.intersect_point(point, 1, [], WORLD_LAYER).empty():
			continue
		var add = MiniDeviling.instance()
		add.modulate.a = 0.0
		get_parent().add_child(add)
		add.global_position = point
		add.reset_physics_interpolation()
		add.create_tween().tween_property(add, "modulate:a", 1.0, SUMMON_FADE)
		adds.append(add)

func _spawn_dust(at: Vector2, size: float) -> void:
	var dust = StompDust.instance()
	dust.initial_velocity *= size
	get_tree().current_scene.add_child(dust)
	dust.global_position = at
	dust.reset_physics_interpolation()

func _tint_world(color: Color) -> void:
	for tint in get_tree().get_nodes_in_group("world_tint"):
		tint.create_tween().tween_property(tint, "color", color, TINT_TIME)

func _show_bar() -> void:
	if boss_bar == null:
		var layer := CanvasLayer.new()
		layer.layer = BAR_LAYER
		add_child(layer)
		boss_bar = BossBar.instance()
		layer.add_child(boss_bar)
	boss_bar.track(stats, BOSS_NAME, PHASE_THRESHOLDS)

func _on_player_lost(_body: Node) -> void:
	if engaged and not dead:
		get_tree().create_timer(RESET_TIME, false).connect("timeout", self, "_reset_fight")

func _reset_fight() -> void:
	if dead or not engaged or player_detection_zone.player != null:
		return
	engaged = false
	roaring = false
	_stop_attack()
	phase = 0
	cooldown_scale = 1.0
	windup_scale = 1.0
	max_speed = base_speed
	stats.health = stats.max_health
	for add in adds:
		if is_instance_valid(add):
			add.queue_free()
	adds.clear()
	state = IDLE
	_play("idle", true)
	Game.play_music(world_music)
	_tint_world(world_tint)
	get_tree().call_group("camera", "focus", null)
	if boss_bar:
		boss_bar.hide_bar()

func die() -> void:
	_stop_attack()
	.die()
	Game.hitstop(DEATH_SLOWMO, DEATH_SLOWMO_SCALE)
	Game.shake(1.0)
	if boss_bar:
		boss_bar.hide_bar()

func ending_scene() -> void:
	Checkpoint.last_position = null
	Game.change_scene("res://audio/cutscenes/ending.tscn")
