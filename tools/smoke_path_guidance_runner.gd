extends Node

func _ready() -> void:
	print("SMOKE_PATH: start")
	Checkpoint.last_position = null
	var packed: PackedScene = load("res://levels/campaign/world.tscn")
	assert(packed != null)
	print("SMOKE_PATH: instancing world")
	var root: Node = packed.instance()
	add_child(root)
	print("SMOKE_PATH: world ready")
	var guidance: Node = root.get_node_or_null("PathGuidance")
	assert(guidance != null)
	var player: Node2D = root.get_node_or_null("Middleground/Player") as Node2D
	assert(player != null)
	player.global_position = Vector2(70, 593)
	if not player.is_in_group("player"):
		player.add_to_group("player")
	for _i in 60:
		yield(get_tree(), "idle_frame")
		if guidance._ready_graph:
			break
	guidance._refresh_path()
	var layer: TileMap = root.get_node_or_null("World/Guidance") as TileMap
	assert(layer != null)
	assert(layer.collision_layer == 0)
	var painted: int = layer.get_used_cells().size()
	var rim_hits := 0
	for cell in guidance._painted:
		if guidance._cell_cost(cell) >= guidance.COST_RIM:
			rim_hits += 1
	print("SMOKE_PATH: guidance cells=", painted, " walkable=", guidance._walkable.size(),
			" preferred=", guidance._preferred.size(), " rim_hits=", rim_hits)
	assert(guidance._ready_graph)
	assert(painted > 0)
	assert(rim_hits == 0)
	print("SMOKE_PATH: passed")
	get_tree().quit()
