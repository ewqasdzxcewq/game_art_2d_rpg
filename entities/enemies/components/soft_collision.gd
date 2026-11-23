extends Area2D

func get_push_vector() -> Vector2:
	var areas := get_overlapping_areas()
	if areas.empty():
		return Vector2.ZERO
	var push := Vector2.ZERO
	for area in areas:
		push += area.global_position.direction_to(global_position)
	return push.limit_length(1.0)
