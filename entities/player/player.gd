extends KinematicBody2D

const ACCELERATION := 900.0
const MAX_SPEED := 150.0
const FRICTION := 1100.0
const DASH_TIME := 0.26
const DASH_START_SPEED := 960.0
const DASH_COOLDOWN_TIME := 0.5
const DASH_UPGRADE_SCALE := 0.75
const DASH_READY_MIN := 0.3
const ENEMY_LAYER_BIT := 4
const ATTACK_TIMEOUT := 0.6
const ATTACK_CANCEL_TIME := 0.2
const ATTACK_STEP := 110.0
const HEAVY_STEP := 200.0
const ATTACK_FRICTION := 650.0
const COMBO_HITS := 3
const COMBO_GRACE := 0.35
const HEAVY_DAMAGE_SCALE := 1.8
const DAMAGE_UPGRADE := 4
const BUFFER_TIME := 0.15
const HURT_IFRAMES := 1.0
const HURT_KNOCKBACK := 180.0
const HURT_HITSTOP := 0.09
const HURT_SHAKE := 0.5
const BLINK_INTERVAL := 0.08
const DUST_MIN_SPEED := 40.0
const AFTERIMAGE_INTERVAL := 0.035
const AFTERIMAGE_COLOR := Color(0.55, 0.8, 1.0, 0.55)
const GOURD_CHARGES := 3
const GOURD_HEAL := 35
const GOURD_TIME := 0.6
const HEAL_TINT := Color(0.5, 1.0, 0.55)
const LABEL_OFFSET := Vector2(0, -64)
const DAMAGE_NUMBER_OFFSET := Vector2(0, -48)
const HurtSound = preload("res://audio/sfx/hurt.wav")
const BLEND_PATHS := [
	"parameters/idle/blend_position",
	"parameters/run/blend_position",
	"parameters/attack/blend_position",
	"parameters/dash/blend_position",
	"parameters/defeat/blend_position",
]

enum { MOVE, DASH, ATTACK, DEFEAT, HEAL }

export var use_checkpoint := true

var state := MOVE
var gourd := GOURD_CHARGES
var heal_time := 0.0
var heal_tween: SceneTreeTween
var velocity := Vector2.ZERO
var dash_vector := Vector2.DOWN
var dash_cooldown := 0.0
var action_time := 0.0
var combo := 0
var combo_time := 0.0
var buffered := ""
var buffer_time := 0.0
var base_damage := 0
var current_anim := ""
var stats = PlayerStats
var blinking := false
var blink_time := 0.0
var afterimage_time := 0.0

onready var sprite: AnimatedSprite = $AnimatedSprite
onready var run_dust: CPUParticles2D = $RunDust
onready var animation_tree: AnimationTree = $AnimationTree
onready var animation_state = animation_tree.get("parameters/playback")
onready var sword_hitbox = $HitboxPivot/SwordHitbox
onready var sword_shape: CollisionShape2D = $HitboxPivot/SwordHitbox/CollisionShape2D
onready var sword_damage: int = sword_hitbox.damage
onready var hurtbox = $Hurtbox

func _enter_tree() -> void:
	if use_checkpoint and Checkpoint.last_position != null:
		global_position = Checkpoint.last_position

func _ready() -> void:
	stats.health = stats.max_health
	stats.connect("no_health", self, "start_defeat")
	hurtbox.connect("invincibility_ended", self, "_on_invincibility_ended")
	animation_tree.active = true
	# Activation resets the state machine on the tree's next process; flush it now so the first _play() sticks.
	animation_tree.advance(0)
	_face(dash_vector)
	reset_physics_interpolation()
	apply_upgrades()

func _process(delta: float) -> void:
	if not blinking:
		return
	blink_time += delta
	modulate.a = 1.0 if int(blink_time / BLINK_INTERVAL) % 2 == 0 else 0.35

func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_buffer_input()
	match state:
		MOVE:
			move_state(delta)
		DASH:
			dash_state(delta)
		ATTACK:
			attack_state(delta)
		HEAL:
			heal_state(delta)
		DEFEAT:
			velocity = Vector2.ZERO
	run_dust.emitting = state == DASH or (state == MOVE and velocity.length() > DUST_MIN_SPEED)

func move_state(delta: float) -> void:
	var input_vector := _input_vector()
	if input_vector != Vector2.ZERO:
		if input_vector != dash_vector:
			_face(input_vector)
		_play("run")
		velocity = velocity.move_toward(input_vector * MAX_SPEED, ACCELERATION * delta)
	else:
		_play("idle")
		velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)

	move()

	if buffered == "dash" and dash_cooldown <= 0.0:
		start_dash()
	elif buffered == "attack":
		start_attack()
	elif Input.is_action_just_pressed("heal") and gourd > 0 and stats.health < stats.max_health:
		start_heal()

func _input_vector() -> Vector2:
	return Vector2(
		Input.get_action_strength("ui_right") - Input.get_action_strength("ui_left"),
		Input.get_action_strength("ui_down") - Input.get_action_strength("ui_up")
	).normalized()

func _face(direction: Vector2) -> void:
	dash_vector = direction
	sword_hitbox.knockback_vector = direction
	for path in BLEND_PATHS:
		animation_tree.set(path, direction)

func _update_timers(delta: float) -> void:
	if dash_cooldown > 0.0:
		dash_cooldown -= delta
		if dash_cooldown <= 0.0 and _dash_cooldown_time() >= DASH_READY_MIN and state != DEFEAT:
			Game.flash(sprite, 0.15, 0.5)
	if combo_time > 0.0:
		combo_time -= delta
	if state != ATTACK and buffer_time > 0.0:
		buffer_time -= delta
		if buffer_time <= 0.0:
			buffered = ""

func _buffer_input() -> void:
	if Input.is_action_just_pressed("dash"):
		buffered = "dash"
		buffer_time = BUFFER_TIME
	elif Input.is_action_just_pressed("ui_accept"):
		buffered = "attack"
		buffer_time = BUFFER_TIME

func _clear_buffer() -> void:
	buffered = ""
	buffer_time = 0.0

func start_attack() -> void:
	_clear_buffer()
	var input_vector := _input_vector()
	if input_vector != Vector2.ZERO:
		_face(input_vector)
	combo = combo + 1 if combo_time > 0.0 and combo < COMBO_HITS else 1
	var heavy := combo == COMBO_HITS
	sword_hitbox.heavy = heavy
	sword_hitbox.damage = int(round(base_damage * (HEAVY_DAMAGE_SCALE if heavy else 1.0)))
	velocity = dash_vector * (HEAVY_STEP if heavy else ATTACK_STEP)
	action_time = 0.0
	state = ATTACK
	if heavy:
		Game.flash(sprite, 0.12, 0.6)
	_play("attack", true)

func attack_state(delta: float) -> void:
	action_time += delta
	velocity = velocity.move_toward(Vector2.ZERO, ATTACK_FRICTION * delta)
	move()
	if buffered == "dash" and dash_cooldown <= 0.0 and action_time >= ATTACK_CANCEL_TIME:
		start_dash()
	elif action_time >= ATTACK_TIMEOUT:
		attack_animation_finished()

func attack_animation_finished() -> void:
	if state != ATTACK:
		return
	_end_attack()
	if buffered == "attack":
		start_attack()
	elif buffered == "dash" and dash_cooldown <= 0.0:
		start_dash()

func _end_attack() -> void:
	sword_shape.set_deferred("disabled", true)
	combo_time = COMBO_GRACE
	state = MOVE

func start_dash() -> void:
	_clear_buffer()
	if state == ATTACK:
		_end_attack()
	var input_vector := _input_vector()
	if input_vector != Vector2.ZERO:
		_face(input_vector)
	state = DASH
	action_time = 0.0
	afterimage_time = 0.0
	dash_cooldown = _dash_cooldown_time()
	set_collision_mask_bit(ENEMY_LAYER_BIT, false)
	if not hurtbox.invincible:
		hurtbox.start_invincibility(DASH_TIME)
	get_tree().call_group("hud", "start_dash_cooldown", dash_cooldown)
	_play("dash", true)

func dash_state(delta: float) -> void:
	action_time += delta
	var progress := min(action_time / DASH_TIME, 1.0)
	var speed: float = lerp(DASH_START_SPEED, MAX_SPEED, 1.0 - pow(1.0 - progress, 2.0))
	velocity = dash_vector * speed
	move()
	afterimage_time -= delta
	if afterimage_time <= 0.0:
		afterimage_time = AFTERIMAGE_INTERVAL
		_spawn_afterimage()
	if action_time >= DASH_TIME:
		_end_dash()

func _end_dash() -> void:
	set_collision_mask_bit(ENEMY_LAYER_BIT, true)
	state = MOVE
	if buffered == "attack":
		start_attack()

func _dash_cooldown_time() -> float:
	return DASH_COOLDOWN_TIME * pow(DASH_UPGRADE_SCALE, Checkpoint.dash_upgrades)

func _spawn_afterimage() -> void:
	var ghost := Sprite.new()
	ghost.texture = sprite.frames.get_frame(sprite.animation, sprite.frame)
	ghost.centered = sprite.centered
	ghost.offset = sprite.offset
	ghost.flip_h = sprite.flip_h
	ghost.modulate = AFTERIMAGE_COLOR
	get_parent().add_child(ghost)
	ghost.global_transform = sprite.global_transform
	ghost.reset_physics_interpolation()
	var tween := ghost.create_tween()
	tween.tween_property(ghost, "modulate:a", 0.0, 0.25)
	tween.tween_callback(ghost, "queue_free")

func start_heal() -> void:
	state = HEAL
	heal_time = GOURD_TIME
	_play("idle")
	heal_tween = sprite.create_tween().set_loops(2)
	heal_tween.tween_property(sprite, "modulate", HEAL_TINT, GOURD_TIME / 4.0)
	heal_tween.tween_property(sprite, "modulate", Color.white, GOURD_TIME / 4.0)

func heal_state(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
	move()
	heal_time -= delta
	if heal_time > 0.0:
		return
	gourd -= 1
	var previous: int = stats.health
	stats.health += GOURD_HEAL
	_stop_heal()
	Game.flash(sprite)
	Game.popup_label(global_position + LABEL_OFFSET, "+%d" % (stats.health - previous), Game.JADE)
	_update_gourd()

func _stop_heal() -> void:
	if heal_tween:
		heal_tween.kill()
	sprite.modulate = Color.white
	state = MOVE

func apply_upgrades() -> void:
	base_damage = sword_damage + Checkpoint.damage_upgrades * DAMAGE_UPGRADE
	sword_hitbox.damage = base_damage
	refill_gourd()

func refill_gourd() -> void:
	gourd = _gourd_max()
	_update_gourd()

func add_gourd() -> void:
	gourd = int(min(gourd + 1, _gourd_max()))
	_update_gourd()

func _gourd_max() -> int:
	return GOURD_CHARGES + Checkpoint.gourd_upgrades

func _update_gourd() -> void:
	get_tree().call_group("hud", "set_gourd", gourd, _gourd_max())

func push(impulse: Vector2) -> void:
	if state != DASH and state != DEFEAT:
		velocity += impulse

func start_defeat() -> void:
	if state == DEFEAT:
		return
	state = DEFEAT
	velocity = Vector2.ZERO
	blinking = false
	modulate.a = 1.0
	sword_shape.set_deferred("disabled", true)
	set_collision_mask_bit(ENEMY_LAYER_BIT, true)
	_play("defeat", true)

func move() -> void:
	velocity = move_and_slide(velocity)

func _play(anim_name: String, restart := false) -> void:
	if current_anim == anim_name and not restart:
		return
	current_anim = anim_name
	animation_state.start(anim_name)

func defeat_animation_finished() -> void:
	Game.reload_scene()

func _on_Hurtbox_area_entered(area: Area2D) -> void:
	if state == DEFEAT or hurtbox.invincible:
		return
	if state == HEAL:
		_stop_heal()
	elif state == ATTACK:
		_end_attack()
	var damage: int = area.damage
	var direction := area.global_position.direction_to(global_position)
	stats.health -= damage
	Game.damage_number(global_position + DAMAGE_NUMBER_OFFSET, damage, false, Game.BLOOD)
	hurtbox.create_hit_effect()
	Game.play_sfx(HurtSound)
	Game.flash(sprite, 0.25)
	Game.hitstop(HURT_HITSTOP)
	Game.shake(HURT_SHAKE, direction)
	if state == DEFEAT:
		return
	hurtbox.start_invincibility(HURT_IFRAMES)
	blinking = true
	blink_time = 0.0
	if state == MOVE:
		velocity = direction * HURT_KNOCKBACK

func _on_invincibility_ended() -> void:
	blinking = false
	modulate.a = 1.0

func set_active(active: bool) -> void:
	if state == HEAL:
		_stop_heal()
	elif state != DEFEAT:
		state = MOVE
	set_collision_mask_bit(ENEMY_LAYER_BIT, true)
	sword_shape.set_deferred("disabled", true)
	_clear_buffer()
	velocity = Vector2.ZERO
	run_dust.emitting = false
	_play("idle")
	set_physics_process(active)
	set_process(active)
	set_process_input(active)
