extends Node

const SAVE_PATH := "user://save.cfg"
const HEALTH_UPGRADE := 20
const XP_PER_LEVEL := 5
const LEVEL_HEALTH := 10

signal xp_changed(level, xp, xp_needed)

var last_position = null setget set_last_position
var collected := []
var health_upgrades := 0
var damage_upgrades := 0
var gourd_upgrades := 0
var dash_upgrades := 0
var lifesteal := false
var level := 1
var xp := 0
var base_max_health := 0

func _ready() -> void:
	base_max_health = PlayerStats.max_health
	var file := ConfigFile.new()
	file.load(SAVE_PATH)
	if file.has_section_key("checkpoint", "position"):
		last_position = file.get_value("checkpoint", "position")
	collected = file.get_value("progress", "collected", [])
	health_upgrades = file.get_value("progress", "health_upgrades", 0)
	damage_upgrades = file.get_value("progress", "damage_upgrades", 0)
	gourd_upgrades = file.get_value("progress", "gourd_upgrades", 0)
	dash_upgrades = file.get_value("progress", "dash_upgrades", 0)
	lifesteal = file.get_value("progress", "lifesteal", false)
	level = file.get_value("progress", "level", 1)
	xp = file.get_value("progress", "xp", 0)
	_apply_health()

func _notification(what: int) -> void:
	if what == MainLoop.NOTIFICATION_APP_PAUSED or what == MainLoop.NOTIFICATION_WM_QUIT_REQUEST:
		save()

func set_last_position(value) -> void:
	last_position = value
	save()

func collect(id: String) -> void:
	collected.append(id)
	_apply_health()
	save()

func reset() -> void:
	collected = []
	health_upgrades = 0
	damage_upgrades = 0
	gourd_upgrades = 0
	dash_upgrades = 0
	lifesteal = false
	level = 1
	xp = 0
	_apply_health()
	self.last_position = null

func xp_needed() -> int:
	return level * XP_PER_LEVEL

func add_xp(amount: int) -> bool:
	if amount <= 0:
		return false
	xp += amount
	var leveled := false
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		leveled = true
	if leveled:
		_apply_health()
		PlayerStats.health = PlayerStats.max_health
		save()
	emit_signal("xp_changed", level, xp, xp_needed())
	return leveled

func _apply_health() -> void:
	PlayerStats.max_health = base_max_health + health_upgrades * HEALTH_UPGRADE + (level - 1) * LEVEL_HEALTH

func save() -> void:
	var file := ConfigFile.new()
	file.set_value("checkpoint", "position", last_position)
	file.set_value("progress", "collected", collected)
	file.set_value("progress", "health_upgrades", health_upgrades)
	file.set_value("progress", "damage_upgrades", damage_upgrades)
	file.set_value("progress", "gourd_upgrades", gourd_upgrades)
	file.set_value("progress", "dash_upgrades", dash_upgrades)
	file.set_value("progress", "lifesteal", lifesteal)
	file.set_value("progress", "level", level)
	file.set_value("progress", "xp", xp)
	file.save(SAVE_PATH)
