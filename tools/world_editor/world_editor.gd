extends Node2D

const BlankScene = preload("res://levels/custom/_blank.tscn")
const UITheme = preload("res://ui/theme.tres")
const GitMapPush = preload("res://tools/world_editor/git_map_push.gd")
const TILE := 16
const CUSTOM_DIR := "res://levels/custom"
const MAX_UNDO := 100
const PAN_SPEED := 420.0
const ZOOM_STEP := 0.1
const ZOOM_MIN := 0.25
const ZOOM_MAX := 3.0
const BRUSH_MAX := 5
const DIRT_TILE := 2
const LAYER_NAMES := ["Floor", "Overlay", "Solid", "Decor", "DesertDecor"]
const PROP_CATALOG := [
	{"name": "Tree", "path": "res://world/props/trees/tree.tscn"},
	{"name": "Stump", "path": "res://world/props/trees/cut_trees.tscn"},
	{"name": "Boulder", "path": "res://world/props/boulder/boulder.tscn"},
	{"name": "House1", "path": "res://world/props/houses/house1.tscn"},
	{"name": "House2", "path": "res://world/props/houses/house2.tscn"},
	{"name": "House3", "path": "res://world/props/houses/house3.tscn"},
	{"name": "House4", "path": "res://world/props/houses/house4.tscn"},
	{"name": "House5", "path": "res://world/props/houses/house5.tscn"},
	{"name": "House6", "path": "res://world/props/houses/house6.tscn"},
	{"name": "House7", "path": "res://world/props/houses/house7.tscn"},
	{"name": "LargeHouse", "path": "res://world/props/houses/large_house.tscn"},
	{"name": "Shrine", "path": "res://world/props/houses/shrine.tscn"},
	{"name": "Checkpoint", "path": "res://world/props/checkpoint/checkpoint.tscn"},
]

enum Mode { PAINT, FILL, PROP, SPAWN }

var map_root: Node2D
var map_path := ""
var map_name := "untitled"
var dirty := false
var playing := false
var mode := Mode.PAINT
var layer_name := "Floor"
var brush_size := 1
var tile_id := 0
var atlas_coord := Vector2.ZERO
var prop_index := 0
var undo_stack := []
var painting := false
var panning := false
var pan_last := Vector2.ZERO
var hover_cell := Vector2(-99999, -99999)
var status_label: Label
var name_edit: LineEdit
var tile_list: ItemList
var prop_list: ItemList
var layer_buttons := []
var mode_buttons := []
var open_list: ItemList
var open_panel: Panel
var editor_ui: CanvasLayer
var editor_root: Control
var editor_cam: Camera2D
var map_host: Node2D
var hud_play: CanvasLayer
var hud_play_root: Control

func _ready() -> void:
	pause_mode = Node.PAUSE_MODE_PROCESS
	map_host = Node2D.new()
	map_host.name = "MapHost"
	add_child(map_host)
	editor_cam = Camera2D.new()
	editor_cam.name = "EditorCamera"
	editor_cam.current = true
	editor_cam.zoom = Vector2.ONE
	add_child(editor_cam)
	_build_ui()
	_new_map()
	set_process(true)
	set_process_unhandled_input(true)

func _process(delta: float) -> void:
	if playing:
		return
	var move := Vector2.ZERO
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		move.x -= 1
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		move.x += 1
	if Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W):
		move.y -= 1
	if Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S):
		move.y += 1
	if move != Vector2.ZERO:
		editor_cam.position += move.normalized() * PAN_SPEED * delta * editor_cam.zoom.x
	update()

func _draw() -> void:
	if playing or map_root == null:
		return
	var map: TileMap = _active_map()
	if map == null:
		return
	var origin := map.map_to_world(hover_cell)
	var size := brush_size if mode == Mode.PAINT or mode == Mode.FILL else 1
	var color := Color(1, 1, 1, 0.35)
	match mode:
		Mode.PROP:
			color = Color(0.5, 0.9, 0.6, 0.4)
		Mode.SPAWN:
			color = Color(1.0, 0.7, 0.3, 0.45)
		Mode.FILL:
			color = Color(0.5, 0.7, 1.0, 0.35)
	for x in size:
		for y in size:
			var top_left := map.map_to_world(hover_cell + Vector2(x, y))
			draw_rect(Rect2(top_left, Vector2(TILE, TILE)), color, false, 1.0)
	if mode == Mode.SPAWN:
		draw_circle(origin + Vector2(TILE, TILE) * 0.5, 6.0, Color(1.0, 0.68, 0.32, 0.8))
	_draw_grid(map)

func _draw_grid(map: TileMap) -> void:
	if map_root == null:
		return
	var w: int = map_root.map_width
	var h: int = map_root.map_height
	var col := Color(1, 1, 1, 0.08)
	for x in range(w + 1):
		var a := map.map_to_world(Vector2(x, 0))
		var b := map.map_to_world(Vector2(x, h))
		draw_line(a, b, col, 1.0)
	for y in range(h + 1):
		var a := map.map_to_world(Vector2(0, y))
		var b := map.map_to_world(Vector2(w, y))
		draw_line(a, b, col, 1.0)

func _input(event: InputEvent) -> void:
	if playing and event.is_action_pressed("ui_cancel"):
		_stop_playtest()
		get_tree().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if playing:
		return
	if open_panel != null and open_panel.visible:
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event)
	elif event is InputEventKey and event.pressed and not event.echo:
		_handle_hotkey(event)

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	var world := get_global_mouse_position()
	hover_cell = _world_to_cell(world)
	if event.button_index == BUTTON_WHEEL_UP and event.pressed:
		_zoom_at(-ZOOM_STEP, world)
		get_tree().set_input_as_handled()
		return
	if event.button_index == BUTTON_WHEEL_DOWN and event.pressed:
		_zoom_at(ZOOM_STEP, world)
		get_tree().set_input_as_handled()
		return
	if event.button_index == BUTTON_MIDDLE:
		panning = event.pressed
		pan_last = event.position
		get_tree().set_input_as_handled()
		return
	if event.button_index == BUTTON_LEFT:
		if event.pressed:
			painting = true
			_apply_at(world, false)
		else:
			painting = false
		get_tree().set_input_as_handled()
		return
	if event.button_index == BUTTON_RIGHT:
		if event.pressed:
			painting = true
			_apply_at(world, true)
		else:
			painting = false
		get_tree().set_input_as_handled()

func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	var world := get_global_mouse_position()
	hover_cell = _world_to_cell(world)
	if panning:
		var delta: Vector2 = (pan_last - event.position) * editor_cam.zoom
		editor_cam.position += delta
		pan_last = event.position
		get_tree().set_input_as_handled()
		return
	if painting and (Input.is_mouse_button_pressed(BUTTON_LEFT) or Input.is_mouse_button_pressed(BUTTON_RIGHT)):
		_apply_at(world, Input.is_mouse_button_pressed(BUTTON_RIGHT))
		get_tree().set_input_as_handled()

func _handle_hotkey(event: InputEventKey) -> void:
	match event.scancode:
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			_set_layer(LAYER_NAMES[event.scancode - KEY_1])
		KEY_B:
			_set_mode(Mode.PAINT)
		KEY_F:
			_set_mode(Mode.FILL)
		KEY_P:
			if event.control:
				_push_map()
			else:
				_set_mode(Mode.PROP)
		KEY_T:
			_set_mode(Mode.SPAWN)
		KEY_Z:
			if event.control:
				_undo()
		KEY_S:
			if event.control:
				_save_map()
		KEY_BRACKETLEFT:
			brush_size = max(1, brush_size - 1)
			_set_status("Brush %d" % brush_size)
		KEY_BRACKETRIGHT:
			brush_size = min(BRUSH_MAX, brush_size + 1)
			_set_status("Brush %d" % brush_size)
		KEY_ENTER:
			if event.control:
				_start_playtest()

func _world_to_cell(world: Vector2) -> Vector2:
	var map := _active_map()
	if map == null:
		return Vector2.ZERO
	return map.world_to_map(world)

func _active_map() -> TileMap:
	if map_root == null:
		return null
	var maps: Dictionary = map_root.layer_maps()
	return maps.get(layer_name) as TileMap

func _apply_at(world: Vector2, erase: bool) -> void:
	match mode:
		Mode.PAINT:
			_paint_brush(_world_to_cell(world), erase)
		Mode.FILL:
			_fill_at(_world_to_cell(world), erase)
		Mode.PROP:
			if erase or Input.is_key_pressed(KEY_SHIFT):
				_remove_prop_near(world)
			else:
				_place_prop(world)
		Mode.SPAWN:
			_set_spawn(world)

func _paint_brush(center: Vector2, erase: bool) -> void:
	var map := _active_map()
	if map == null:
		return
	var changes := []
	for x in brush_size:
		for y in brush_size:
			var cell := center + Vector2(x, y)
			if not _in_bounds(cell):
				continue
			var before := _cell_state(map, cell)
			if erase:
				map.set_cellv(cell, TileMap.INVALID_CELL)
			else:
				map.set_cell(cell.x, cell.y, tile_id, false, false, false, atlas_coord)
			var after := _cell_state(map, cell)
			if not _cell_equal(before, after):
				changes.append({"cell": cell, "before": before, "after": after})
	if changes.empty():
		return
	if _layer_uses_bitmask(map):
		var r := _brush_rect(center)
		map.update_bitmask_region(r.position, r.end - Vector2.ONE)
		for item in changes:
			item.after = _cell_state(map, item.cell)
	_push_undo({"type": "tiles", "layer": layer_name, "changes": changes})
	_mark_dirty()

func _fill_at(start: Vector2, erase: bool) -> void:
	var map := _active_map()
	if map == null or not _in_bounds(start):
		return
	var target := _cell_state(map, start)
	var replacement_id := TileMap.INVALID_CELL if erase else tile_id
	var replacement_coord := Vector2.ZERO if erase else atlas_coord
	if not erase and target.id == replacement_id and target.coord == replacement_coord:
		return
	if erase and target.id == TileMap.INVALID_CELL:
		return
	var stack := [start]
	var seen := {}
	var changes := []
	while not stack.empty():
		var cell: Vector2 = stack.pop_back()
		var key := "%d,%d" % [cell.x, cell.y]
		if seen.has(key) or not _in_bounds(cell):
			continue
		seen[key] = true
		var state := _cell_state(map, cell)
		if state.id != target.id or state.coord != target.coord:
			continue
		var before := state
		if erase:
			map.set_cellv(cell, TileMap.INVALID_CELL)
		else:
			map.set_cell(cell.x, cell.y, tile_id, false, false, false, atlas_coord)
		changes.append({"cell": cell, "before": before, "after": _cell_state(map, cell)})
		stack.append(cell + Vector2.LEFT)
		stack.append(cell + Vector2.RIGHT)
		stack.append(cell + Vector2.UP)
		stack.append(cell + Vector2.DOWN)
	if changes.empty():
		return
	if _layer_uses_bitmask(map):
		map.update_bitmask_region(Vector2.ZERO, Vector2(map_root.map_width - 1, map_root.map_height - 1))
		for item in changes:
			item.after = _cell_state(map, item.cell)
	_push_undo({"type": "tiles", "layer": layer_name, "changes": changes})
	_mark_dirty()

func _place_prop(world: Vector2) -> void:
	if map_root == null or prop_index < 0 or prop_index >= PROP_CATALOG.size():
		return
	var entry: Dictionary = PROP_CATALOG[prop_index]
	var packed: PackedScene = load(entry.path)
	if packed == null:
		_set_status("Failed to load prop")
		return
	var prop = packed.instance()
	prop.position = world
	map_root.props.add_child(prop)
	_push_undo({"type": "prop_add", "node": prop, "path": entry.path, "position": world})
	_mark_dirty()

func _remove_prop_near(world: Vector2) -> void:
	if map_root == null:
		return
	var best: Node2D = null
	var best_dist := 48.0
	for child in map_root.props.get_children():
		if not child is Node2D:
			continue
		var dist: float = child.position.distance_to(world)
		if dist < best_dist:
			best_dist = dist
			best = child
	if best == null:
		return
	var path := best.filename
	var pos: Vector2 = best.position
	_push_undo({"type": "prop_remove", "path": path, "position": pos})
	best.queue_free()
	_mark_dirty()

func _set_spawn(world: Vector2) -> void:
	if map_root == null:
		return
	var before: Vector2 = map_root.spawn.position
	map_root.spawn.position = world
	if map_root.player:
		map_root.player.position = world
	_push_undo({"type": "spawn", "before": before, "after": world})
	_mark_dirty()

func _cell_state(map: TileMap, cell: Vector2) -> Dictionary:
	return {
		"id": map.get_cellv(cell),
		"coord": map.get_cell_autotile_coord(cell.x, cell.y),
		"flip_x": map.is_cell_x_flipped(cell.x, cell.y),
		"flip_y": map.is_cell_y_flipped(cell.x, cell.y),
		"transpose": map.is_cell_transposed(cell.x, cell.y),
	}

func _cell_equal(a: Dictionary, b: Dictionary) -> bool:
	return a.id == b.id and a.coord == b.coord and a.flip_x == b.flip_x and a.flip_y == b.flip_y and a.transpose == b.transpose

func _restore_cell(map: TileMap, cell: Vector2, state: Dictionary) -> void:
	map.set_cell(cell.x, cell.y, state.id, state.flip_x, state.flip_y, state.transpose, state.coord)

func _layer_uses_bitmask(map: TileMap) -> bool:
	if map == null or map.tile_set == null:
		return false
	for id in map.tile_set.get_tiles_ids():
		if map.tile_set.tile_get_tile_mode(id) == TileSet.AUTO_TILE:
			return true
	return false

func _brush_rect(center: Vector2) -> Rect2:
	return Rect2(center, Vector2(brush_size, brush_size))

func _in_bounds(cell: Vector2) -> bool:
	if map_root == null:
		return false
	return cell.x >= 0 and cell.y >= 0 and cell.x < map_root.map_width and cell.y < map_root.map_height

func _push_undo(op: Dictionary) -> void:
	undo_stack.append(op)
	while undo_stack.size() > MAX_UNDO:
		undo_stack.pop_front()

func _undo() -> void:
	if undo_stack.empty() or playing:
		return
	var op: Dictionary = undo_stack.pop_back()
	match op.type:
		"tiles":
			var map: TileMap = map_root.layer_maps().get(op.layer)
			if map == null:
				return
			for item in op.changes:
				_restore_cell(map, item.cell, item.before)
			if _layer_uses_bitmask(map):
				map.update_bitmask_region(Vector2.ZERO, Vector2(map_root.map_width - 1, map_root.map_height - 1))
		"prop_add":
			if op.has("node") and is_instance_valid(op.node):
				op.node.queue_free()
		"prop_remove":
			if op.path != "":
				var packed: PackedScene = load(op.path)
				if packed:
					var prop = packed.instance()
					prop.position = op.position
					map_root.props.add_child(prop)
		"spawn":
			map_root.spawn.position = op.before
			if map_root.player:
				map_root.player.position = op.before
	_mark_dirty()
	_set_status("Undo")

func _zoom_at(delta: float, world: Vector2) -> void:
	var old := editor_cam.zoom.x
	var next := clamp(old + delta, ZOOM_MIN, ZOOM_MAX)
	if is_equal_approx(old, next):
		return
	var before := world
	editor_cam.zoom = Vector2(next, next)
	var after := get_global_mouse_position()
	editor_cam.position += before - after

func _build_ui() -> void:
	editor_ui = CanvasLayer.new()
	editor_ui.layer = 20
	editor_ui.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(editor_ui)
	var root := Control.new()
	editor_root = root
	root.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	root.theme = UITheme
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	editor_ui.add_child(root)

	var top := HBoxContainer.new()
	top.set_anchors_and_margins_preset(Control.PRESET_TOP_WIDE)
	top.margin_left = 8
	top.margin_top = 6
	top.margin_right = -8
	top.margin_bottom = 34
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(top)

	top.add_child(_btn("New", "_on_new_pressed"))
	top.add_child(_btn("Open", "_on_open_pressed"))
	top.add_child(_btn("Save", "_on_save_pressed"))
	top.add_child(_btn("Save As", "_on_save_as_pressed"))
	top.add_child(_btn("Push", "_on_push_pressed"))
	top.add_child(_btn("Play", "_on_play_pressed"))
	top.add_child(_btn("Menu", "_on_menu_pressed"))

	name_edit = LineEdit.new()
	name_edit.rect_min_size = Vector2(120, 0)
	name_edit.text = map_name
	name_edit.connect("text_changed", self, "_on_name_changed")
	top.add_child(name_edit)

	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.text = "Ready"
	top.add_child(status_label)

	var left := VBoxContainer.new()
	left.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	left.margin_left = 8
	left.margin_top = 40
	left.margin_right = 168
	left.margin_bottom = -8
	left.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(left)

	left.add_child(_section("Mode"))
	var modes := HBoxContainer.new()
	left.add_child(modes)
	mode_buttons = [
		_toggle_btn("Paint", Mode.PAINT, modes),
		_toggle_btn("Fill", Mode.FILL, modes),
		_toggle_btn("Prop", Mode.PROP, modes),
		_toggle_btn("Spawn", Mode.SPAWN, modes),
	]
	_refresh_mode_buttons()

	left.add_child(_section("Layer"))
	var layers := VBoxContainer.new()
	left.add_child(layers)
	layer_buttons.clear()
	for name in LAYER_NAMES:
		var b := Button.new()
		b.text = name
		b.toggle_mode = true
		b.connect("pressed", self, "_set_layer", [name])
		layers.add_child(b)
		layer_buttons.append(b)
	_refresh_layer_buttons()

	var brush_row := HBoxContainer.new()
	left.add_child(brush_row)
	brush_row.add_child(_btn("-", "_on_brush_dec"))
	var brush_label := Label.new()
	brush_label.name = "BrushLabel"
	brush_label.text = "Brush 1"
	brush_row.add_child(brush_label)
	brush_row.add_child(_btn("+", "_on_brush_inc"))

	left.add_child(_section("Size (cells)"))
	var size_row := HBoxContainer.new()
	left.add_child(size_row)
	var w_edit := SpinBox.new()
	w_edit.name = "WidthEdit"
	w_edit.min_value = 16
	w_edit.max_value = 256
	w_edit.value = 96
	w_edit.connect("value_changed", self, "_on_width_changed")
	size_row.add_child(w_edit)
	var h_edit := SpinBox.new()
	h_edit.name = "HeightEdit"
	h_edit.min_value = 16
	h_edit.max_value = 256
	h_edit.value = 64
	h_edit.connect("value_changed", self, "_on_height_changed")
	size_row.add_child(h_edit)

	left.add_child(_section("Tiles"))
	tile_list = ItemList.new()
	tile_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tile_list.rect_min_size = Vector2(0, 120)
	tile_list.connect("item_selected", self, "_on_tile_selected")
	left.add_child(tile_list)

	left.add_child(_section("Props"))
	prop_list = ItemList.new()
	prop_list.rect_min_size = Vector2(0, 100)
	prop_list.connect("item_selected", self, "_on_prop_selected")
	left.add_child(prop_list)
	for entry in PROP_CATALOG:
		prop_list.add_item(entry.name)
	if PROP_CATALOG.size() > 0:
		prop_list.select(0)

	var help := Label.new()
	help.autowrap = true
	help.text = "WASD pan · Wheel zoom · LMB paint · RMB erase · Ctrl+S save · Ctrl+P push · Ctrl+Enter play · Esc exit play"
	help.rect_min_size = Vector2(0, 48)
	left.add_child(help)

	_build_open_panel(root)

func _build_open_panel(root: Control) -> void:
	open_panel = Panel.new()
	open_panel.visible = false
	open_panel.set_anchors_and_margins_preset(Control.PRESET_CENTER)
	open_panel.margin_left = -140
	open_panel.margin_top = -120
	open_panel.margin_right = 140
	open_panel.margin_bottom = 120
	open_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(open_panel)
	var box := VBoxContainer.new()
	box.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	box.margin_left = 8
	box.margin_top = 8
	box.margin_right = -8
	box.margin_bottom = -8
	open_panel.add_child(box)
	var title := Label.new()
	title.text = "Open custom map"
	title.align = Label.ALIGN_CENTER
	box.add_child(title)
	open_list = ItemList.new()
	open_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(open_list)
	var row := HBoxContainer.new()
	box.add_child(row)
	row.add_child(_btn("Load", "_on_open_confirm"))
	row.add_child(_btn("Cancel", "_on_open_cancel"))

func _section(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label

func _btn(text: String, method: String) -> Button:
	var button := Button.new()
	button.text = text
	button.connect("pressed", self, method)
	return button

func _toggle_btn(text: String, value: int, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.toggle_mode = true
	button.connect("pressed", self, "_set_mode", [value])
	parent.add_child(button)
	return button

func _on_name_changed(text: String) -> void:
	map_name = _sanitize_name(text)
	dirty = true

func _on_new_pressed() -> void:
	_new_map()

func _on_open_pressed() -> void:
	open_list.clear()
	for path in _list_custom_maps():
		open_list.add_item(path.get_file().get_basename())
		open_list.set_item_metadata(open_list.get_item_count() - 1, path)
	open_panel.visible = true

func _on_open_confirm() -> void:
	var selected := open_list.get_selected_items()
	if selected.empty():
		return
	var path: String = open_list.get_item_metadata(selected[0])
	open_panel.visible = false
	_load_map(path)

func _on_open_cancel() -> void:
	open_panel.visible = false

func _on_save_pressed() -> void:
	_save_map()

func _on_save_as_pressed() -> void:
	map_path = ""
	_save_map()

func _on_push_pressed() -> void:
	_push_map()

func _on_play_pressed() -> void:
	_start_playtest()

func _on_menu_pressed() -> void:
	Game.change_scene("res://ui/main_menu/main_menu.tscn")

func _on_brush_dec() -> void:
	brush_size = max(1, brush_size - 1)
	_update_brush_label()

func _on_brush_inc() -> void:
	brush_size = min(BRUSH_MAX, brush_size + 1)
	_update_brush_label()

func _on_width_changed(value: float) -> void:
	if map_root == null or playing:
		return
	map_root.map_width = int(value)
	map_root.rebuild_border()
	map_root._update_camera_limits()
	map_root._update_ground_variation()
	_mark_dirty()

func _on_height_changed(value: float) -> void:
	if map_root == null or playing:
		return
	map_root.map_height = int(value)
	map_root.rebuild_border()
	map_root._update_camera_limits()
	map_root._update_ground_variation()
	_mark_dirty()

func _sync_size_edits() -> void:
	if map_root == null or editor_root == null:
		return
	var w_edit: SpinBox = editor_root.find_node("WidthEdit", true, false)
	var h_edit: SpinBox = editor_root.find_node("HeightEdit", true, false)
	if w_edit:
		w_edit.value = map_root.map_width
	if h_edit:
		h_edit.value = map_root.map_height

func _update_brush_label() -> void:
	var label := editor_ui.find_node("BrushLabel", true, false)
	if label:
		label.text = "Brush %d" % brush_size

func _on_tile_selected(index: int) -> void:
	var meta = tile_list.get_item_metadata(index)
	if typeof(meta) != TYPE_DICTIONARY:
		return
	tile_id = meta.id
	atlas_coord = meta.coord

func _on_prop_selected(index: int) -> void:
	prop_index = index
	_set_mode(Mode.PROP)

func _set_mode(value: int) -> void:
	mode = value
	_refresh_mode_buttons()
	_set_status("Mode: %s" % ["Paint", "Fill", "Prop", "Spawn"][mode])

func _set_layer(name: String) -> void:
	layer_name = name
	_refresh_layer_buttons()
	_rebuild_tile_list()
	_set_status("Layer: %s" % layer_name)

func _refresh_mode_buttons() -> void:
	for i in mode_buttons.size():
		mode_buttons[i].pressed = (i == mode)

func _refresh_layer_buttons() -> void:
	for i in layer_buttons.size():
		layer_buttons[i].pressed = (LAYER_NAMES[i] == layer_name)

func _rebuild_tile_list() -> void:
	tile_list.clear()
	var map := _active_map()
	if map == null or map.tile_set == null:
		return
	var tileset: TileSet = map.tile_set
	for id in tileset.get_tiles_ids():
		var tile_mode: int = tileset.tile_get_tile_mode(id)
		var label := tileset.tile_get_name(id)
		if label == "":
			label = "Tile %d" % id
		if tile_mode == TileSet.ATLAS_TILE:
			var region: Rect2 = tileset.tile_get_region(id)
			var tile_size: Vector2 = tileset.autotile_get_size(id)
			if tile_size == Vector2.ZERO:
				tile_size = Vector2(TILE, TILE)
			var cols := int(region.size.x / tile_size.x)
			var rows := int(region.size.y / tile_size.y)
			for y in rows:
				for x in cols:
					var coord := Vector2(x, y)
					var idx := tile_list.get_item_count()
					tile_list.add_item("%s %d,%d" % [label, x, y])
					tile_list.set_item_metadata(idx, {"id": id, "coord": coord})
		else:
			var idx := tile_list.get_item_count()
			tile_list.add_item(label)
			tile_list.set_item_metadata(idx, {"id": id, "coord": Vector2.ZERO})
	if tile_list.get_item_count() > 0:
		tile_list.select(0)
		_on_tile_selected(0)

func _new_map() -> void:
	_set_map_instance(BlankScene.instance(), "", "untitled")
	_fill_default_floor()
	dirty = false
	_set_status("New map")

func _fill_default_floor() -> void:
	if map_root == null:
		return
	var floor_map: TileMap = map_root.floor_map
	for x in map_root.map_width:
		for y in map_root.map_height:
			floor_map.set_cell(x, y, DIRT_TILE)
	undo_stack.clear()

func _load_map(path: String) -> void:
	var packed: PackedScene = load(path)
	if packed == null:
		_set_status("Failed to load %s" % path)
		return
	var inst = packed.instance()
	if inst == null or not inst.has_method("layer_maps"):
		_set_status("Invalid custom map")
		if inst:
			inst.queue_free()
		return
	_set_map_instance(inst, path, path.get_file().get_basename())
	_set_status("Loaded %s" % path)

func _set_map_instance(inst: Node2D, path: String, name: String) -> void:
	if map_root:
		map_host.remove_child(map_root)
		map_root.free()
		map_root = null
	map_root = inst
	map_path = path
	map_name = name
	name_edit.text = map_name
	map_host.add_child(map_root)
	_prepare_edit_mode()
	undo_stack.clear()
	dirty = false
	editor_cam.position = Vector2(map_root.map_width * TILE, map_root.map_height * TILE) * 0.5
	_rebuild_tile_list()
	_refresh_layer_buttons()
	_sync_size_edits()

func _pause_control() -> Control:
	if map_root and map_root.has_node("Pause/Pause"):
		return map_root.get_node("Pause/Pause") as Control
	return null

func _set_map_hud_visible(show_health: bool, enable_pause := false) -> void:
	var pause_ctrl := _pause_control()
	if pause_ctrl:
		pause_ctrl.visible = enable_pause
		pause_ctrl.set_process_input(enable_pause)
	if map_root and map_root.has_node("CanvasLayer/HealthUI"):
		map_root.get_node("CanvasLayer/HealthUI").visible = show_health

func _prepare_edit_mode() -> void:
	playing = false
	if map_root.player:
		map_root.player.set_physics_process(false)
		map_root.player.set_process(false)
		map_root.player.visible = true
		if map_root.camera:
			map_root.camera.current = false
	_set_map_hud_visible(false, false)
	if hud_play_root:
		hud_play_root.visible = false
	editor_cam.current = true
	if editor_root:
		editor_root.visible = true
	map_root.rebuild_border()

func _start_playtest() -> void:
	if map_root == null or playing:
		return
	map_root.rebuild_border()
	map_root._update_camera_limits()
	map_root._update_ground_variation()
	if map_root.spawn and map_root.player:
		map_root.player.position = map_root.spawn.position
		map_root.player.use_checkpoint = false
		map_root.player.set_physics_process(true)
		map_root.player.set_process(true)
		if map_root.camera:
			map_root.camera.current = true
	editor_cam.current = false
	if editor_root:
		editor_root.visible = false
	# Esc returns to editor; pause menu stays off so Esc is free.
	_set_map_hud_visible(true, false)
	if hud_play == null:
		_build_play_hud()
	if hud_play_root:
		hud_play_root.visible = true
	playing = true
	_set_status("Playtest — Esc to edit")

func _stop_playtest() -> void:
	if not playing:
		return
	get_tree().paused = false
	_prepare_edit_mode()
	_set_status("Editing")

func _build_play_hud() -> void:
	hud_play = CanvasLayer.new()
	hud_play.layer = 30
	hud_play.pause_mode = Node.PAUSE_MODE_PROCESS
	add_child(hud_play)
	hud_play_root = Control.new()
	hud_play_root.set_anchors_and_margins_preset(Control.PRESET_WIDE)
	hud_play_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_play_root.theme = UITheme
	hud_play.add_child(hud_play_root)
	var bar := HBoxContainer.new()
	bar.set_anchors_and_margins_preset(Control.PRESET_TOP_RIGHT)
	bar.margin_left = -140
	bar.margin_top = 8
	bar.margin_right = -8
	bar.margin_bottom = 32
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	hud_play_root.add_child(bar)
	var back := Button.new()
	back.text = "Back to Editor"
	back.connect("pressed", self, "_stop_playtest")
	bar.add_child(back)

func _save_map() -> bool:
	if not OS.has_feature("editor"):
		_set_status("Save requires Godot editor")
		return false
	if map_root == null:
		return false
	map_name = _sanitize_name(name_edit.text)
	if map_name == "" or map_name.begins_with("_"):
		_set_status("Enter a valid map name")
		return false
	map_path = "%s/%s.tscn" % [CUSTOM_DIR, map_name]
	var dir := Directory.new()
	dir.make_dir_recursive(CUSTOM_DIR)
	_prepare_map_for_save()
	_own_tree(map_root, map_root)
	var packed := PackedScene.new()
	var err := packed.pack(map_root)
	if err != OK:
		_set_status("Pack failed (%d)" % err)
		_prepare_edit_mode()
		return false
	err = ResourceSaver.save(map_path, packed)
	if err != OK:
		_prepare_edit_mode()
		_set_status("Save failed (%d)" % err)
		return false
	dirty = false
	_prepare_edit_mode()
	_set_status("Saved %s" % map_path)
	return true

func _prepare_map_for_save() -> void:
	if map_root == null:
		return
	# Persist playable defaults (not editor-hidden UI).
	_set_map_hud_visible(true, true)
	if map_root.player:
		map_root.player.set_physics_process(true)
		map_root.player.set_process(true)
		map_root.player.position = map_root.spawn.position
		if map_root.camera:
			map_root.camera.current = true
	for child in map_root.border.get_children():
		map_root.border.remove_child(child)
		child.free()

func _push_map() -> void:
	if not _save_map():
		return
	if not GitMapPush.can_push():
		_set_status("git not available")
		return
	var result: Dictionary = GitMapPush.push_map(map_path)
	_set_status(result.message)

func _own_tree(node: Node, root: Node) -> void:
	node.owner = root
	if node.filename != "" and node != root:
		return
	for child in node.get_children():
		_own_tree(child, root)

func _sanitize_name(text: String) -> String:
	var allowed := "abcdefghijklmnopqrstuvwxyz0123456789_-"
	var out := ""
	var lower := text.to_lower()
	for i in lower.length():
		var ch := lower.substr(i, 1)
		if allowed.find(ch) != -1:
			out += ch
	return out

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

func _mark_dirty() -> void:
	dirty = true

func _set_status(text: String) -> void:
	if status_label:
		status_label.text = text

static func list_playable_maps() -> Array:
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
