extends Area2D

const PickupSound = preload("res://audio/sfx/menu_select.wav")
const HeartTexture = preload("res://ui/hud/heart_ui_full.png")
const BOB_HEIGHT := 3.0
const BOB_TIME := 0.8
const BREATHE_SCALE := 1.08
const BUBBLE_RADIUS := 10.0
const RIPPLE_SPREAD := 8.0
const RIPPLE_TIME := 1.2
const RIPPLE_ALPHA := 0.6
const SHINE_COLOR := Color(1, 1, 1, 0.85)
const DROP_POINTS := [Vector2(0, -4.5), Vector2(-2.6, 0.5), Vector2(2.6, 0.5)]
const BLADE_POINTS := [Vector2(0, -6), Vector2(1.6, 1), Vector2(0, 2.5), Vector2(-1.6, 1)]
const CHEVRON_LEFT := [Vector2(-4, -3), Vector2(-1, 0), Vector2(-4, 3)]
const CHEVRON_RIGHT := [Vector2(0, -3), Vector2(3, 0), Vector2(0, 3)]
const LABEL_OFFSET := Vector2(0, -44)
const KINDS := [
	{ "text": "Max Health +20", "color": Color(1, 0.35, 0.4) },
	{ "text": "Lifesteal", "color": Color(0.75, 0.3, 1) },
	{ "text": "Damage Up", "color": Color(1, 0.6, 0.2) },
	{ "text": "Gourd +1", "color": Color(0.4, 0.9, 0.5) },
	{ "text": "Swift Dash", "color": Color(0.4, 0.8, 1) },
]

enum { HEALTH, LIFESTEAL, DAMAGE, GOURD, DASH }

export(int, "Health Upgrade", "Lifesteal", "Damage Up", "Gourd +1", "Swift Dash") var kind := HEALTH

onready var bubble: Node2D = $Bubble
onready var glow: Sprite = $Glow

var _tweens := []

func _ready() -> void:
	if Checkpoint.collected.has(str(get_path())):
		queue_free()
		return
	var color: Color = KINDS[kind].color
	glow.modulate = Color(color.r, color.g, color.b, glow.modulate.a)
	bubble.connect("draw", self, "_draw_bubble")
	var ripple := Node2D.new()
	ripple.show_behind_parent = true
	ripple.connect("draw", self, "_draw_ripple", [ripple])
	bubble.add_child(ripple)
	var bob := bubble.create_tween().set_loops().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	bob.tween_property(bubble, "position:y", bubble.position.y - BOB_HEIGHT, BOB_TIME).set_trans(Tween.TRANS_SINE)
	bob.parallel().tween_property(bubble, "scale", Vector2.ONE * BREATHE_SCALE, BOB_TIME).set_trans(Tween.TRANS_SINE)
	bob.tween_property(bubble, "position:y", bubble.position.y, BOB_TIME).set_trans(Tween.TRANS_SINE)
	bob.parallel().tween_property(bubble, "scale", Vector2.ONE, BOB_TIME).set_trans(Tween.TRANS_SINE)
	var spread := ripple.create_tween().set_loops().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	spread.tween_property(ripple, "scale", Vector2.ONE * (BUBBLE_RADIUS + RIPPLE_SPREAD) / BUBBLE_RADIUS, RIPPLE_TIME).from(Vector2.ONE)
	spread.parallel().tween_property(ripple, "modulate:a", 0.0, RIPPLE_TIME).from(RIPPLE_ALPHA)
	_tweens = [bob, spread]
	var notifier := VisibilityNotifier2D.new()
	notifier.rect = Rect2(-40, -56, 80, 72)
	add_child(notifier)
	notifier.connect("screen_entered", self, "_set_fx_active", [true])
	notifier.connect("screen_exited", self, "_set_fx_active", [false])

func _set_fx_active(active: bool) -> void:
	glow.visible = active
	for tween in _tweens:
		if tween == null:
			continue
		if active:
			tween.play()
		else:
			tween.pause()

func _draw_ripple(ripple: Node2D) -> void:
	ripple.draw_arc(Vector2.ZERO, BUBBLE_RADIUS, 0.0, TAU, 32, KINDS[kind].color, 1.0, true)

func _draw_bubble() -> void:
	var color: Color = KINDS[kind].color
	var fill := color
	fill.a = 0.25
	bubble.draw_circle(Vector2.ZERO, BUBBLE_RADIUS, fill)
	bubble.draw_arc(Vector2.ZERO, BUBBLE_RADIUS, 0.0, TAU, 32, color.lightened(0.4), 1.5, true)
	bubble.draw_arc(Vector2.ZERO, BUBBLE_RADIUS - 3.0, PI * 1.1, PI * 1.45, 8, SHINE_COLOR, 1.5, true)
	match kind:
		HEALTH:
			bubble.draw_texture(HeartTexture, (-HeartTexture.get_size() / 2.0).floor())
		LIFESTEAL:
			bubble.draw_circle(Vector2(0, 1.5), 3.0, color)
			bubble.draw_colored_polygon(DROP_POINTS, color)
		DAMAGE:
			bubble.draw_colored_polygon(BLADE_POINTS, color)
			bubble.draw_line(Vector2(-3, 2.5), Vector2(3, 2.5), color, 1.5)
			bubble.draw_line(Vector2(0, 2.5), Vector2(0, 5.5), color, 1.5)
		GOURD:
			bubble.draw_circle(Vector2(0, -2.5), 2.2, color)
			bubble.draw_circle(Vector2(0, 2), 3.2, color)
		DASH:
			bubble.draw_polyline(CHEVRON_LEFT, color, 1.5, true)
			bubble.draw_polyline(CHEVRON_RIGHT, color, 1.5, true)

func _on_Pickup_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	match kind:
		HEALTH:
			Checkpoint.health_upgrades += 1
		LIFESTEAL:
			Checkpoint.lifesteal = true
		DAMAGE:
			Checkpoint.damage_upgrades += 1
		GOURD:
			Checkpoint.gourd_upgrades += 1
		DASH:
			Checkpoint.dash_upgrades += 1
	Checkpoint.collect(str(get_path()))
	PlayerStats.health = PlayerStats.max_health
	body.apply_upgrades()
	Game.play_sfx(PickupSound)
	Game.shake(0.3)
	Game.popup_label(global_position + LABEL_OFFSET, KINDS[kind].text, KINDS[kind].color)
	queue_free()
