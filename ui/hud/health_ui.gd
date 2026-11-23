extends Control

const FADE_DELAY := 2.5
const FADE_TIME := 0.6
const IDLE_BAR_ALPHA := 0.3
const LOW_HEALTH := 0.3
const DANGER_TIME := 0.4
const XP_WIDTH := 96.0
const PIP_Y := 7.0
const PIP_RADIUS := 2.5
const PIP_SPACING := 8.0
const DASH_GAP := 6.0
const DASH_RADIUS := 3.0
const EMPTY_ALPHA := 0.35
const TRACK_ALPHA := 0.5

var gourd := 0
var gourd_max := 0
var xp_ratio := 0.0
var dash_ratio := 1.0
var danger := 0.0
var low := false
var fade_tween: SceneTreeTween
var dash_tween: SceneTreeTween
var danger_tween: SceneTreeTween

onready var health_bar = $HealthBar
onready var pips: Control = $Pips

func _ready() -> void:
	add_to_group("hud")
	pips.connect("draw", self, "_draw_pips")
	health_bar.reset(PlayerStats.health, PlayerStats.max_health)
	PlayerStats.connect("health_changed", self, "_on_health_changed")
	PlayerStats.connect("max_health_changed", self, "_on_max_health_changed")
	Checkpoint.connect("xp_changed", self, "set_level")
	set_level(Checkpoint.level, Checkpoint.xp, Checkpoint.xp_needed())
	_update_danger()
	ping()

func ping() -> void:
	if fade_tween:
		fade_tween.kill()
	health_bar.modulate.a = 1.0
	pips.modulate.a = 1.0
	fade_tween = create_tween()
	fade_tween.tween_interval(FADE_DELAY)
	fade_tween.tween_property(health_bar, "modulate:a", 1.0 if low else IDLE_BAR_ALPHA, FADE_TIME)
	fade_tween.parallel().tween_property(pips, "modulate:a", 0.0, FADE_TIME)

func set_gourd(count: int, max_count: int) -> void:
	gourd = count
	gourd_max = max_count
	pips.update()
	ping()

func set_level(_level: int, xp: int, needed: int) -> void:
	xp_ratio = float(xp) / max(needed, 1)
	pips.update()

func start_dash_cooldown(duration: float) -> void:
	if dash_tween:
		dash_tween.kill()
	dash_tween = create_tween()
	dash_tween.tween_method(self, "_set_dash_ratio", 0.0, 1.0, duration)
	ping()

func _set_dash_ratio(value: float) -> void:
	dash_ratio = value
	pips.update()

func _on_health_changed(value: int) -> void:
	health_bar.value = value
	_update_danger()
	ping()

func _on_max_health_changed(value: int) -> void:
	health_bar.max_value = value
	_update_danger()

func _update_danger() -> void:
	var ratio := float(PlayerStats.health) / max(PlayerStats.max_health, 1)
	var now_low: bool = ratio <= LOW_HEALTH and PlayerStats.health > 0
	if now_low != low:
		low = now_low
		health_bar.set_warning(low)
	if danger_tween:
		danger_tween.kill()
	danger_tween = create_tween()
	danger_tween.tween_method(self, "_set_danger", danger, clamp(1.0 - ratio / LOW_HEALTH, 0.0, 1.0), DANGER_TIME)

func _set_danger(value: float) -> void:
	danger = value
	for vignette in get_tree().get_nodes_in_group("vignette"):
		vignette.material.set_shader_param("danger", value)

func _draw_pips() -> void:
	pips.draw_rect(Rect2(0, 0, XP_WIDTH, 1), Color(Game.INK.r, Game.INK.g, Game.INK.b, TRACK_ALPHA))
	pips.draw_rect(Rect2(0, 0, XP_WIDTH * xp_ratio, 1), Game.EMBER)
	var x := PIP_RADIUS
	for i in gourd_max:
		_draw_pip(Vector2(x, PIP_Y), PIP_RADIUS, 1.0 if i < gourd else 0.0, Game.JADE)
		x += PIP_SPACING
	_draw_pip(Vector2(x + DASH_GAP, PIP_Y), DASH_RADIUS, dash_ratio, Game.SKY)

func _draw_pip(center: Vector2, radius: float, fill: float, color: Color) -> void:
	if fill >= 1.0:
		pips.draw_circle(center, radius, color)
		return
	pips.draw_arc(center, radius, 0.0, TAU, 16, Color(color.r, color.g, color.b, EMPTY_ALPHA), 1.0)
	if fill > 0.0:
		pips.draw_arc(center, radius - 0.5, -PI / 2.0, -PI / 2.0 + TAU * fill, 16, color, 1.5)
