extends Node

const WAYPOINTS := [
	"Middleground/Checkpoints/CheckpointDesert",
	"Middleground/Checkpoints/Checkpoint",
	"Middleground/Checkpoints/CheckpointObject",
	"Middleground/Checkpoints/CheckpointObject4",
	"Middleground/Mobs/KingDeviling",
]

const SPAWNS := {
	"Player": Vector2(70, 593),
	"CheckpointDesert": Vector2(605, 1453),
	"Checkpoint": Vector2(2279, 2428),
	"CheckpointObject": Vector2(3190, 1229),
	"CheckpointObject4": Vector2(4964, 1140),
}

func _ready() -> void:
	print("DIAG: start")
	Checkpoint.last_position = null
	var root: Node = load("res://levels/campaign/world.tscn").instance()
	add_child(root)
	var guidance: Node = root.get_node("PathGuidance")
	var player: Node2D = root.get_node("Middleground/Player")
	if not player.is_in_group("player"):
		player.add_to_group("player")
	for _i in 60:
		yield(get_tree(), "idle_frame")
		if guidance._ready_graph:
			break
	assert(guidance._ready_graph)

	print("DIAG preferred=", guidance._preferred.size(),
			" bridge=", guidance._bridge_cells.size(),
			" mesa_cut=", guidance._mesa_cuts.size(),
			" walkable=", guidance._walkable.size())

	var names := ["Player"]
	for path_name in WAYPOINTS:
		names.append(root.get_node(path_name).name)

	# Evaluate each spine segment from that segment's start spawn.
	var starts := ["Player", "CheckpointDesert", "Checkpoint", "CheckpointObject", "CheckpointObject4"]
	for i in range(starts.size()):
		var start_name: String = starts[i]
		player.global_position = SPAWNS[start_name]
		guidance._refresh_path()
		var bridge_hits := 0
		var mesa_hits := 0
		var rim_hits := 0
		var road_hits := 0
		for cell in guidance._painted:
			if guidance._bridge_cells.has(cell):
				bridge_hits += 1
			elif guidance._mesa_cuts.has(cell):
				mesa_hits += 1
			elif guidance._cell_cost(cell) >= guidance.COST_RIM:
				rim_hits += 1
			else:
				road_hits += 1
		var target = guidance._next_waypoint(player.global_position)
		print("DIAG from=", start_name, " -> ", target.name if target else "done",
				" painted=", guidance._painted.size(),
				" road=", road_hits, " bridge=", bridge_hits, " mesa=", mesa_hits, " rim=", rim_hits)

	print("DIAG done")
	get_tree().quit()
