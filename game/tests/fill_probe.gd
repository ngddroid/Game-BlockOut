## Lists visible shader-drawn canvas items on a screen with their on-screen area (overdraw / GPU cost hint).
##   Godot --path game -s res://tests/fill_probe.gd -- res://scenes/main/main.tscn home
extends SceneTree

func _initialize() -> void:
	_run()


func _walk(n: Node, out: Array) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is CanvasItem and (n as CanvasItem).material is ShaderMaterial:
		var ci := n as CanvasItem
		var r := Rect2()
		if ci is Control:
			r = (ci as Control).get_global_rect()
		else:
			r = Rect2(ci.get_global_transform().origin, Vector2(200, 200))
		var sh: Shader = (ci.material as ShaderMaterial).shader
		var name := sh.resource_path.get_file() if sh and sh.resource_path != "" else "inline"
		out.append([r.size.x * r.size.y, name, str(ci.get_path()).right(70), ci.get_script().resource_path.get_file() if ci.get_script() else ci.get_class()])
	for c in n.get_children():
		_walk(c, out)


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	root.get_node("/root/Router").goto(a[0], {"tab": a[1] if a.size() > 1 else "home"})
	for i in 120:
		await process_frame
	var vs := root.get_visible_rect().size
	var out: Array = []
	_walk(root, out)
	out.sort_custom(func(x, y): return x[0] > y[0])
	var by := {}
	var tot := 0.0
	for o in out:
		by[o[1]] = by.get(o[1], 0.0) + o[0]
		tot += o[0]
	print("FILL screen=%s items=%d total=%.2f screens" % [vs, out.size(), tot / (vs.x * vs.y)])
	for k in by:
		print("FILL   %-22s %.2f screens" % [k, by[k] / (vs.x * vs.y)])
	for o in out.slice(0, 14):
		print("FILL  %.2f  %s  %s  %s" % [o[0] / (vs.x * vs.y), o[1], o[3], o[2]])
	quit()
