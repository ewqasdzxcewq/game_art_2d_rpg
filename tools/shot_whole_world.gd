extends SceneTree

func _initialize():
	var world = load("res://levels/campaign/world.tscn").instance()
	root.add_child(world)
	var cam = _find_cam(world)
	if cam:
		var left := -1600.0
		var top := -1200.0
		var right := 10800.0
		var bottom := 3740.0
		cam.global_position = Vector2((left + right) * 0.5, (top + bottom) * 0.5)
		var vp := Vector2(1920, 1080)
		var z := max((right - left) / vp.x, (bottom - top) / vp.y) * 1.02
		cam.zoom = Vector2(z, z)
		cam.current = true
		print("pos=", cam.global_position, " zoom=", z)
	var t := Timer.new()
	t.wait_time = 0.35
	t.one_shot = true
	root.add_child(t)
	t.connect("timeout", self, "_capture")
	t.start()

func _capture():
	var img = root.get_viewport().get_texture().get_data()
	img.flip_y()
	img.save_png("res://tools/shots_whole_world.png")
	print("saved")
	quit()

func _find_cam(n):
	if n is Camera2D:
		return n
	for c in n.get_children():
		var r = _find_cam(c)
		if r:
			return r
	return null
