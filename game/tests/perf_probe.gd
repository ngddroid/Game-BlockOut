## Finds which processing nodes cost the most CPU on a scene.
##   Godot --path game -s res://tests/perf_probe.gd -- res://scenes/main/main.tscn [tab]
extends SceneTree

func _initialize() -> void:
	_run()


func _avg_proc(frames: int) -> float:
	var v: Array[float] = []
	for i in frames:
		await process_frame
		v.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	v.sort()
	return v[v.size() / 2]


func _collect(n: Node, out: Array) -> void:
	if n.is_processing() or n.is_physics_processing():
		out.append(n)
	for c in n.get_children():
		_collect(c, out)


func _run() -> void:
	await process_frame
	var a := OS.get_cmdline_user_args()
	var router := root.get_node("/root/Router")
	router.goto(a[0], {"tab": a[1] if a.size() > 1 else "home"})
	for i in 300:
		await process_frame
	var base := await _avg_proc(60)
	print("PROBE base proc_ms=%.2f fps=%d" % [base, Engine.get_frames_per_second()])
	var nodes: Array = []
	_collect(root, nodes)
	print("PROBE processing nodes: ", nodes.size())
	var rows := []
	for n in nodes:
		if not is_instance_valid(n):
			continue
		var p: bool = n.is_processing()
		n.set_process(false)
		var t := await _avg_proc(30)
		n.set_process(p)
		rows.append([base - t, str(n.get_path()), n.get_script().resource_path.get_file() if n.get_script() else n.get_class()])
	rows.sort_custom(func(x, y): return x[0] > y[0])
	for r in rows.slice(0, 12):
		print("PROBE  -%.2f ms  %s  (%s)" % r)
	quit()
