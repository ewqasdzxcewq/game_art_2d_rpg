extends KinematicBody2D

const DeathBurst = preload("res://vfx/death_burst.tscn")
const RUN_START_SPEED := 14.0
const RUN_STOP_SPEED := 5.0
const FLIP_DEADZONE := 8.0
const KNOCKBACK_FORCE := 140.0
const HEAVY_KNOCKBACK_SCALE := 1.8
const SOFT_PUSH_FORCE := 400.0
const DIFFICULTY_HEALTH := [1.0, 1.25, 1.6]
const DIFFICULTY_DAMAGE := [1.0, 1.25, 1.5]
const MAX_ATTACKERS := 2
const COOLDOWN_JITTER := 0.2
const FIRST_ATTACK_MIN := 0.2
const FIRST_ATTACK_MAX := 0.8
const LIGHT_HITSTOP := 0.03
const LIGHT_SHAKE := 0.12
const LIGHT_FLASH := 0.12
const HEAVY_HITSTOP := 0.07
const HEAVY_SHAKE := 0.3
const HEAVY_FLASH := 0.2
const SQUASH := Vector2(1.18, 0.84)
const SQUASH_TIME := 0.14
const DAMAGE_NUMBER_RISE := Vector2(0, -12)
const LIFESTEAL_HEAL := 5
const LEVEL_UP_OFFSET := Vector2(0, -56)

export var acceleration := 300
export var max_speed := 50
export var friction := 200
export var wander_target_range := 4
export var receives_knockback := true
export var attack_range := 40.0
export var attack_cooldown := 1.2
export var lunge_speed := 0.0
export var staggers := false
export var xp_reward := 1

enum { IDLE, WANDER, CHASE, ATTACK }

var knockback := Vector2.ZERO
var velocity := Vector2.ZERO
var state := IDLE
var dead := false
var current_anim := ""
var cooldown := 0.0
var damage_scale := 1.0
var heavy_staggers := true
var squash_tween: SceneTreeTween

onready var animation_tree: AnimationTree = $AnimationTree
onready var animation_state = animation_tree.get("parameters/playback")
onready var sprite: AnimatedSprite = $AnimatedSprite
onready var base_scale := sprite.scale
onready var stats = $Stats
onready var player_detection_zone = $PlayerDetectionZone
onready var hurtbox = $Hurtbox
onready var hurtbox_shape: CollisionShape2D = $Hurtbox/CollisionShape2D
onready var soft_collision = $SoftCollision
onready var wander_controller = $WanderController
onready var hitbox = $Hitbox
onready var hitbox_collision: CollisionShape2D = $Hitbox/CollisionShape2D

func _ready() -> void:
	animation_tree.active = true
	# Activation resets the state machine on the tree's next process; flush it now so the first _play() sticks.
	animation_tree.advance(0)
	state = pick_random_state([IDLE, WANDER])
	var difficulty: int = Game.get_difficulty()
	damage_scale = DIFFICULTY_DAMAGE[difficulty]
	stats.max_health = int(round(stats.max_health * DIFFICULTY_HEALTH[difficulty]))
	stats.health = stats.max_health
	hitbox.damage = int(round(hitbox.damage * damage_scale))

func _physics_process(delta: float) -> void:
	if dead:
		return

	knockback = knockback.move_toward(Vector2.ZERO, friction * delta)
	if cooldown > 0.0:
		cooldown -= delta

	match state:
		IDLE:
			velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
			seek_player()
			if wander_controller.get_time_left() == 0:
				update_wander()
		WANDER:
			seek_player()
			if wander_controller.get_time_left() == 0:
				update_wander()
			accelerate_towards_point(wander_controller.target_position, delta)
			_face(velocity.x)
			if global_position.distance_to(wander_controller.target_position) <= wander_target_range:
				state = IDLE
		CHASE:
			var player = player_detection_zone.player
			if player == null:
				state = IDLE
			else:
				_face(player.global_position.x - global_position.x)
				if global_position.distance_to(player.global_position) > attack_range:
					accelerate_towards_point(player.global_position, delta)
				else:
					velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
					if cooldown <= 0.0 and _can_attack():
						start_attack(player)
		ATTACK:
			velocity = velocity.move_toward(Vector2.ZERO, friction * delta)

	if state != IDLE or velocity != Vector2.ZERO or knockback != Vector2.ZERO:
		velocity += soft_collision.get_push_vector() * delta * SOFT_PUSH_FORCE
	var moved := move_and_slide(velocity + knockback)
	if state != ATTACK:
		var run_speed := RUN_STOP_SPEED if current_anim == "run" else RUN_START_SPEED
		_play("run" if moved.length() > run_speed else "idle")

func accelerate_towards_point(point: Vector2, delta: float) -> void:
	var direction := global_position.direction_to(point)
	velocity = velocity.move_toward(direction * max_speed, acceleration * delta)

func _face(x: float) -> void:
	if abs(x) > FLIP_DEADZONE:
		sprite.flip_h = x < 0

func _can_attack() -> bool:
	return get_tree().get_nodes_in_group("attacking").size() < MAX_ATTACKERS

func start_attack(player: Node2D) -> void:
	state = ATTACK
	velocity = Vector2.ZERO
	add_to_group("attacking")
	sprite.flip_h = player.global_position.x < global_position.x
	_play("attack", true)

func lunge() -> void:
	var player = player_detection_zone.player
	if dead or player == null:
		return
	velocity = global_position.direction_to(player.global_position) * lunge_speed

func attack_animation_finished() -> void:
	if dead:
		return
	_end_attack()
	state = CHASE

func _end_attack() -> void:
	if is_in_group("attacking"):
		remove_from_group("attacking")
	cooldown = attack_cooldown * rand_range(1.0 - COOLDOWN_JITTER, 1.0 + COOLDOWN_JITTER)

func update_wander() -> void:
	state = pick_random_state([IDLE, WANDER])
	wander_controller.start_wander_timer(rand_range(1, 3))

func seek_player() -> void:
	if not player_detection_zone.can_see_player():
		return
	state = CHASE
	cooldown = max(cooldown, rand_range(FIRST_ATTACK_MIN, FIRST_ATTACK_MAX))
	get_tree().call_group("hud", "ping")

func pick_random_state(state_list: Array) -> int:
	state_list.shuffle()
	return state_list.pop_front()

func die() -> void:
	if dead:
		return
	dead = true
	velocity = Vector2.ZERO
	knockback = Vector2.ZERO
	if is_in_group("attacking"):
		remove_from_group("attacking")
	sprite.modulate = Color.white
	hitbox_collision.set_deferred("disabled", true)
	if Checkpoint.lifesteal:
		PlayerStats.health += LIFESTEAL_HEAL
	if Checkpoint.add_xp(xp_reward):
		Game.popup_label(global_position + LEVEL_UP_OFFSET, "Level Up!", Game.EMBER)
	_play("defeat", true)
	var burst = DeathBurst.instance()
	get_tree().current_scene.add_child(burst)
	burst.global_position = sprite.global_position
	burst.reset_physics_interpolation()
	Game.hitstop(HEAVY_HITSTOP)
	Game.shake(HEAVY_SHAKE)

func _play(anim_name: String, restart := false) -> void:
	if current_anim == anim_name and not restart:
		return
	if current_anim == "attack":
		hitbox_collision.set_deferred("disabled", true)
	current_anim = anim_name
	animation_state.start(anim_name)

func _squash() -> void:
	if squash_tween:
		squash_tween.kill()
	squash_tween = sprite.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	squash_tween.tween_property(sprite, "scale", base_scale, SQUASH_TIME).from(base_scale * SQUASH) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _on_Hurtbox_area_entered(area: Area2D) -> void:
	if dead:
		return
	var damage: int = area.damage
	var heavy: bool = area.get("heavy") == true
	var direction: Vector2 = area.knockback_vector if area.get("knockback_vector") != null else Vector2.ZERO
	stats.health -= damage
	Game.damage_number(hurtbox_shape.global_position + DAMAGE_NUMBER_RISE, damage, heavy)
	if receives_knockback:
		knockback = direction * KNOCKBACK_FORCE * (HEAVY_KNOCKBACK_SCALE if heavy else 1.0)
	hurtbox.create_hit_effect()
	_squash()
	get_tree().call_group("hud", "ping")
	if dead:
		return
	Game.flash(sprite, HEAVY_FLASH if heavy else LIGHT_FLASH)
	Game.hitstop(HEAVY_HITSTOP if heavy else LIGHT_HITSTOP)
	Game.shake(HEAVY_SHAKE if heavy else LIGHT_SHAKE, direction)
	if state == ATTACK and (staggers or (heavy and heavy_staggers)):
		cancel_attack()

func cancel_attack() -> void:
	velocity = Vector2.ZERO
	sprite.modulate = Color.white
	_end_attack()
	state = CHASE
	_play("idle")

func _on_Stats_no_health() -> void:
	die()

func ending_scene() -> void:
	pass
