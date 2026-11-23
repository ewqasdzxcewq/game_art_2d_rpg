extends Area2D

const SavedSound = preload("res://audio/sfx/menu_select.wav")
const TalkPrompt = preload("res://entities/npcs/talk_prompt.gd")
const ACTIVE_GLOW := Color(0.5, 0.7, 1.0, 0.5)
const LABEL_OFFSET := Vector2(0, -92)
const GLOW_DIM := 0.35
const GLOW_BRIGHT := 0.55

var player_near := false
var prompt: Node
var pulse: SceneTreeTween

onready var glow: Sprite = $Glow
onready var anim: AnimationPlayer = $AnimationPlayer

func _ready() -> void:
	add_to_group("interactable")
	anim.play("default")
	prompt = TalkPrompt.new()
	prompt.text = "Rest"
	add_child(prompt)
	set_process(false)
	pulse = glow.create_tween().set_loops()
	pulse.tween_property(glow, "modulate:a", GLOW_BRIGHT, 1.2).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(glow, "modulate:a", GLOW_DIM, 1.2).set_trans(Tween.TRANS_SINE)
	var notifier := VisibilityNotifier2D.new()
	notifier.rect = Rect2(-48, -96, 96, 112)
	add_child(notifier)
	notifier.connect("screen_entered", self, "_set_fx_active", [true])
	notifier.connect("screen_exited", self, "_set_fx_active", [false])

func _set_fx_active(active: bool) -> void:
	glow.visible = active
	if pulse == null:
		return
	if active:
		pulse.play()
		if not anim.is_playing():
			anim.play("active" if Checkpoint.last_position == global_position else "default")
	else:
		pulse.pause()
		anim.stop(false)

func _process(_delta: float) -> void:
	prompt.show_at(global_position, player_near)
	if not player_near and prompt.label.modulate.a <= 0.0:
		set_process(false)

func _unhandled_input(event: InputEvent) -> void:
	if player_near and event.is_action_pressed("use"):
		rest()

func interact_text() -> String:
	return "Rest" if player_near else ""

func rest() -> void:
	PlayerStats.health = PlayerStats.max_health
	get_tree().call_group("player", "refill_gourd")
	get_tree().call_group("mob_respawner", "respawn")
	Game.play_sfx(SavedSound)
	Game.popup_label(global_position + LABEL_OFFSET, "Checkpoint", Game.SKY)
	if Checkpoint.last_position == global_position:
		Checkpoint.save()
		return
	Checkpoint.last_position = global_position
	anim.play("active")
	glow.create_tween().tween_property(glow, "modulate", ACTIVE_GLOW, 0.4)

func _on_CheckpointObject_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		player_near = true
		set_process(true)

func _on_CheckpointObject_body_exited(body: Node) -> void:
	if body.is_in_group("player"):
		player_near = false
