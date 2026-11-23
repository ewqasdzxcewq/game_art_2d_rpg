extends Camera2D

const MAX_OFFSET := 10.0
const DECAY := 2.5
const NOISE_SPEED := 70.0
const KICK_STRENGTH := 16.0
const KICK_DECAY := 12.0
const FOCUS_SPEED := 2.5
const FOCUS_MAX_OFFSET := 120.0
const FOCUS_HEIGHT := Vector2(0, -90)
const SETTLED := 0.002

var trauma := 0.0
var time := 0.0
var kick := Vector2.ZERO
var focus_offset := Vector2.ZERO
var focus_target: Node2D
var noise := OpenSimplexNoise.new()

func _ready() -> void:
	add_to_group("camera")
	noise.period = 3.0
	noise.octaves = 2
	set_physics_process(false)

func shake(amount: float, direction := Vector2.ZERO) -> void:
	trauma = min(trauma + amount, 1.0)
	kick += direction * KICK_STRENGTH * amount
	set_physics_process(true)

func focus(target: Node2D = null) -> void:
	focus_target = target
	set_physics_process(true)

func _physics_process(delta: float) -> void:
	time += delta
	trauma = max(trauma - DECAY * delta, 0.0)
	kick = kick.linear_interpolate(Vector2.ZERO, min(KICK_DECAY * delta, 1.0))
	var goal_offset := Vector2.ZERO
	if is_instance_valid(focus_target):
		goal_offset = ((focus_target.global_position + FOCUS_HEIGHT - global_position) * 0.5).limit_length(FOCUS_MAX_OFFSET)
	focus_offset = focus_offset.linear_interpolate(goal_offset, min(FOCUS_SPEED * delta, 1.0))
	var power := trauma * trauma * MAX_OFFSET
	var jitter := Vector2(noise.get_noise_2d(time * NOISE_SPEED, 0.0), noise.get_noise_2d(0.0, time * NOISE_SPEED))
	offset = focus_offset + kick + jitter * power
	if trauma > 0.0 or kick.length() > SETTLED or is_instance_valid(focus_target) \
			or focus_offset.length() > SETTLED * 100.0:
		return
	offset = Vector2.ZERO
	focus_offset = Vector2.ZERO
	set_physics_process(false)
