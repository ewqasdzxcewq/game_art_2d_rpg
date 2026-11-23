extends CanvasLayer

const FADE_TIME := 0.35
const MUSIC_FADE_TIME := 1.2
const SILENT_DB := -60.0
const HITSTOP_SCALE := 0.05
const SETTINGS_PATH := "user://settings.cfg"
const VOLUME_BUSES := ["Music", "SFX"]
const FPS_OPTIONS := [30, 60, 120, 144, 0]
const HitFlashShader = preload("res://vfx/hit_flash.shader")
const WarmUpTexture = preload("res://vfx/light_soft.png")
const UITheme = preload("res://ui/theme.tres")
const WARM_UP_POSITION := Vector2(1, 1)
const WARM_UP_SCALE := 0.01
const WARM_UP_ALPHA := 0.02
const WARM_UP_TIME := 0.5
const DIFFICULTY_NAMES := ["Normal", "Hard", "Insane"]
const INK := Color(0.08, 0.06, 0.07)
const BONE := Color(0.96, 0.92, 0.84)
const EMBER := Color(1.0, 0.68, 0.32)
const BLOOD := Color(0.88, 0.24, 0.26)
const JADE := Color(0.5, 0.92, 0.62)
const SKY := Color(0.56, 0.82, 1.0)
const WORLD_LABEL_LAYER := 4
const LABEL_SIZE := Vector2(200, 16)
const POPUP_RISE := 10.0
const DAMAGE_RISE := 14.0
const DAMAGE_TIME := 0.6
const DAMAGE_FADE := 0.25
const DAMAGE_POP := 1.5
const DAMAGE_HEAVY_SCALE := 1.35
const DAMAGE_JITTER := 6.0

enum { NORMAL, HARD, INSANE }

var _changing := false
var _hitstop_end_msec := 0
var _slowmo_end_msec := 0
var _slowmo_scale := 1.0
var _fade := ColorRect.new()
var _fade_tween := Tween.new()
var _music_tween := Tween.new()
var _music := AudioStreamPlayer.new()
var _music_out := AudioStreamPlayer.new()
var _world_labels := CanvasLayer.new()
var _settings := ConfigFile.new()
var _scene: PackedScene

func _ready() -> void:
	randomize()
	pause_mode = PAUSE_MODE_PROCESS
	layer = 128
	_fade.color = Color.black
	_fade.modulate.a = 0.0
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_WIDE)
	add_child(_fade)
	add_child(_fade_tween)
	add_child(_music_tween)
	_world_labels.layer = WORLD_LABEL_LAYER
	_world_labels.follow_viewport_enable = true
	add_child(_world_labels)
	for player in [_music, _music_out]:
		player.bus = "Music"
		player.connect("finished", self, "_on_music_finished", [player])
		add_child(player)
	set_process(false)
	_load_settings()
	_warm_up_shaders()

func _process(_delta: float) -> void:
	_update_time_scale()

func change_scene(path: String) -> void:
	if _changing:
		return
	_changing = true
	_fade_to(1.0)
	yield(_fade_tween, "tween_all_completed")
	get_tree().paused = false
	_hitstop_end_msec = 0
	_slowmo_end_msec = 0
	Engine.time_scale = 1.0
	for label in _world_labels.get_children():
		label.queue_free()
	Checkpoint.save()
	_scene = load(path)
	get_tree().change_scene_to(_scene)
	_fade_to(0.0)
	yield(_fade_tween, "tween_all_completed")
	_changing = false

func reload_scene() -> void:
	change_scene(get_tree().current_scene.filename)

func play_sfx(stream: AudioStream, volume_db := 0.0) -> void:
	if stream == null:
		return
	var sfx := AudioStreamPlayer.new()
	sfx.stream = stream
	sfx.volume_db = volume_db
	sfx.bus = "SFX"
	add_child(sfx)
	sfx.connect("finished", sfx, "queue_free")
	sfx.play()

func play_music(stream: AudioStream) -> void:
	if stream == null or (_music.stream == stream and _music.playing):
		return
	var previous := _music
	_music = _music_out
	_music_out = previous
	_music.stream = stream
	_music.volume_db = SILENT_DB
	_music.play()
	_music_tween.remove_all()
	_music_tween.interpolate_property(_music, "volume_db", SILENT_DB, 0.0, MUSIC_FADE_TIME, Tween.TRANS_SINE, Tween.EASE_OUT)
	_music_tween.interpolate_property(_music_out, "volume_db", _music_out.volume_db, SILENT_DB, MUSIC_FADE_TIME)
	_music_tween.interpolate_callback(_music_out, MUSIC_FADE_TIME, "stop")
	_music_tween.start()

func get_music() -> AudioStream:
	return _music.stream

func stop_music() -> void:
	_music_tween.remove_all()
	_music_tween.interpolate_property(_music, "volume_db", _music.volume_db, SILENT_DB, FADE_TIME)
	_music_tween.interpolate_callback(_music, FADE_TIME, "stop")
	_music_tween.start()
	_music_out.stop()

func hitstop(duration: float, time_scale := HITSTOP_SCALE) -> void:
	var end := OS.get_ticks_msec() + int(duration * 1000.0)
	if time_scale <= HITSTOP_SCALE:
		_hitstop_end_msec = int(max(_hitstop_end_msec, end))
	else:
		_slowmo_end_msec = int(max(_slowmo_end_msec, end))
		_slowmo_scale = time_scale
	_update_time_scale()

func shake(amount: float, direction := Vector2.ZERO) -> void:
	var strength := get_shake_strength()
	if strength <= 0.0:
		return
	get_tree().call_group("camera", "shake", amount * strength, direction * strength)

func flash(item: CanvasItem, duration := 0.2, strength := 1.0) -> void:
	var material := item.material as ShaderMaterial
	if material == null:
		material = ShaderMaterial.new()
		material.shader = HitFlashShader
		item.material = material
	item.create_tween().tween_property(material, "shader_param/flash", 0.0, duration).from(strength)

func popup_label(world_position: Vector2, text: String, color: Color) -> void:
	var holder := _world_label(world_position, text, color)
	var tween := holder.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_property(holder, "modulate:a", 1.0, 0.2).from(0.0)
	tween.parallel().tween_property(holder, "position:y", world_position.y - POPUP_RISE, 1.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(holder, "modulate:a", 0.0, 0.4)
	tween.tween_callback(holder, "queue_free")

func damage_number(world_position: Vector2, amount: int, heavy := false, color := BONE) -> void:
	var start := world_position + Vector2(rand_range(-DAMAGE_JITTER, DAMAGE_JITTER), 0.0)
	var holder := _world_label(start, str(amount), EMBER if heavy else color)
	var size := Vector2.ONE * (DAMAGE_HEAVY_SCALE if heavy else 1.0)
	var tween := holder.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	tween.tween_property(holder, "scale", size, 0.12).from(size * DAMAGE_POP) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(holder, "position:y", start.y - DAMAGE_RISE, DAMAGE_TIME) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.parallel().tween_property(holder, "modulate:a", 0.0, DAMAGE_FADE).set_delay(DAMAGE_TIME - DAMAGE_FADE)
	tween.tween_callback(holder, "queue_free")

func get_bus_volume(bus_name: String) -> float:
	return float(_settings.get_value("audio", bus_name, 1.0))

func set_bus_volume(bus_name: String, linear: float) -> void:
	_apply_bus_volume(bus_name, linear)
	_save_setting("audio", bus_name, linear)

func get_shake_strength() -> float:
	return float(_settings.get_value("video", "shake", 1.0))

func set_shake_strength(value: float) -> void:
	_save_setting("video", "shake", value)

func get_difficulty() -> int:
	return int(_settings.get_value("game", "difficulty", NORMAL))

func set_difficulty(value: int) -> void:
	_save_setting("game", "difficulty", value)

func get_best_score() -> int:
	return int(_settings.get_value("endless", "best_score", 0))

func set_best_score(value: int) -> void:
	_save_setting("endless", "best_score", value)

func get_max_fps() -> int:
	return int(_settings.get_value("video", "max_fps", 60 if OS.has_touchscreen_ui_hint() else 0))

func set_max_fps(fps: int) -> void:
	Engine.target_fps = fps
	_save_setting("video", "max_fps", fps)

func _update_time_scale() -> void:
	var now := OS.get_ticks_msec()
	if now < _hitstop_end_msec:
		Engine.time_scale = HITSTOP_SCALE
	elif now < _slowmo_end_msec:
		Engine.time_scale = _slowmo_scale
	else:
		Engine.time_scale = 1.0
		set_process(false)
		return
	set_process(true)

func _world_label(world_position: Vector2, text: String, color: Color) -> Node2D:
	var holder := Node2D.new()
	var label := Label.new()
	label.theme = UITheme
	label.text = text
	label.align = Label.ALIGN_CENTER
	label.valign = Label.VALIGN_CENTER
	label.rect_position = -LABEL_SIZE / 2.0
	label.rect_size = LABEL_SIZE
	label.add_color_override("font_color", color)
	holder.add_child(label)
	_world_labels.add_child(holder)
	holder.position = world_position
	holder.reset_physics_interpolation()
	return holder

func _warm_up_shaders() -> void:
	var flash_material := ShaderMaterial.new()
	flash_material.shader = HitFlashShader
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	for material in [flash_material, additive]:
		var sprite := Sprite.new()
		sprite.texture = WarmUpTexture
		sprite.material = material
		sprite.position = WARM_UP_POSITION
		sprite.scale = Vector2.ONE * WARM_UP_SCALE
		sprite.modulate.a = WARM_UP_ALPHA
		add_child(sprite)
		get_tree().create_timer(WARM_UP_TIME).connect("timeout", sprite, "queue_free")

func _save_setting(section: String, key: String, value) -> void:
	_settings.set_value(section, key, value)
	_settings.save(SETTINGS_PATH)

func _apply_bus_volume(bus_name: String, linear: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, linear <= 0.0)
	AudioServer.set_bus_volume_db(index, linear2db(max(linear, 0.0001)))

func _load_settings() -> void:
	_settings.load(SETTINGS_PATH)
	for bus_name in VOLUME_BUSES:
		_apply_bus_volume(bus_name, get_bus_volume(bus_name))
	Engine.target_fps = get_max_fps()

func _fade_to(alpha: float) -> void:
	_fade_tween.remove_all()
	_fade_tween.interpolate_property(_fade, "modulate:a", _fade.modulate.a, alpha, FADE_TIME)
	_fade_tween.start()

func _on_music_finished(player: AudioStreamPlayer) -> void:
	if player == _music:
		player.play()
