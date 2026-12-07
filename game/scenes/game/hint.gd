## Hint search: stored-solution prefix match, then "something can leave now", then a short look-ahead.
class_name HintSolver
extends RefCounted

var level: Dictionary
var prefix_sigs: Dictionary = {}   # signature -> index of the next solution move


func _init(lv: Dictionary) -> void:
	level = lv
	var m := BoardModel.new(lv)
	var sol: Array = lv.get("sol", [])
	for i in sol.size():
		var sig := m.signature()
		if not prefix_sigs.has(sig):
			prefix_sigs[sig] = i
		if not m.apply_move(sol[i]):
			break


func _move_to_hint(m: BoardModel, mv: Array) -> Dictionary:
	var k := int(mv[0])
	if int(mv[1]) < 0:
		var e := m.find_exit(k, int(mv[2]))
		if e.is_empty():
			return {}
		return {"type": "exit", "k": k, "portal": int(e["portal"]), "anchor": int(e["anchor"])}
	return {"type": "move", "k": k, "anchor": int(mv[2]) * m.W + int(mv[1])}


## Returns {} when nothing useful was found.
func find(m: BoardModel, budget_ms: int = 160) -> Dictionary:
	var sol: Array = level.get("sol", [])
	var sig := m.signature()
	if prefix_sigs.has(sig):
		var h := _move_to_hint(m, sol[prefix_sigs[sig]])
		if not h.is_empty():
			return h
	# something can leave right now (prefer the closest to its gate)
	for k in m.cubies.size():
		if m.alive[k] and m.movable(k):
			var e := m.find_exit(k)
			if not e.is_empty():
				return {"type": "exit", "k": k, "portal": int(e["portal"]), "anchor": int(e["anchor"])}
	# one relocation that lets any Cubie leave
	var t0 := Time.get_ticks_msec()
	var snap := m.snapshot()
	for k in m.cubies.size():
		if not m.alive[k] or not m.movable(k):
			continue
		var r := m.reachable(k)
		for a in r.keys():
			if a == snap["pos"][k]:
				continue
			m.relocate(k, a)
			var ok := false
			if not m.failed:
				for j in m.cubies.size():
					if m.alive[j] and not m.find_exit(j).is_empty():
						ok = true
						break
			m.restore(snap)
			if ok:
				return {"type": "move", "k": k, "anchor": int(a)}
			if Time.get_ticks_msec() - t0 > budget_ms:
				return {}
	return {}
