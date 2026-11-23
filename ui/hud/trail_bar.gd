extends Panel

const TRAIL_DELAY := 0.35
const TRAIL_TIME := 0.4
const PULSE_SCALE := 1.1
const SHAKE_OFFSETS := [Vector2(-3, 0), Vector2(3, 1), Vector2(-2, -1), Vector2(1, 0)]
const WARNING_ALPHA := 0.45
const WARNING_TIME := 0.45

var value := 1 setget set_value
var max_value := 1 setget set_max_value
var trail_tween: SceneTreeTween
var warning_tween: SceneTreeTween

onready var fill: ProgressBar = $Fill
onready var trail: ProgressBar = $Trail
onready var rest_position := rect_position

func _ready() -> void:
	rect_pivot_offset = rect_size / 2.0

func reset(new_value: int, new_max: int) -> void:
	max_value = int(max(new_max, 1))
	value = int(clamp(new_value, 0, max_value))
	for bar in [fill, trail]:
		bar.max_value = max_value
		bar.value = value

func set_max_value(new_max: int) -> void:
	max_value = int(max(new_max, 1))
	if fill == null:
		return
	fill.max_value = max_value
	trail.max_value = max_value
	self.value = int(min(value, max_value))

func set_value(new_value: int) -> void:
	var previous := value
	value = int(clamp(new_value, 0, max_value))
	if fill == null:
		return
	fill.value = value
	if trail_tween:
		trail_tween.kill()
	if value < previous:
		trail_tween = trail.create_tween()
		trail_tween.tween_property(trail, "value", float(value), TRAIL_TIME).set_delay(TRAIL_DELAY)
		_shake()
		return
	trail.value = value
	if value > previous:
		_pulse()

func set_warning(on: bool) -> void:
	if warning_tween:
		warning_tween.kill()
	fill.modulate.a = 1.0
	if not on:
		return
	warning_tween = fill.create_tween().set_loops()
	warning_tween.tween_property(fill, "modulate:a", WARNING_ALPHA, WARNING_TIME).set_trans(Tween.TRANS_SINE)
	warning_tween.tween_property(fill, "modulate:a", 1.0, WARNING_TIME).set_trans(Tween.TRANS_SINE)

func _shake() -> void:
	var tween := create_tween()
	for offset in SHAKE_OFFSETS:
		tween.tween_property(self, "rect_position", rest_position + offset, 0.04)
	tween.tween_property(self, "rect_position", rest_position, 0.04)

func _pulse() -> void:
	var tween := create_tween()
	tween.tween_property(self, "rect_scale", Vector2.ONE * PULSE_SCALE, 0.1).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "rect_scale", Vector2.ONE, 0.15).set_trans(Tween.TRANS_SINE)
