extends Node2D

const MoveSound = preload("res://audio/sfx/menu_move.wav")
const SelectSound = preload("res://audio/sfx/menu_select.wav")
const FOCUS_SCALE := Vector2(1.08, 1.08)
const TITLE_RISE := 14.0
const WORLD_SCENE := "res://levels/campaign/world.tscn"
const ENDLESS_SCENE := "res://levels/endless/endless.tscn"
const EDITOR_SCENE := "res://tools/world_editor/world_editor.tscn"
const CUSTOM_DIR := "res://levels/custom"

onready var title: Sprite = $ColorRect/IRUGA
onready var buttons: VBoxContainer = $VBoxContainer
onready var continue_button: Button = $VBoxContainer/Continue
onready var start_button: Button = $"VBoxContainer/Start Game"
onready var difficulty_button: Button = $VBoxContainer/Difficulty
onready var quit_button: Button = $"VBoxContainer/Quit Game"

var custom_maps_button: Button
var custom_list: ItemList
var custom_panel: Panel

func _ready() -> void:
	_update_difficulty_text()
	$VBoxContainer/Endless.text = "Endless (Best %d)" % Game.get_best_score()
	_add_editor_entries()
	var first := start_button
	if Checkpoint.last_position != null:
		continue_button.show()
		start_button.focus_neighbour_top = start_button.get_path_to(continue_button)
		quit_button.focus_neighbour_bottom = quit_button.get_path_to(continue_button)
		first = continue_button
	first.grab_focus()
	for button in buttons.get_children():
		if not button is Button:
			continue
		button.rect_pivot_offset = button.rect_size / 2.0
		button.connect("focus_entered", self, "_on_button_focus_changed", [button, true])
		button.connect("focus_exited", self, "_on_button_focus_changed", [button, false])
		button.connect("mouse_entered", button, "grab_focus")
	_scale_button(first, true)
	_play_intro()

func _add_editor_entries() -> void:
	if not OS.has_feature("editor"):
		return
	var editor_btn := Button.new()
	editor_btn.text = "World Editor"
	editor_btn.connect("pressed", self, "_on_World_Editor_pressed")
	buttons.add_child(editor_btn)
	buttons.move_child(editor_btn, quit_button.get_index())
	custom_maps_button = Button.new()
	custom_maps_button.text = "Custom Maps"
	custom_maps_button.connect("pressed", self, "_on_Custom_Maps_pressed")
	buttons.add_child(custom_maps_button)
	buttons.move_child(custom_maps_button, quit_button.get_index())
	_build_custom_panel()

func _build_custom_panel() -> void:
	custom_panel = Panel.new()
	custom_panel.visible = false
	custom_panel.set_anchors_and_margins_preset(Control.PRESET_CENTER)
	custom_panel.margin_left = -140
	custom_panel.margin_top = -110
	custom_panel.margin_right = 140
	custom_panel.margin_bottom = 110
	custom_panel.theme = buttons.theme
	add_child(custom_panel)
	var box := VBoxContainer.new()
	box.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	box.margin_left = 8
	box.margin_top = 8
	box.margin_right = -8
	box.margin_bottom = -8
	custom_panel.add_child(box)
	var title_label := Label.new()
	title_label.text = "Play custom map"
	title_label.align = Label.ALIGN_CENTER
	box.add_child(title_label)
	custom_list = ItemList.new()
	custom_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(custom_list)
	var row := HBoxContainer.new()
	box.add_child(row)
	var play_btn := Button.new()
	play_btn.text = "Play"
	play_btn.connect("pressed", self, "_on_custom_play_pressed")
	row.add_child(play_btn)
	var cancel_btn := Button.new()
	cancel_btn.text = "Cancel"
	cancel_btn.connect("pressed", self, "_on_custom_cancel_pressed")
	row.add_child(cancel_btn)

func _play_intro() -> void:
	var title_y := title.position.y
	title.position.y += TITLE_RISE
	title.modulate.a = 0.0
	buttons.modulate.a = 0.0
	var tween := create_tween().set_parallel()
	tween.tween_property(title, "modulate:a", 1.0, 0.8)
	tween.tween_property(title, "position:y", title_y, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(buttons, "modulate:a", 1.0, 0.6).set_delay(0.5)

func _scale_button(button: Control, focused: bool) -> void:
	button.create_tween().tween_property(button, "rect_scale", FOCUS_SCALE if focused else Vector2.ONE, 0.1)

func _on_button_focus_changed(button: Control, focused: bool) -> void:
	_scale_button(button, focused)
	if focused:
		Game.play_sfx(MoveSound, -6.0)

func _on_Continue_pressed() -> void:
	Game.play_sfx(SelectSound)
	Game.change_scene(WORLD_SCENE)

func _on_Start_Game_pressed() -> void:
	Game.play_sfx(SelectSound)
	Checkpoint.reset()
	Game.change_scene("res://audio/cutscenes/video_player.tscn")

func _on_Endless_pressed() -> void:
	Game.play_sfx(SelectSound)
	Game.change_scene(ENDLESS_SCENE)

func _on_Difficulty_pressed() -> void:
	Game.play_sfx(SelectSound)
	Game.set_difficulty((Game.get_difficulty() + 1) % Game.DIFFICULTY_NAMES.size())
	_update_difficulty_text()

func _update_difficulty_text() -> void:
	difficulty_button.text = "Difficulty: " + Game.DIFFICULTY_NAMES[Game.get_difficulty()]

func _on_Quit_Game_pressed() -> void:
	get_tree().quit()

func _on_How_to_play_pressed() -> void:
	Game.play_sfx(SelectSound)
	Game.change_scene("res://ui/tutorial/tutorial.tscn")

func _on_World_Editor_pressed() -> void:
	Game.play_sfx(SelectSound)
	Game.change_scene(EDITOR_SCENE)

func _on_Custom_Maps_pressed() -> void:
	Game.play_sfx(SelectSound)
	if custom_panel == null:
		return
	custom_list.clear()
	for path in _list_custom_maps():
		custom_list.add_item(path.get_file().get_basename())
		custom_list.set_item_metadata(custom_list.get_item_count() - 1, path)
	custom_panel.visible = true

func _on_custom_play_pressed() -> void:
	if custom_list == null:
		return
	var selected := custom_list.get_selected_items()
	if selected.empty():
		return
	var path: String = custom_list.get_item_metadata(selected[0])
	custom_panel.visible = false
	Game.play_sfx(SelectSound)
	Game.change_scene(path)

func _on_custom_cancel_pressed() -> void:
	if custom_panel:
		custom_panel.visible = false

func _list_custom_maps() -> Array:
	var maps := []
	var dir := Directory.new()
	if dir.open(CUSTOM_DIR) != OK:
		return maps
	dir.list_dir_begin(true, true)
	var file := dir.get_next()
	while file != "":
		if file.ends_with(".tscn") and not file.begins_with("_"):
			maps.append("%s/%s" % [CUSTOM_DIR, file])
		file = dir.get_next()
	dir.list_dir_end()
	maps.sort()
	return maps
