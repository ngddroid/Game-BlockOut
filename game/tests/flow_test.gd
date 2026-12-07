## End-to-end UI flow test (desktop, windowed). Drives the real screens by pressing GameButtons.
## Run on a FRESH save (the caller backs up / removes user://save.json):
##   CG_AUTOPLAY=0.25 Godot --path game -s res://tests/flow_test.gd -- <screenshot_dir>
## Prints FLOW: lines and a final FLOW RESULT: PASS/FAIL.
extends SceneTree

var out_dir := "user://flow"
var fails: Array[String] = []
var step := 0


func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a.size() > 0:
		out_dir = a[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _node(path: String) -> Node:
	return root.get_node_or_null(path)


func _scene_path() -> String:
	return current_scene.scene_file_path if current_scene else ""


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _wait_scene(sub: String, timeout: float = 12.0) -> bool:
	var t := 0.0
	while t < timeout:
		if _scene_path().contains(sub):
			await _wait(0.8)   # let the iris open and widgets pop in
			return true
		await _wait(0.1)
		t += 0.1
	_fail("scene '%s' never appeared (now: %s)" % [sub, _scene_path()])
	return false


func _buttons(n: Node, out: Array) -> void:
	for c in n.get_children():
		if c is Control and c.get("icon_name") != null and c.has_signal("pressed") and (c as Control).is_visible_in_tree():
			out.append(c)
		_buttons(c, out)


func _find_btn(text: String) -> Control:
	var all: Array = []
	_buttons(root, all)
	for b in all:
		if str(b.get("text")).strip_edges().to_lower() == text.to_lower():
			return b
	return null


func _press(text: String, timeout: float = 8.0) -> bool:
	var t := 0.0
	while t < timeout:
		var b := _find_btn(text)
		if b:
			b.emit_signal("pressed")
			await _wait(0.5)
			return true
		await _wait(0.1)
		t += 0.1
	var names: Array = []
	var all: Array = []
	_buttons(root, all)
	for b in all:
		names.append(str(b.get("text")))
	_fail("button '%s' not found; visible buttons: %s" % [text, names])
	return false


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := root.get_texture().get_image()
	step += 1
	img.save_png("%s/%02d_%s.png" % [out_dir, step, name])


func _fail(msg: String) -> void:
	fails.append(msg)
	print("FLOW FAIL: ", msg)


func _ok(cond: bool, msg: String) -> void:
	if cond:
		print("FLOW ok: ", msg)
	else:
		_fail(msg)


func _run() -> void:
	await process_frame
	var save := _node("/root/Save")
	var router := _node("/root/Router")
	_ok(save.unlocked() == 1, "fresh save starts with only level 1 unlocked (got %d)" % save.unlocked())
	_ok(not save.is_unlocked(2), "level 2 locked on fresh save")

	# 1) splash -> onboarding (no skip button)
	change_scene_to_file("res://scenes/boot/splash.tscn")
	await _wait(0.6)
	await _shot("splash")
	if await _wait_scene("onboarding"):
		_ok(_find_btn("Skip") == null, "onboarding has no Skip button")
		var pages := 0
		while _find_btn("Let's Play!") == null and pages < 8:
			await _shot("onboarding_%d" % pages)
			if not await _press("Next"):
				break
			await _wait(0.4)
			pages += 1
		await _shot("onboarding_last")
		_ok(pages >= 2, "onboarding has %d+ pages" % (pages + 1))
		await _press("Let's Play!")

	# 2) onboarding -> level 1 (autoplayed via CG_AUTOPLAY) -> win popup
	if await _wait_scene("scenes/game/game"):
		await _wait(1.0)
		await _shot("level1")
		var t := 0.0
		while _find_btn("Next") == null and t < 45.0:
			await _wait(0.25)
			t += 0.25
		await _wait(2.0)
		await _shot("level1_win")
		_ok(_find_btn("Next") != null, "level 1 win popup shows Next")
		_ok(save.unlocked() == 2, "winning level 1 unlocks level 2 (unlocked=%d)" % save.unlocked())
		_ok(save.stars_for(1) > 0, "level 1 stars recorded (%d)" % save.stars_for(1))
		await _press("Next")
		if await _wait_scene("scenes/game/game"):
			await _wait(1.2)
			await _shot("level2")
			_ok(current_scene.get("n") == 2, "Next opened level 2")

	# 3) journey: locked level -> Watch Ad (debug) -> unlocked
	router.goto("res://scenes/main/main.tscn", {"tab": "journey"})
	if await _wait_scene("scenes/main/main"):
		await _wait(1.0)
		await _shot("journey")
		var journey: Node = current_scene.get_tab("journey")
		_ok(journey != null, "journey tab available")
		if journey:
			_ok(not save.is_unlocked(7), "level 7 locked before ad")
			journey._on_level_tap(7)
			await _wait(0.8)
			await _shot("journey_locked_popup")
			if await _press("Watch Ad"):
				await _wait(0.6)
				await _shot("test_ad")
				await _wait(3.0)   # the TEST AD bar must finish before Collect enables
				await _press("Collect", 6.0)
				await _wait(1.0)
				await _shot("journey_unlocked")
				_ok(save.is_unlocked(7), "watching the debug ad unlocks level 7")
				_ok(not save.is_unlocked(6), "level 6 stays locked (single unlock)")
				await _press("Later")
		# Home tab
		current_scene.switch_tab("home")
		await _wait(1.0)
		await _shot("home")

	# 4) settings -> terms / privacy (custom HTML) -> back
	router.goto("res://scenes/settings/settings.tscn")
	if await _wait_scene("settings"):
		await _shot("settings")
		current_scene._open_legal("terms")
		if await _wait_scene("legal"):
			await _wait(1.0)
			await _shot("terms")
			router.back()
			if await _wait_scene("settings"):
				_ok(true, "back from terms returns to settings")
		if current_scene.has_method("_open_legal"):
			current_scene._open_legal("privacy")
		if await _wait_scene("legal"):
			await _wait(1.0)
			await _shot("privacy")

	print("FLOW RESULT: ", "PASS" if fails.is_empty() else "FAIL (%d)" % fails.size())
	for f in fails:
		print("  - ", f)
	quit(0 if fails.is_empty() else 1)
