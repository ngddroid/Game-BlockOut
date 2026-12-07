## Release-mode UI check: run with CG_NO_ADS=1 so Ads.available() is false like a release build.
##   CG_NO_ADS=1 Godot --path game -s res://tests/release_ui_test.gd -- <screenshot_dir>
extends SceneTree

var out_dir := "user://rel"
var step := 0
var fails: Array[String] = []


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		out_dir = a[0]
	_run()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	step += 1
	root.get_texture().get_image().save_png("%s/%02d_%s.png" % [out_dir, step, name])


func _texts(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Control and (c as Control).is_visible_in_tree():
			if c.get("icon_name") != null and c.has_signal("pressed"):
				out.append("%s[%s]" % [c.get("text"), c.get("icon_name")])
		_texts(c, out)


func _ad_buttons() -> Array:
	var all: Array = []
	_texts(root, all)
	return all.filter(func(t): return str(t).contains("[ad]") or str(t).to_lower().contains("watch"))


func _check(where: String) -> void:
	var ads := _ad_buttons()
	if ads.is_empty():
		print("REL ok: no ad buttons on ", where)
	else:
		fails.append("%s shows ad buttons %s" % [where, ads])
		print("REL FAIL: ", fails.back())


func _run() -> void:
	await process_frame
	var save := root.get_node("/root/Save")
	var router := root.get_node("/root/Router")
	var ads := root.get_node("/root/Ads")
	print("REL ads available = ", ads.available())
	router.goto("res://scenes/main/main.tscn", {"tab": "journey"})
	await _wait(1.6)
	var journey: Node = current_scene.get_tab("journey")
	journey._on_level_tap(save.unlocked() + 3)
	await _wait(0.6)
	await _shot("journey_locked_tap")
	_check("journey locked tap")
	print("REL locked level still locked: ", not save.is_unlocked(save.unlocked() + 3))
	for tab in ["shop", "rewards"]:
		current_scene.switch_tab(tab)
		await _wait(1.0)
		await _shot(tab)
		_check(tab)
	# game: fail popup + win popup
	router.goto("res://scenes/game/game.tscn", {"level": 1})
	await _wait(1.6)
	var g: Node = current_scene
	if g.has_method("_fail"):
		g.call("_fail", "time")
	elif g.has_method("fail"):
		g.call("fail", "time")
	await _wait(1.4)
	await _shot("fail_popup")
	_check("fail popup")
	print("REL RESULT: ", "PASS" if fails.is_empty() else "FAIL")
	quit()
