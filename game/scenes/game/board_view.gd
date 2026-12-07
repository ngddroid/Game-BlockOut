## Interactive board: draws tray, portals, paint pads, walls and Cubies; turns drags into BoardModel moves.
class_name BoardView
extends Control

signal first_touch
signal exited(k: int, pi: int, ev: Dictionary)
signal gesture_done(k: int, res: Dictionary)
signal blocked(k: int, reason: String)
signal target_picked(k: int)
signal removed(k: int, ev: Dictionary)

const TRAY_SHADER := preload("res://assets/shaders/tray.gdshader")
const PORTAL_SHADER := preload("res://assets/shaders/portal.gdshader")
const TRAY_PAD := 1.0   # draw-rect margin; must cover frame (0.32) + shadow spread/offset (~0.6)
const PORTAL_DEPTH := 0.55

var model: BoardModel
var level: Dictionary = {}
var cs := 100.0
var input_enabled := true
var mode := "play"          # play | target
var colorblind := false

var root: Node2D
var tray: TrayDraw
var pads: PadsDraw
var portal_layer: Node2D
var hint_layer: Node2D
var cubie_layer: Node2D
var fx: GameFX
var nodes: Dictionary = {}     # k -> CubieNode
var portal_nodes: Array = []
var wall_nodes: Array = []

var _touched := false
var _drag_k := -1
var _drag_start := -1
var _grab := Vector2.ZERO
var _drag_moved := false
var _press_px := Vector2.ZERO
var _last_px := Vector2.ZERO
var _last_t := 0
var _vel := Vector2.ZERO
var _hint_nodes: Array = []
var _hand: Node2D
var _target_glow: Array = []
var _base_pos := Vector2.ZERO
var intro_off := Vector2.ZERO:
	set(v):
		intro_off = v
		if root:
			root.position = _base_pos + v


class TrayDraw extends Node2D:
	var rect := Rect2()
	func _draw() -> void:
		draw_rect(rect, Color.WHITE)


class PadsDraw extends Node2D:
	var view: BoardView
	func _draw() -> void:
		if view:
			view.draw_pads(self)


class PortalDraw extends Node2D:
	var mat: ShaderMaterial
	var rect := Rect2()
	var pi := 0
	var side := 0
	var label: Label
	func _draw() -> void:
		draw_rect(rect, Color.WHITE)


class ArrowDraw extends Node2D:
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	var col := Color.WHITE
	var w := 20.0
	var t := 0.0
	func _process(delta: float) -> void:
		t += delta
		queue_redraw()
	func _draw() -> void:
		var d := b - a
		var L := d.length()
		if L < 1.0:
			return
		var u := d / L
		var n := Vector2(-u.y, u.x)
		var pulse := 0.5 + 0.5 * sin(t * 6.0)
		var dash := w * 1.6
		var off := fmod(t * w * 4.0, dash * 2.0)
		var s := -dash * 2.0 + off
		while s < L - w * 2.2:
			var s0 := maxf(0.0, s)
			var s1 := minf(L - w * 2.2, s + dash)
			if s1 > s0:
				draw_line(a + u * s0, a + u * s1, UIK.INK, w + 8.0)
				draw_line(a + u * s0, a + u * s1, col, w)
			s += dash * 2.0
		var tip := b
		var base := b - u * w * 2.6
		var pts := PackedVector2Array([tip, base + n * w * 1.5, base - n * w * 1.5])
		var ol := pts.duplicate()
		ol.append(tip)
		draw_polyline(ol, UIK.INK, 8.0, true)
		draw_colored_polygon(pts, col.lerp(Color.WHITE, pulse * 0.4))


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false


func _ready() -> void:
	resized.connect(_layout)


# ---------------------------------------------------------------- build

func setup(lv: Dictionary) -> void:
	level = lv
	model = BoardModel.new(lv)
	colorblind = bool(Save.setting("colorblind"))
	for c in get_children():
		c.queue_free()
	nodes.clear()
	portal_nodes.clear()
	wall_nodes.clear()
	_hint_nodes.clear()
	_drag_k = -1
	_touched = false
	mode = "play"
	root = Node2D.new()
	add_child(root)
	tray = TrayDraw.new()
	var tm := ShaderMaterial.new()
	tm.shader = TRAY_SHADER
	tray.material = tm
	var img := Image.create(model.W, model.H, false, Image.FORMAT_L8)
	for i in model.W * model.H:
		img.set_pixel(i % model.W, i / model.W, Color.WHITE if model.grid[i] != 0 else Color.BLACK)
	tm.set_shader_parameter("grid", ImageTexture.create_from_image(img))
	tm.set_shader_parameter("cells", Vector2(model.W, model.H))
	tm.set_shader_parameter("pad", TRAY_PAD)
	Skins.apply_tray(tm)
	root.add_child(tray)
	pads = PadsDraw.new()
	pads.view = self
	root.add_child(pads)
	portal_layer = Node2D.new()
	root.add_child(portal_layer)
	for pi in model.portals.size():
		var p: Dictionary = model.portals[pi]
		var pd := PortalDraw.new()
		pd.pi = pi
		pd.side = int(p["side"])
		pd.mat = ShaderMaterial.new()
		pd.mat.shader = PORTAL_SHADER
		pd.material = pd.mat
		var pal := Skins.palette(int(p["c"]))
		pd.mat.set_shader_parameter("color", pal[0])
		pd.mat.set_shader_parameter("light", pal[1])
		pd.mat.set_shader_parameter("dark", pal[2])
		pd.mat.set_shader_parameter("length_cells", float(p["len"]))
		pd.mat.set_shader_parameter("depth", PORTAL_DEPTH)
		pd.mat.set_shader_parameter("outline_color", UIK.INK)
		pd.mat.set_shader_parameter("open", 1.0 if model.portal_open(pi) else 0.0)
		pd.mat.set_shader_parameter("shutter", 0.0 if model.portal_open(pi) else 1.0)
		pd.mat.set_shader_parameter("active", 1.0 if model.portal_active(pi) else 0.0)
		portal_layer.add_child(pd)
		portal_nodes.append(pd)
		if int(p.get("sh", 0)) > 0:
			var l := UIK.label(str(int(p["sh"])), 40)
			# round badge sitting on the shuttered gate: "opens after N exits"
			var sb := StyleBoxFlat.new()
			sb.bg_color = Color(0.2, 0.14, 0.42)
			sb.border_color = Color(1, 1, 1, 0.9)
			sb.set_border_width_all(4)
			sb.set_corner_radius_all(999)
			sb.anti_aliasing = true
			l.add_theme_stylebox_override("normal", sb)
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			pd.label = l
			portal_layer.add_child(l)
	hint_layer = Node2D.new()
	root.add_child(hint_layer)
	cubie_layer = Node2D.new()
	root.add_child(cubie_layer)
	for i in model.W * model.H:
		if model.grid[i] == 2:
			var w := CubieNode.new()
			w.setup(-1, [Vector2i(0, 0)], cs, 8, true)
			cubie_layer.add_child(w)
			w.set_meta("cell", i)
			wall_nodes.append(w)
	for k in model.cubies.size():
		var n := CubieNode.new()
		n.setup(k, model.shape_cells(k), cs, model.color[k])
		n.set_param("rail", model.rail(k))
		cubie_layer.add_child(n)
		nodes[k] = n
	fx = GameFX.new()
	root.add_child(fx)
	_layout()
	_refresh_info()
	_intro_anim()


func _layout() -> void:
	if model == null or size.x < 10:
		return
	var W := float(model.W)
	var H := float(model.H)
	cs = minf(minf(size.x / (W + 1.7), size.y / (H + 1.7)), 178.0)
	_base_pos = ((size - Vector2(W, H) * cs) * 0.5).round()
	root.position = _base_pos + intro_off
	tray.rect = Rect2(-Vector2(TRAY_PAD, TRAY_PAD) * cs, Vector2(W + 2 * TRAY_PAD, H + 2 * TRAY_PAD) * cs)
	tray.queue_redraw()
	pads.queue_redraw()
	for pd in portal_nodes:
		_place_portal(pd)
	for w in wall_nodes:
		var i: int = w.get_meta("cell")
		w.relayout(cs)
		w.target = Vector2(i % model.W, i / model.W) * cs
		w.position = w.target
	for k in nodes:
		var n: CubieNode = nodes[k]
		n.relayout(cs)
		n.target = _anchor_px(model.pos[k])
		n.position = n.target
		n.lean = Vector2.ZERO


func _place_portal(pd: PortalDraw) -> void:
	var p: Dictionary = model.portals[pd.pi]
	var L := float(p["len"])
	var o := float(p["o"])
	var mid := o + L * 0.5
	var side := pd.side
	var edge: Vector2
	match side:
		0: edge = Vector2(mid, 0)
		1: edge = Vector2(model.W, mid)
		2: edge = Vector2(mid, model.H)
		_: edge = Vector2(0, mid)
	var out := Vector2(BoardModel.DIRS[side])
	pd.position = (edge + out * (PORTAL_DEPTH * 0.5 + 0.02)) * cs
	pd.rotation = [PI, -PI / 2, 0.0, PI / 2][side]
	pd.rect = Rect2(-Vector2(L + 0.5, PORTAL_DEPTH + 0.5) * 0.5 * cs, Vector2(L + 0.5, PORTAL_DEPTH + 0.5) * cs)
	pd.queue_redraw()
	if pd.label:
		var lp := pd.position
		pd.label.label_settings = UIK.settings(int(cs * 0.32), Color.WHITE)
		var d := maxf(cs * 0.5, pd.label.get_combined_minimum_size().y)
		pd.label.size = Vector2(d, d)
		pd.label.custom_minimum_size = Vector2(d, d)
		pd.label.pivot_offset = pd.label.size * 0.5
		pd.label.position = lp - pd.label.size * 0.5


func _intro_anim() -> void:
	root.modulate.a = 0.0
	intro_off = Vector2(0, -90)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(root, "modulate:a", 1.0, 0.25)
	tw.tween_property(self, "intro_off", Vector2.ZERO, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var c := Vector2(model.W, model.H) * 0.5
	for k in nodes:
		var n: CubieNode = nodes[k]
		var d := (Vector2(model.cell_xy(model.pos[k])) - c).length()
		n.appear(0.15 + d * 0.045)
	for w in wall_nodes:
		w.appear(0.1)


func _anchor_px(anchor: int) -> Vector2:
	return Vector2(anchor % model.W, anchor / model.W) * cs


func cell_center_px(cell: Vector2) -> Vector2:
	return (cell + Vector2(0.5, 0.5)) * cs


func portal_px(pi: int) -> Vector2:
	return portal_nodes[pi].position


func board_rect_global() -> Rect2:
	return Rect2(global_position + root.position, Vector2(model.W, model.H) * cs)


# ---------------------------------------------------------------- pads

func draw_pads(o: Node2D) -> void:
	var rng := RandomNumberGenerator.new()
	for cell in model.pad_color.keys():
		var c := int(model.pad_color[cell])
		var pal := Skins.palette(c)
		var ctr := cell_center_px(Vector2(int(cell) % model.W, int(cell) / model.W))
		rng.seed = int(cell) * 977 + 13
		var r := cs * 0.3
		o.draw_circle(ctr + Vector2(0, cs * 0.04), r * 1.12, Color(0, 0, 0, 0.25))
		for j in 7:
			var a := j * TAU / 7.0 + rng.randf() * 0.5
			var pp := ctr + Vector2(cos(a), sin(a)) * r * rng.randf_range(0.7, 1.05)
			o.draw_circle(pp, r * rng.randf_range(0.3, 0.45) + cs * 0.025, UIK.INK)
		o.draw_circle(ctr, r + cs * 0.025, UIK.INK)
		rng.seed = int(cell) * 977 + 13
		for j in 7:
			var a := j * TAU / 7.0 + rng.randf() * 0.5
			var pp := ctr + Vector2(cos(a), sin(a)) * r * rng.randf_range(0.7, 1.05)
			o.draw_circle(pp, r * rng.randf_range(0.3, 0.45), pal[0])
		o.draw_circle(ctr, r, pal[0])
		o.draw_circle(ctr + Vector2(-r * 0.3, -r * 0.3), r * 0.28, pal[1])
		for j in 3:
			var a := rng.randf() * TAU
			o.draw_circle(ctr + Vector2(cos(a), sin(a)) * r * 1.55, cs * 0.045, pal[0])


# ---------------------------------------------------------------- state -> visuals

func _refresh_info() -> void:
	for k in nodes:
		var n: CubieNode = nodes[k]
		var d := {"symbol": colorblind}
		d["ice"] = model.ice[k]
		var lk := model.lock_id(k)
		d["lock"] = lk >= 0 and not model.keys.has(lk)
		d["key"] = model.key_id(k)
		if model.bomb(k) > 0:
			var bl := model.bomb_left(k)
			d["bomb_left"] = bl
			n.set_alert(1.0 if bl <= 3 else 0.0)
			if bl <= 3:
				n.set_face(2)
		n.set_info(d)
		if model.ice[k] > 0:
			n.set_ice(model.ice[k])
		elif d["lock"]:
			n.set_face(3)


func set_colorblind(on: bool) -> void:
	colorblind = on
	_refresh_info()


func refresh_skin() -> void:
	for k in nodes:
		var n: CubieNode = nodes[k]
		n.apply_color(model.color[k])
	Skins.apply_tray(tray.material)


# ---------------------------------------------------------------- input

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_on_press(ev.position)
		else:
			_on_release(ev.position)
		accept_event()
	elif ev is InputEventMouseMotion and _drag_k >= 0:
		_on_drag(ev.position)
		accept_event()


func _to_cells(p: Vector2) -> Vector2:
	return (p - root.position) / cs


func cubie_at(p: Vector2) -> int:
	var c := _to_cells(p)
	var x := int(floor(c.x))
	var y := int(floor(c.y))
	if x < 0 or y < 0 or x >= model.W or y >= model.H:
		# forgiving: pick the nearest cubie cell within half a cell
		return _nearest_cubie(c, 0.6)
	var o := model.occ[y * model.W + x]
	if o >= 0:
		return o
	return _nearest_cubie(c, 0.45)


func _nearest_cubie(c: Vector2, maxd: float) -> int:
	var best := -1
	var bd := maxd
	for k in nodes:
		if not model.alive[k]:
			continue
		for cell in model.cells_at(k, model.pos[k]):
			var cc := Vector2(cell % model.W, cell / model.W) + Vector2(0.5, 0.5)
			var d := maxf(absf(cc.x - c.x), absf(cc.y - c.y)) - 0.5
			if d < bd:
				bd = d
				best = k
	return best


func _on_press(p: Vector2) -> void:
	if not input_enabled:
		return
	if not _touched:
		_touched = true
		first_touch.emit()
	clear_hint()
	stop_hand()
	var k := cubie_at(p)
	if mode == "target":
		if k >= 0 and nodes.has(k):
			target_picked.emit(k)
		return
	if k < 0 or not nodes.has(k):
		return
	if not model.movable(k):
		var n: CubieNode = nodes[k]
		n.shake_no()
		Haptics.tick()
		if model.ice[k] > 0:
			Audio.sfx("ice_crack", 1.4, -8.0)
			blocked.emit(k, "ice")
		else:
			Audio.sfx("error", 1.0, -6.0)
			blocked.emit(k, "lock")
		return
	_drag_k = k
	_drag_start = model.pos[k]
	_drag_moved = false
	var a := Vector2(model.cell_xy(model.pos[k]))
	_grab = _to_cells(p) - a
	_press_px = p
	_last_px = p
	_last_t = Time.get_ticks_msec()
	_vel = Vector2.ZERO
	var n2: CubieNode = nodes[k]
	n2.pick()
	Audio.sfx("cubie_pick", randf_range(0.95, 1.08), -2.0)
	Haptics.tick()
	for j in nodes:
		if j != k:
			(nodes[j] as CubieNode).look_at_global(n2.global_position + Vector2(n2.bw, n2.bh) * cs * 0.5)


func _on_drag(p: Vector2) -> void:
	var k := _drag_k
	var now := Time.get_ticks_msec()
	var dt := maxf(0.001, (now - _last_t) / 1000.0)
	_vel = _vel.lerp((p - _last_px) / dt, 0.5)
	_last_px = p
	_last_t = now
	var n: CubieNode = nodes[k]
	var desired := _to_cells(p) - _grab
	var want := Vector2i(roundi(desired.x), roundi(desired.y))
	var stepped := false
	for _i in 40:
		var cur := model.cell_xy(model.pos[k])
		var dx := want.x - cur.x
		var dy := want.y - cur.y
		if dx == 0 and dy == 0:
			break
		var moved := false
		var first_h := absi(dx) >= absi(dy)
		for attempt in 2:
			var horiz := first_h if attempt == 0 else not first_h
			if horiz and dx != 0:
				moved = model.try_step(k, BoardModel.SIDE_RIGHT if dx > 0 else BoardModel.SIDE_LEFT)
			elif not horiz and dy != 0:
				moved = model.try_step(k, BoardModel.SIDE_BOTTOM if dy > 0 else BoardModel.SIDE_TOP)
			if moved:
				break
		if not moved:
			break
		stepped = true
	if stepped:
		_drag_moved = true
		n.target = _anchor_px(model.pos[k])
		Audio.sfx("cubie_step", randf_range(0.9, 1.15), -10.0)
		Haptics.tick()
	if (p - _press_px).length() > cs * 0.25:
		_drag_moved = true
	# elastic lean toward the finger
	var cur2 := Vector2(model.cell_xy(model.pos[k]))
	var off := (desired - cur2)
	n.lean = Vector2(clampf(off.x, -0.2, 0.2), clampf(off.y, -0.2, 0.2)) * cs
	# pushing past the board edge next to a matching portal -> exit
	var sz := Vector2(model.shape_size(k))
	var side := -1
	if desired.x + sz.x > model.W + 0.3 and off.x > 0.3:
		side = BoardModel.SIDE_RIGHT
	elif desired.x < -0.3 and off.x < -0.3:
		side = BoardModel.SIDE_LEFT
	elif desired.y < -0.3 and off.y < -0.3:
		side = BoardModel.SIDE_TOP
	elif desired.y + sz.y > model.H + 0.3 and off.y > 0.3:
		side = BoardModel.SIDE_BOTTOM
	if side >= 0:
		var pi := model.exit_portal_here(k, side)
		if pi >= 0:
			_finish_drag_with_exit(k, pi)


func _on_release(p: Vector2) -> void:
	var k := _drag_k
	if k < 0:
		return
	_drag_k = -1
	var n: CubieNode = nodes[k]
	n.lean = Vector2.ZERO
	# flick or tap toward a portal with a clear straight lane
	var v := _vel
	if Time.get_ticks_msec() - _last_t > 90:
		v = Vector2.ZERO
	var side := -1
	if v.length() > 1300.0:
		if absf(v.x) > absf(v.y):
			side = BoardModel.SIDE_RIGHT if v.x > 0 else BoardModel.SIDE_LEFT
		else:
			side = BoardModel.SIDE_BOTTOM if v.y > 0 else BoardModel.SIDE_TOP
		var pi := model.exit_portal_here(k, side)
		if pi >= 0:
			_finish_drag_with_exit(k, pi, true)
			return
	if not _drag_moved:
		for s in 4:
			var pi2 := model.exit_portal_here(k, s)
			if pi2 >= 0:
				_finish_drag_with_exit(k, pi2, true)
				return
	n.drop()
	var res := model.end_gesture(k, _drag_start)
	if res["moved"]:
		Audio.sfx("cubie_drop", randf_range(0.95, 1.05), -3.0)
		if int(res["painted"]) >= 0:
			_paint_anim(k, int(res["painted"]))
		_refresh_info()
		gesture_done.emit(k, res)
	else:
		n.squash(0.5)


func _finish_drag_with_exit(k: int, pi: int, flick: bool = false) -> void:
	_drag_k = -1
	var n: CubieNode = nodes[k]
	n.lean = Vector2.ZERO
	n.set_glow(0.0)
	if flick:
		Audio.sfx("swipe", 1.2, -6.0)
	_exit_cubie(k, pi)


func _paint_anim(k: int, c: int) -> void:
	var n: CubieNode = nodes[k]
	n.apply_color(c)
	n.flash(0.8, 0.3)
	n.squash(1.0)
	n.emote(5, 0.8)
	Audio.sfx("paint_splash")
	Haptics.medium()
	fx.burst(n.center_local(), Skins.color_value(c), 26, "soft", 480.0, cs * 0.35)


# ---------------------------------------------------------------- exits & removals

func _exit_cubie(k: int, pi: int) -> void:
	var n: CubieNode = nodes[k]
	var side := int(model.portals[pi]["side"])
	var a := model.cell_xy(model.pos[k])
	var sz := model.shape_size(k)
	var dist := 0.0
	match side:
		BoardModel.SIDE_RIGHT: dist = model.W - (a.x + sz.x)
		BoardModel.SIDE_LEFT: dist = a.x
		BoardModel.SIDE_TOP: dist = a.y
		_: dist = model.H - (a.y + sz.y)
	n.target = _anchor_px(model.pos[k])
	var col := Skins.color_value(model.color[k])
	var ev := model.do_exit(k, pi)
	nodes.erase(k)
	var pd: PortalDraw = portal_nodes[pi]
	n.position = n.target
	n.exit_through(Vector2(BoardModel.DIRS[side]), dist, func():
		_portal_pulse(pi)
		fx.burst(pd.position, col, 26, "star", 620.0, cs * 0.42, Vector2(BoardModel.DIRS[side]), 70.0)
		fx.glow(pd.position, col, cs * 2.6))
	_apply_events(ev)
	exited.emit(k, pi, ev)


func smash(k: int) -> void:
	if not nodes.has(k):
		return
	var n: CubieNode = nodes[k]
	var col := Skins.color_value(model.color[k])
	nodes.erase(k)
	var ev := model.force_remove(k)
	n.smash(func():
		fx.burst(n.center_local(), col, 34, "star", 760.0, cs * 0.5)
		fx.burst(n.center_local(), Color.WHITE, 12, "sparkle", 500.0, cs * 0.4)
		fx.ring(n.center_local(), col, cs * 3.0))
	_apply_events(ev)
	removed.emit(k, ev)


func magnet(k: int) -> Array:
	var c := model.color[k]
	var picked := [k]
	for j in nodes:
		if j != k and model.color[j] == c and picked.size() < 3:
			picked.append(j)
	var target_pi := -1
	for pi in model.portals.size():
		if int(model.portals[pi]["c"]) == c:
			target_pi = pi
			break
	var dest := portal_px(target_pi) if target_pi >= 0 else Vector2(model.W, -1) * cs * 0.5
	var i := 0
	for j in picked:
		var n: CubieNode = nodes[j]
		nodes.erase(j)
		var ev := model.force_remove(j)
		var col := Skins.color_value(c)
		get_tree().create_timer(0.12 * i).timeout.connect(func():
			n.fly_to(dest - Vector2(n.bw, n.bh) * cs * 0.5, func():
				fx.burst(dest, col, 22, "star", 500.0, cs * 0.4)
				if target_pi >= 0:
					_portal_pulse(target_pi)
				Audio.sfx("portal_exit", 1.1 + 0.1 * i, -2.0)))
		_apply_events(ev)
		removed.emit(j, ev)
		i += 1
	return picked


func _apply_events(ev: Dictionary) -> void:
	for j in ev.get("thawed", []):
		if nodes.has(j):
			var n: CubieNode = nodes[j]
			n.set_ice(0, true)
			fx.burst(n.center_local(), Color("bff0ff"), 24, "sparkle", 520.0, cs * 0.35)
			Audio.sfx("ice_crack")
	for j in ev.get("unlocked", []):
		if nodes.has(j):
			var n2: CubieNode = nodes[j]
			n2.emote(5, 1.0)
			n2.squash(1.2)
			n2.set_face(0)
			fx.burst(n2.center_local(), Color("ffd23a"), 18, "sparkle", 420.0, cs * 0.35)
			Audio.sfx("lock_open")
	for pi in ev.get("opened", []):
		var pd: PortalDraw = portal_nodes[pi]
		var tw := create_tween()
		tw.tween_method(func(x): pd.mat.set_shader_parameter("open", x), 0.0, 1.0, 0.4)
		pd.mat.set_shader_parameter("shutter", 0.0)
		if pd.label:
			var lt := create_tween()
			lt.tween_property(pd.label, "scale", Vector2(1.6, 1.6), 0.15)
			lt.tween_property(pd.label, "modulate:a", 0.0, 0.2)
		fx.burst(pd.position, Color.WHITE, 16, "sparkle", 380.0, cs * 0.3)
		Audio.sfx("shutter_open")
	for pi in ev.get("closed", []):
		var pd2: PortalDraw = portal_nodes[pi]
		var tw2 := create_tween()
		tw2.tween_interval(0.25)
		tw2.tween_method(func(x): pd2.mat.set_shader_parameter("active", x), 1.0, 0.0, 0.5)
		tw2.tween_callback(func(): Audio.sfx("portal_close", 1.0, -6.0))
	# shutter counters count down
	for pd3 in portal_nodes:
		var p: Dictionary = model.portals[pd3.pi]
		if pd3.label and int(p.get("sh", 0)) > 0 and not model.portal_open(pd3.pi):
			pd3.label.text = str(int(p["sh"]) - model.exits)
	_refresh_info()


func _portal_pulse(pi: int) -> void:
	var pd: PortalDraw = portal_nodes[pi]
	var tw := create_tween()
	tw.tween_method(func(x): pd.mat.set_shader_parameter("pulse", x), 1.0, 0.0, 0.5)
	var st := create_tween()
	st.tween_property(pd, "scale", Vector2(1.12, 1.25), 0.08)
	st.tween_property(pd, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func celebrate() -> void:
	for i in portal_nodes.size():
		get_tree().create_timer(0.06 * i).timeout.connect(_portal_pulse.bind(i))
	for w in wall_nodes:
		(w as CubieNode).squash(0.6)
	fx.confetti(Rect2(Vector2(0, -cs), Vector2(model.W, model.H) * cs), 120)


# ---------------------------------------------------------------- hints, targeting, tutorial hand

func show_hint(h: Dictionary) -> void:
	clear_hint()
	if h.is_empty():
		return
	var k := int(h["k"])
	if not nodes.has(k):
		return
	var n: CubieNode = nodes[k]
	n.set_glow(1.0)
	var anchor := int(h.get("anchor", model.pos[k]))
	var from_c := n.center_local()
	var ghost_c := from_c
	if anchor != model.pos[k]:
		var g := CubieNode.new()
		g.setup(-2, model.shape_cells(k), cs, model.color[k])
		g.set_param("ghost", 1.0)
		g.set_param("opacity", 0.55)
		g.set_param("face_mode", -1)
		g.target = _anchor_px(anchor)
		g.position = g.target
		g.follow = false
		hint_layer.add_child(g)
		_hint_nodes.append(g)
		var tw := g.create_tween().set_loops()
		tw.tween_method(func(x): g.set_param("opacity", x), 0.35, 0.7, 0.5)
		tw.tween_method(func(x): g.set_param("opacity", x), 0.7, 0.35, 0.5)
		ghost_c = g.position + Vector2(g.bw, g.bh) * cs * 0.5
		_add_arrow(from_c, ghost_c, Color("ffd23a"))
	if h.get("type", "") == "exit":
		var pi := int(h["portal"])
		var pp := portal_px(pi)
		_add_arrow(ghost_c, pp, Skins.color_value(model.color[k]).lightened(0.2))
		var tw2 := create_tween().set_loops(4)
		tw2.tween_callback(_portal_pulse.bind(pi))
		tw2.tween_interval(0.6)
		_hint_nodes.append(tw2)


func _add_arrow(a: Vector2, b: Vector2, col: Color) -> void:
	var ar := ArrowDraw.new()
	ar.a = a
	var d := b - a
	ar.b = b - d.normalized() * minf(cs * 0.3, d.length() * 0.3)
	ar.col = col
	ar.w = cs * 0.13
	ar.z_index = 40
	hint_layer.add_child(ar)
	_hint_nodes.append(ar)


func clear_hint() -> void:
	for h in _hint_nodes:
		if h is Tween:
			(h as Tween).kill()
		elif is_instance_valid(h):
			(h as Node).queue_free()
	_hint_nodes.clear()
	for k in nodes:
		if k != _drag_k:
			(nodes[k] as CubieNode).set_glow(0.0)


func enter_target_mode(on: bool) -> void:
	mode = "target" if on else "play"
	for k in nodes:
		var n: CubieNode = nodes[k]
		n.set_glow(0.6 if on else 0.0)


## Animated finger that demonstrates dragging cubie k out through portal pi (tutorial).
func show_hand(k: int, pi: int) -> void:
	stop_hand()
	if not nodes.has(k):
		return
	var n: CubieNode = nodes[k]
	_hand = Node2D.new()
	_hand.z_index = 60
	root.add_child(_hand)
	var dot := Sprite2D.new()
	dot.texture = GameFX.TEX["soft"]
	dot.modulate = Color(1, 1, 1, 0.9)
	dot.scale = Vector2.ONE * cs * 1.1 / float(dot.texture.get_width())
	_hand.add_child(dot)
	var ring := Sprite2D.new()
	ring.texture = GameFX.TEX["ring"]
	ring.modulate = Color("ffd23a")
	ring.scale = Vector2.ONE * cs * 0.9 / float(ring.texture.get_width())
	_hand.add_child(ring)
	var a := n.center_local()
	var b := portal_px(pi)
	var tw := _hand.create_tween().set_loops()
	tw.tween_callback(func():
		_hand.position = a
		_hand.modulate.a = 0.0
		ring.scale = Vector2.ONE * cs * 1.4 / float(ring.texture.get_width()))
	tw.tween_property(_hand, "modulate:a", 1.0, 0.2)
	tw.parallel().tween_property(ring, "scale", Vector2.ONE * cs * 0.8 / float(ring.texture.get_width()), 0.3)
	tw.tween_interval(0.2)
	tw.tween_property(_hand, "position", b, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_hand, "modulate:a", 0.0, 0.25)
	tw.tween_interval(0.4)
	_add_arrow(a, b, Color("ffd23a"))


func stop_hand() -> void:
	if _hand and is_instance_valid(_hand):
		_hand.queue_free()
	_hand = null


func _process(_delta: float) -> void:
	# idle Cubies glance at the one being dragged
	if _drag_k >= 0 and nodes.has(_drag_k) and Engine.get_process_frames() % 6 == 0:
		var dn: CubieNode = nodes[_drag_k]
		var gp := dn.global_position + Vector2(dn.bw, dn.bh) * cs * 0.5 * dn.global_scale
		for j in nodes:
			if j != _drag_k:
				(nodes[j] as CubieNode).look_at_global(gp)
