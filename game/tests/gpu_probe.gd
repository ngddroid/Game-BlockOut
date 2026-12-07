## Desktop GPU-time probe for the Journey tab parts.  -- (no args)
extends SceneTree

func _initialize() -> void:
	_run()


func _gpu(frames: int) -> float:
	var rid := root.get_viewport_rid()
	var v: Array[float] = []
	for i in frames:
		await process_frame
		v.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
	v.sort()
	return v[v.size() / 2]


func _run() -> void:
	await process_frame
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	root.get_node("/root/Router").goto("res://scenes/main/main.tscn", {"tab": "journey"})
	for i in 120:
		await process_frame
	var j: Node = current_scene.get_tab("journey")
	var base := await _gpu(60)
	print("GPU base %.3f ms" % base)
	var groups := {"path": [j._path], "level_nodes": [], "bg": []}
	for n in j._active.values():
		groups["level_nodes"].append(n)
	for c in current_scene.get_children():
		if c is TextureRect and c.get("mat") != null:
			groups["bg"].append(c)
	for g in groups:
		for n in groups[g]:
			n.visible = false
		var t := await _gpu(60)
		for n in groups[g]:
			n.visible = true
		print("GPU without %-12s %.3f ms  (saves %.3f)" % [g, t, base - t])
	quit()
