## Headless check: every level in the pack decodes and its stored solution wins under BoardModel rules.
## Run: godot --headless --path game -s res://tests/replay_all_levels.gd
extends SceneTree


func _init() -> void:
	await process_frame
	var levels = root.get_node("/root/Levels")
	var total: int = levels.count()
	var ok := 0
	var bad := []
	var t0 := Time.get_ticks_msec()
	for n in range(1, total + 1):
		var d: Dictionary = levels.get_level(n)
		if d.is_empty():
			bad.append([n, "missing"])
			continue
		var m := BoardModel.new(d)
		var good := true
		var why := ""
		for mv in d["sol"]:
			if not m.apply_move(mv):
				good = false
				why = "illegal move %s" % [mv]
				break
			if m.failed:
				good = false
				why = "bomb exploded"
				break
		if good and not m.is_won():
			good = false
			why = "not won"
		if good and n > 10 and int(d.get("time", 0)) < 30:
			good = false
			why = "timer"
		if good:
			ok += 1
		else:
			bad.append([n, why])
	var daily: int = levels.daily_count()
	var dok := 0
	for i in daily:
		var d: Dictionary = levels.get_daily(i)
		var m := BoardModel.new(d)
		var good := true
		for mv in d["sol"]:
			if not m.apply_move(mv) or m.failed:
				good = false
				break
		if good and m.is_won():
			dok += 1
	print("REPLAY: %d/%d levels OK, daily %d/%d OK, %d ms" % [ok, total, dok, daily, Time.get_ticks_msec() - t0])
	for b in bad.slice(0, 20):
		print("  FAIL level %d: %s" % b)
	quit(0 if bad.is_empty() and total > 0 else 1)
