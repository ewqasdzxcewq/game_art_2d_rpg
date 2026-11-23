extends Control

const FADE_TIME := 0.5
const NOTCH_COLOR := Color(0.96, 0.92, 0.84, 0.7)
const NOTCH_OVERHANG := 2.0

var thresholds := []
var fade_tween: SceneTreeTween

onready var title: Label = $Name
onready var bar = $Bar
onready var notches: Control = $Notches

func _ready() -> void:
	modulate.a = 0.0
	notches.connect("draw", self, "_draw_notches")

func track(stats: Node, boss_name: String, phase_thresholds: Array) -> void:
	title.text = boss_name
	thresholds = phase_thresholds
	bar.reset(stats.health, stats.max_health)
	if not stats.is_connected("health_changed", bar, "set_value"):
		stats.connect("health_changed", bar, "set_value")
	notches.update()
	_fade(1.0)

func hide_bar() -> void:
	_fade(0.0)

func _fade(alpha: float) -> void:
	if fade_tween:
		fade_tween.kill()
	fade_tween = create_tween()
	fade_tween.tween_property(self, "modulate:a", alpha, FADE_TIME)

func _draw_notches() -> void:
	var top: float = bar.rect_position.y - NOTCH_OVERHANG
	var bottom: float = bar.rect_position.y + bar.rect_size.y + NOTCH_OVERHANG
	for threshold in thresholds:
		var x: float = bar.rect_position.x + bar.rect_size.x * threshold
		notches.draw_line(Vector2(x, top), Vector2(x, bottom), NOTCH_COLOR, 1.0)
