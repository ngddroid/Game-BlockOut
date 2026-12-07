## Pure puzzle rules for Cubie Gates. Twin of tools/levelgen/rules.py - keep them identical.
## No nodes, no drawing: the view layer (scenes/game/board.gd) drives this model.
class_name BoardModel
extends RefCounted

const DIRS: Array[Vector2i] = [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
const SIDE_TOP := 0
const SIDE_RIGHT := 1
const SIDE_BOTTOM := 2
const SIDE_LEFT := 3

static var SHAPES: Array = []  # Array of Array[Vector2i]
static var SHAPE_SIZE: Array[Vector2i] = []

var data: Dictionary
var W: int
var H: int
var grid: PackedByteArray  # 1 floor, 0 void, 2 wall
var portals: Array = []
var cubies: Array = []     # static definitions (Dictionary)
var pad_color: Dictionary = {}  # cell index -> colour

# dynamic state
var pos: PackedInt32Array = PackedInt32Array()      # anchor cell index
var alive: Array[bool] = []
var color: PackedInt32Array = PackedInt32Array()
var ice: PackedInt32Array = PackedInt32Array()
var keys: Dictionary = {}
var exits: int = 0
var moves: int = 0
var failed: bool = false
var bomb_bonus: int = 0    # extra moves bought for fizz bombs (continue offer)
var occ: PackedInt32Array = PackedInt32Array()      # -1 empty, else cubie index


static func load_shapes(json_text: String) -> void:
	var arr: Array = JSON.parse_string(json_text)
	SHAPES.clear()
	SHAPE_SIZE.clear()
	for s in arr:
		var cells: Array[Vector2i] = []
		var mx := 0
		var my := 0
		for c in s:
			var v := Vector2i(int(c[0]), int(c[1]))
			cells.append(v)
			mx = maxi(mx, v.x)
			my = maxi(my, v.y)
		SHAPES.append(cells)
		SHAPE_SIZE.append(Vector2i(mx + 1, my + 1))


static func ensure_shapes() -> void:
	if SHAPES.is_empty():
		load_shapes(FileAccess.get_file_as_string("res://assets/levels/shapes.json"))


func _init(level: Dictionary = {}) -> void:
	if not level.is_empty():
		setup(level)


func setup(level: Dictionary) -> void:
	ensure_shapes()
	data = level
	W = int(level["w"])
	H = int(level["h"])
	var g: String = level["grid"]
	grid = PackedByteArray()
	grid.resize(W * H)
	for i in W * H:
		var ch := g[i]
		grid[i] = 1 if ch == "." else (2 if ch == "#" else 0)
	portals = level.get("portals", [])
	cubies = level.get("cubies", [])
	pad_color.clear()
	for p in level.get("pads", []):
		pad_color[int(p["y"]) * W + int(p["x"])] = int(p["c"])
	reset()


func reset() -> void:
	var n := cubies.size()
	pos.resize(n)
	color.resize(n)
	ice.resize(n)
	alive.resize(n)
	occ.resize(W * H)
	occ.fill(-1)
	keys.clear()
	exits = 0
	moves = 0
	failed = false
	bomb_bonus = 0
	for k in n:
		var c: Dictionary = cubies[k]
		pos[k] = int(c["y"]) * W + int(c["x"])
		color[k] = int(c["c"])
		ice[k] = int(c.get("i", 0))
		alive[k] = true
		for cell in cells_at(k, pos[k]):
			occ[cell] = k


# ---------------------------------------------------------------- geometry

func shape_of(k: int) -> int:
	return int(cubies[k]["s"])


func shape_cells(k: int) -> Array:
	return SHAPES[shape_of(k)]


func shape_size(k: int) -> Vector2i:
	return SHAPE_SIZE[shape_of(k)]


func rail(k: int) -> int:
	return int(cubies[k].get("r", 0))


func lock_id(k: int) -> int:
	return int(cubies[k].get("l", -1))


func key_id(k: int) -> int:
	return int(cubies[k].get("k", -1))


func bomb(k: int) -> int:
	return int(cubies[k].get("b", 0))


func bomb_left(k: int) -> int:
	return bomb(k) + bomb_bonus - moves


func cell_xy(i: int) -> Vector2i:
	return Vector2i(i % W, i / W)


## Cell indices covered by cubie k when its anchor is at `anchor` (empty if off-board).
func cells_at(k: int, anchor: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var ax := anchor % W
	var ay := anchor / W
	var sz := shape_size(k)
	if ax < 0 or ay < 0 or ax + sz.x > W or ay + sz.y > H:
		return out
	for c in shape_cells(k):
		out.append((ay + c.y) * W + ax + c.x)
	return out


func fits(k: int, anchor: int) -> bool:
	var ax := anchor % W
	var ay := anchor / W
	var sz := shape_size(k)
	if anchor < 0 or ax + sz.x > W or ay + sz.y > H:
		return false
	for c in shape_cells(k):
		var i: int = (ay + c.y) * W + ax + c.x
		if grid[i] != 1:
			return false
		var o := occ[i]
		if o != -1 and o != k:
			return false
	return true


func movable(k: int) -> bool:
	if not alive[k] or ice[k] > 0:
		return false
	var lk := lock_id(k)
	if lk >= 0 and not keys.has(lk):
		return false
	return true


func portal_open(pi: int) -> bool:
	return exits >= int(portals[pi].get("sh", 0))


## A portal is active while any cubie (or paint pad) can still need it.
func portal_active(pi: int) -> bool:
	var c := int(portals[pi]["c"])
	for k in cubies.size():
		if alive[k] and color[k] == c:
			return true
	for v in pad_color.values():
		if int(v) == c:
			return true
	return false


func neighbours(anchor: int, k: int) -> Array:
	var out := []
	var x := anchor % W
	var y := anchor / W
	var r := rail(k)
	if r != 2:
		if x + 1 < W:
			out.append(anchor + 1)
		if x > 0:
			out.append(anchor - 1)
	if r != 1:
		if y + 1 < H:
			out.append(anchor + W)
		if y > 0:
			out.append(anchor - W)
	return out


## BFS over anchors reachable by cubie k. Returns {anchor: parent_anchor}.
func reachable(k: int, target: int = -1) -> Dictionary:
	var seen := {pos[k]: -1}
	if pos[k] == target:
		return seen
	var q: Array = [pos[k]]
	var qi := 0
	while qi < q.size():
		var cur: int = q[qi]
		qi += 1
		for nxt in neighbours(cur, k):
			if seen.has(nxt) or not fits(k, nxt):
				continue
			seen[nxt] = cur
			if nxt == target:
				return seen
			q.append(nxt)
	return seen


func path_to(k: int, target: int) -> PackedInt32Array:
	var r := reachable(k, target)
	var out := PackedInt32Array()
	if not r.has(target):
		return out
	var cur := target
	while cur != -1:
		out.insert(0, cur)
		cur = r[cur]
	return out


## Can cubie k (if it stood at `anchor`) slide straight out through portal pi?
func exit_ok_at(k: int, anchor: int, pi: int) -> bool:
	var p: Dictionary = portals[pi]
	if int(p["c"]) != color[k] or not portal_open(pi):
		return false
	var side := int(p["side"])
	var r := rail(k)
	if r == 1 and (side == SIDE_TOP or side == SIDE_BOTTOM):
		return false
	if r == 2 and (side == SIDE_LEFT or side == SIDE_RIGHT):
		return false
	var ax := anchor % W
	var ay := anchor / W
	var sz := shape_size(k)
	var lo: int
	var hi: int
	if side == SIDE_TOP or side == SIDE_BOTTOM:
		lo = ax
		hi = ax + sz.x - 1
	else:
		lo = ay
		hi = ay + sz.y - 1
	var o := int(p["o"])
	if lo < o or hi > o + int(p["len"]) - 1:
		return false
	var d: Vector2i = DIRS[side]
	for c in shape_cells(k):
		var px: int = ax + c.x + d.x
		var py: int = ay + c.y + d.y
		while px >= 0 and px < W and py >= 0 and py < H:
			var i := py * W + px
			if grid[i] != 1:
				return false
			var oc := occ[i]
			if oc != -1 and oc != k:
				return false
			px += d.x
			py += d.y
	return true


## {"portal": pi, "anchor": a} if cubie k can leave in one gesture, else {}.
func find_exit(k: int, only_portal: int = -1) -> Dictionary:
	if not movable(k):
		return {}
	var cand: Array = []
	for pi in portals.size():
		if only_portal >= 0 and pi != only_portal:
			continue
		if int(portals[pi]["c"]) == color[k] and portal_open(pi):
			cand.append(pi)
	if cand.is_empty():
		return {}
	var r := reachable(k)
	# prefer the closest exit position (BFS order is preserved by Dictionary insertion order)
	for a in r.keys():
		for pi in cand:
			if exit_ok_at(k, a, pi):
				return {"portal": pi, "anchor": a}
	return {}


## Portal reachable from the cubie's *current* anchor by pushing towards `side`.
func exit_portal_here(k: int, side: int) -> int:
	if not movable(k):
		return -1
	for pi in portals.size():
		if int(portals[pi]["side"]) == side and exit_ok_at(k, pos[k], pi):
			return pi
	return -1


# ---------------------------------------------------------------- mutation

## Live single-cell step while dragging (no move counted). Returns true if it moved.
func try_step(k: int, side: int) -> bool:
	if not movable(k):
		return false
	var r := rail(k)
	if r == 1 and (side == SIDE_TOP or side == SIDE_BOTTOM):
		return false
	if r == 2 and (side == SIDE_LEFT or side == SIDE_RIGHT):
		return false
	var d: Vector2i = DIRS[side]
	var x := pos[k] % W + d.x
	var y := pos[k] / W + d.y
	if x < 0 or y < 0 or x >= W or y >= H:
		return false
	var nxt := y * W + x
	if not fits(k, nxt):
		return false
	_place(k, nxt)
	return true


func _place(k: int, anchor: int) -> void:
	for cell in cells_at(k, pos[k]):
		if occ[cell] == k:
			occ[cell] = -1
	pos[k] = anchor
	for cell in cells_at(k, anchor):
		occ[cell] = k


## Finish a drag gesture. Counts a move if the anchor changed and applies paint pads.
## Returns {"moved": bool, "painted": colour or -1}
func end_gesture(k: int, start_anchor: int) -> Dictionary:
	var res := {"moved": false, "painted": -1}
	if pos[k] == start_anchor:
		return res
	res["moved"] = true
	var p := _pad_under(k)
	if p >= 0 and p != color[k]:
		color[k] = p
		res["painted"] = p
	_after_move()
	return res


func _pad_under(k: int) -> int:
	if pad_color.is_empty():
		return -1
	var best := -1
	var best_cell := 1 << 30
	for cell in cells_at(k, pos[k]):
		if pad_color.has(cell) and cell < best_cell:
			best_cell = cell
			best = int(pad_color[cell])
	return best


## Relocate in one go (solver / replay). Returns false if illegal.
func relocate(k: int, anchor: int) -> bool:
	if not movable(k) or anchor == pos[k]:
		return false
	var r := reachable(k, anchor)
	if not r.has(anchor):
		return false
	var start := pos[k]
	_place(k, anchor)
	end_gesture(k, start)
	return true


## Remove cubie k through portal pi. Returns event info for the view.
func do_exit(k: int, pi: int) -> Dictionary:
	var ev := _remove(k)
	_after_move()
	return ev


## Booster removal (hammer / magnet): same side effects as an exit, but no move is counted.
func force_remove(k: int) -> Dictionary:
	if k < 0 or k >= cubies.size() or not alive[k]:
		return {}
	return _remove(k)


func _remove(k: int) -> Dictionary:
	var ev := {"thawed": [], "unlocked": [], "opened": [], "closed": []}
	var was_open := []
	for i in portals.size():
		was_open.append(portal_open(i))
	var was_active := []
	for i in portals.size():
		was_active.append(portal_active(i))
	for cell in cells_at(k, pos[k]):
		if occ[cell] == k:
			occ[cell] = -1
	alive[k] = false
	exits += 1
	var kid := key_id(k)
	if kid >= 0:
		keys[kid] = true
		for j in cubies.size():
			if alive[j] and lock_id(j) == kid:
				ev["unlocked"].append(j)
	for j in cubies.size():
		if alive[j] and ice[j] > 0:
			ice[j] -= 1
			if ice[j] == 0:
				ev["thawed"].append(j)
	for i in portals.size():
		if not was_open[i] and portal_open(i):
			ev["opened"].append(i)
		if was_active[i] and not portal_active(i):
			ev["closed"].append(i)
	return ev


func _after_move() -> void:
	moves += 1
	for k in cubies.size():
		var b := bomb(k)
		if b > 0 and alive[k] and moves >= b + bomb_bonus:
			failed = true


func apply_move(mv: Array) -> bool:
	var k := int(mv[0])
	if k < 0 or k >= cubies.size() or not alive[k]:
		return false
	if int(mv[1]) < 0:
		var e := find_exit(k, int(mv[2]))
		if e.is_empty():
			return false
		do_exit(k, int(mv[2]))
		return true
	return relocate(k, int(mv[2]) * W + int(mv[1]))


func is_won() -> bool:
	for a in alive:
		if a:
			return false
	return true


func alive_count() -> int:
	var n := 0
	for a in alive:
		if a:
			n += 1
	return n


# ---------------------------------------------------------------- snapshots (hint search)

func snapshot() -> Dictionary:
	return {"pos": pos.duplicate(), "alive": alive.duplicate(), "color": color.duplicate(),
		"ice": ice.duplicate(), "keys": keys.duplicate(), "exits": exits, "moves": moves,
		"failed": failed, "occ": occ.duplicate(), "bomb_bonus": bomb_bonus}


func restore(s: Dictionary) -> void:
	pos = s["pos"].duplicate()
	alive = s["alive"].duplicate()
	color = s["color"].duplicate()
	ice = s["ice"].duplicate()
	keys = s["keys"].duplicate()
	exits = s["exits"]
	moves = s["moves"]
	failed = s["failed"]
	occ = s["occ"].duplicate()
	bomb_bonus = int(s.get("bomb_bonus", 0))


func signature() -> String:
	var parts := PackedStringArray()
	for k in cubies.size():
		parts.append(str(pos[k]) if alive[k] else "x")
		parts.append(str(color[k]))
	return ",".join(parts)
