## Prints draw calls / primitives / canvas items for a screen.  -- <scene> [tab] [level]
extends SceneTree

func _initialize() -> void:
	_run()


func _count(n: Node, d: Dictionary) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is CanvasItem:
		var k: String = n.get_script().resource_path.get_file() if n.get_script() else n.get_class()
		d[k] = d.get(k, 0) + 1
	for c in n.get_children():
		_count(c, d)


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var p := {"tab": a[1] if a.size() > 1 else "home"}
	if a.size() > 2:
		p["level"] = int(a[2])
	root.get_node("/root/Router").goto(a[0], p)
	for i in 150:
		await process_frame
	print("DRAW calls=%d prims=%d objs=%d" % [Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	var d := {}
	_count(root, d)
	var ks := d.keys()
	ks.sort_custom(func(x, y): return d[x] > d[y])
	for k in ks.slice(0, 12):
		print("DRAW   %4d  %s" % [d[k], k])
	quit()
