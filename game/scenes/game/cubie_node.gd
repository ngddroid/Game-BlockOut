## One Cubie on the board: shader body, living face, status overlays, and all its animations.
class_name CubieNode
extends Node2D

const SHADER := preload("res://assets/shaders/cubie.gdshader")
const PAD := 0.30

var k := -1
var cs := 100.0
var bw := 1
var bh := 1
var cells: Array = []
var color_idx := 0
var mat: ShaderMaterial
var body: Body
var overlay: Overlay
var target := Vector2.ZERO          # px, top-left of anchor cell
var follow := true
var follow_speed := 26.0
var lean := Vector2.ZERO
var is_wall := false
var base_face := 0
var face_cell := Vector2(0.5, 0.5)

var _look := Vector2.ZERO
var _look_target := Vector2.ZERO
var _next_blink := 2.0
var _next_look := 1.5
var _face_timer := 0.0
var _glow := 0.0
var _glow_target := 0.0
var _alert := 0.0  # bomb pulse


class Body extends Node2D:
	var rect := Rect2()
	func _draw() -> void:
		draw_rect(rect, Color.WHITE)


class Overlay extends Node2D:
	var owner_node: CubieNode
	func _draw() -> void:
		if owner_node:
			owner_node.draw_overlay(self)


func setup(p_k: int, shape_cells: Array, p_cs: float, c: int, wall: bool = false) -> void:
	k = p_k
	cells = shape_cells
	cs = p_cs
	color_idx = c
	is_wall = wall
	bw = 1
	bh = 1
	var mask := 0
	for v in cells:
		var cv: Vector2i = v
		mask |= 1 << (cv.y * 4 + cv.x)
		bw = maxi(bw, cv.x + 1)
		bh = maxi(bh, cv.y + 1)
	mat = ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("bw", bw)
	mat.set_shader_parameter("bh", bh)
	mat.set_shader_parameter("mask", mask)
	mat.set_shader_parameter("pad", PAD)
	mat.set_shader_parameter("seed", randf() * 10.0)
	body = Body.new()
	body.material = mat
	add_child(body)
	overlay = Overlay.new()
	overlay.owner_node = self
	body.add_child(overlay)
	if wall:
		mat.set_shader_parameter("stone", 1.0)
		mat.set_shader_parameter("face_mode", -1)
		mat.set_shader_parameter("shadow", 0.35)
		Skins.apply_cubie(mat, 8)
		mat.set_shader_parameter("corner", 0.18)
		mat.set_shader_parameter("bevel", 0.26)
	else:
		apply_color(c)
		# face at the shape's centre when it fits there, else on the cell nearest the centre of mass
		face_cell = CubieSprite.face_point(cells)
		mat.set_shader_parameter("face_pos", face_cell)
		mat.set_shader_parameter("face_size", 1.0 if cells.size() > 1 else 0.95)
		set_face(0)
	relayout(cs)
	_next_blink = randf_range(0.5, 4.0)


func relayout(p_cs: float) -> void:
	cs = p_cs
	var half := Vector2(bw, bh) * cs * 0.5
	body.position = half
	body.rect = Rect2(-half - Vector2(PAD, PAD) * cs, Vector2(bw + 2 * PAD, bh + 2 * PAD) * cs)
	body.queue_redraw()
	overlay.queue_redraw()


func apply_color(c: int) -> void:
	color_idx = c
	Skins.apply_cubie(mat, c)


func set_face(mode: int) -> void:
	base_face = mode
	if _face_timer <= 0.0:
		mat.set_shader_parameter("face_mode", mode if Skins.face_enabled() else -1)


## Temporarily show an expression, then return to the base face.
func emote(mode: int, sec: float = 0.8) -> void:
	if is_wall:
		return
	_face_timer = sec
	mat.set_shader_parameter("face_mode", mode if Skins.face_enabled() else -1)


func set_param(p: String, v: Variant) -> void:
	mat.set_shader_parameter(p, v)


func look_at_global(p: Vector2) -> void:
	var c := global_position + Vector2(bw, bh) * cs * 0.5 * global_scale
	_look_target = ((p - c) / (cs * 3.0)).limit_length(1.0)
	_next_look = 1.2


func set_glow(v: float) -> void:
	_glow_target = v


func center_local() -> Vector2:
	return position + Vector2(bw, bh) * cs * 0.5


func _process(delta: float) -> void:
	if follow:
		var goal := target + lean
		position = position.lerp(goal, minf(1.0, delta * follow_speed))
	if is_wall:
		return
	_glow = lerpf(_glow, _glow_target, minf(1.0, delta * 12.0))
	mat.set_shader_parameter("glow", _glow)
	if _face_timer > 0.0:
		_face_timer -= delta
		if _face_timer <= 0.0:
			mat.set_shader_parameter("face_mode", base_face if Skins.face_enabled() else -1)
	_next_blink -= delta
	if _next_blink <= 0.0:
		_next_blink = randf_range(2.2, 5.0)
		var tw := create_tween()
		tw.tween_method(func(v): mat.set_shader_parameter("blink", v), 0.0, 1.0, 0.06)
		tw.tween_method(func(v): mat.set_shader_parameter("blink", v), 1.0, 0.0, 0.09)
	_next_look -= delta
	if _next_look <= 0.0:
		_next_look = randf_range(1.5, 3.5)
		_look_target = Vector2(randf_range(-1, 1), randf_range(-0.5, 0.5)) if randf() < 0.6 else Vector2.ZERO
	_look = _look.lerp(_look_target, minf(1.0, delta * 9.0))
	mat.set_shader_parameter("look", _look)
	if _alert > 0.0:
		mat.set_shader_parameter("flash", (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)) * 0.35 * _alert)


func set_alert(v: float) -> void:
	_alert = v
	if v <= 0.0:
		mat.set_shader_parameter("flash", 0.0)


# ---------------------------------------------------------------- animations

func pick() -> void:
	set_glow(0.85)
	emote(1, 999.0)
	z_index = 10
	var tw := create_tween()
	tw.tween_property(body, "scale", Vector2(1.07, 1.07), 0.1).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func drop() -> void:
	set_glow(0.0)
	_face_timer = 0.0
	mat.set_shader_parameter("face_mode", base_face if Skins.face_enabled() else -1)
	z_index = 0
	squash(0.8)


func squash(strength: float = 1.0) -> void:
	var tw := create_tween()
	tw.tween_property(body, "scale", Vector2(1.0 + 0.12 * strength, 1.0 - 0.12 * strength), 0.07)
	tw.tween_property(body, "scale", Vector2(1.0 - 0.06 * strength, 1.0 + 0.07 * strength), 0.09)
	tw.tween_property(body, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func bump(dir: Vector2) -> void:
	emote(2, 0.6)
	var tw := create_tween()
	tw.tween_property(body, "position", body.position + dir * cs * 0.12, 0.05)
	tw.tween_property(body, "position", Vector2(bw, bh) * cs * 0.5, 0.25).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func shake_no() -> void:
	emote(2, 0.7)
	var home := Vector2(bw, bh) * cs * 0.5
	var tw := create_tween()
	for i in 3:
		tw.tween_property(body, "position:x", home.x + cs * 0.08, 0.04)
		tw.tween_property(body, "position:x", home.x - cs * 0.08, 0.04)
	tw.tween_property(body, "position:x", home.x, 0.05)


func flash(v: float = 1.0, t: float = 0.25) -> void:
	var tw := create_tween()
	tw.tween_method(func(x): mat.set_shader_parameter("flash", x), v, 0.0, t)


func set_ice(level: int, animate: bool = false) -> void:
	if level > 0:
		mat.set_shader_parameter("ice", 1.0)
		set_face(4)
	else:
		if animate:
			var tw := create_tween()
			tw.tween_method(func(x): mat.set_shader_parameter("ice", x), 1.0, 0.0, 0.35)
			emote(5, 1.0)
			squash(1.2)
		else:
			mat.set_shader_parameter("ice", 0.0)
		set_face(0)
	overlay.queue_redraw()


## Slide out through a portal. `dir` is the unit side vector, `cells_to_edge` how far until the cubie leaves the floor.
func exit_through(dir: Vector2, cells_to_edge: float, on_done: Callable) -> void:
	follow = false
	set_glow(0.0)
	emote(5, 9.0)
	z_index = 20
	var t1 := clampf(cells_to_edge * 0.055, 0.0, 0.3)
	var tw := create_tween()
	if cells_to_edge > 0.01:
		tw.tween_property(self, "position", position + dir * cells_to_edge * cs, t1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(on_done)
	var far := dir * (maxf(bw, bh) * 0.6 + 0.8) * cs
	tw.set_parallel(true)
	tw.tween_property(self, "position", position + dir * cells_to_edge * cs + far, 0.26).set_delay(t1)
	var sq := Vector2(1.0 - absf(dir.x) * 0.55, 1.0 - absf(dir.y) * 0.55) * 0.35
	tw.tween_property(body, "scale", sq, 0.26).set_delay(t1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_method(func(x): mat.set_shader_parameter("opacity", x), 1.0, 0.0, 0.26).set_delay(t1 + 0.04)
	tw.set_parallel(false)
	tw.tween_callback(queue_free)


func smash(on_done: Callable) -> void:
	follow = false
	emote(3, 9.0)
	z_index = 20
	var tw := create_tween()
	tw.tween_method(func(x): mat.set_shader_parameter("flash", x), 0.0, 1.0, 0.12)
	tw.parallel().tween_property(body, "scale", Vector2(1.25, 0.8), 0.12)
	tw.tween_callback(on_done)
	tw.tween_property(body, "scale", Vector2(0.1, 0.1), 0.12)
	tw.tween_callback(queue_free)


func fly_to(p: Vector2, on_done: Callable) -> void:
	follow = false
	emote(5, 9.0)
	z_index = 30
	var start := position
	var mid := (start + p) * 0.5 + Vector2(0, -cs * 2.5)
	var tw := create_tween()
	tw.tween_method(func(t: float):
		var a := start.lerp(mid, t)
		var b := mid.lerp(p, t)
		position = a.lerp(b, t), 0.0, 1.0, 0.55).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(body, "scale", Vector2(0.4, 0.4), 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(body, "rotation", TAU, 0.55)
	tw.tween_callback(on_done)
	tw.tween_method(func(x): mat.set_shader_parameter("opacity", x), 1.0, 0.0, 0.12)
	tw.tween_callback(queue_free)


func appear(delay: float) -> void:
	body.scale = Vector2.ZERO
	var tw := create_tween()
	tw.tween_interval(delay)
	tw.tween_property(body, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ---------------------------------------------------------------- overlay (status icons, colour-blind symbols)

var info := {}   # set by BoardView: ice, lock, key, bomb_left, rail, symbol


func set_info(d: Dictionary) -> void:
	info = d
	overlay.queue_redraw()


func draw_overlay(o: Node2D) -> void:
	if is_wall:
		return
	var half := Vector2(bw, bh) * cs * 0.5
	var fc := (face_cell * cs) - half  # face cell centre in overlay space
	var ink := UIK.INK
	# status icons sit in the shape's own corner cells so they never cover the face
	var tr := CubieSprite.corner_cell(cells, 1, -1) * cs - half    # top-right cell centre
	var tl := CubieSprite.corner_cell(cells, -1, -1) * cs - half   # top-left cell centre
	var br := CubieSprite.corner_cell(cells, 1, 1) * cs - half     # bottom-right cell centre
	if info.get("symbol", false):
		var p := br + Vector2(cs * 0.27, cs * 0.25)
		_draw_symbol(o, Skins.symbol(color_idx), p, cs * 0.12)
	var ice := int(info.get("ice", 0))
	if ice > 0:
		var p2 := fc + Vector2(0, cs * 0.30)
		_badge(o, p2, str(ice), Color("7ad6ff"))
	if info.get("lock", false):
		var r := Rect2(-half, Vector2(bw, bh) * cs)
		var col := Color(0.75, 0.72, 0.85)
		for i in 2:
			var a := r.position + Vector2(cs * 0.12, cs * 0.12)
			var b := r.end - Vector2(cs * 0.12, cs * 0.12)
			if i == 1:
				a = Vector2(r.end.x - cs * 0.12, r.position.y + cs * 0.12)
				b = Vector2(r.position.x + cs * 0.12, r.end.y - cs * 0.12)
			o.draw_line(a, b, ink, cs * 0.13)
			o.draw_line(a, b, col, cs * 0.08)
			var n := int(a.distance_to(b) / (cs * 0.16))
			for j in n:
				var t := (j + 0.5) / float(n)
				o.draw_circle(a.lerp(b, t), cs * 0.045, col.darkened(0.25))
		var lt := UIK.icon_tex("lock")
		if lt:
			o.draw_texture_rect(lt, Rect2(fc - Vector2(cs, cs) * 0.26, Vector2(cs, cs) * 0.52), false)
	if int(info.get("key", -1)) >= 0:
		var kt := UIK.icon_tex("key")
		if kt:
			o.draw_texture_rect(kt, Rect2(tl + Vector2(-cs * 0.46, -cs * 0.50), Vector2(cs, cs) * 0.42), false)
	if info.has("bomb_left"):
		var bl := int(info["bomb_left"])
		var bt := UIK.icon_tex("bomb")
		var bp := tr + Vector2(cs * 0.27, -cs * 0.27)
		if bt:
			o.draw_texture_rect(bt, Rect2(bp - Vector2(cs, cs) * 0.24, Vector2(cs, cs) * 0.48), false)
		_badge(o, bp + Vector2(cs * 0.06, cs * 0.06), str(maxi(bl, 0)), Color("ff3d55") if bl <= 3 else Color("ff9a2e"))


func _badge(o: Node2D, p: Vector2, txt: String, col: Color) -> void:
	var r := cs * 0.17
	o.draw_circle(p, r + cs * 0.03, UIK.INK)
	o.draw_circle(p, r, col)
	var f := UIK.TITLE_FONT
	var fs := int(cs * 0.24)
	var w := f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	o.draw_string_outline(f, p + Vector2(-w * 0.5, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, maxi(2, int(cs * 0.04)), UIK.INK)
	o.draw_string(f, p + Vector2(-w * 0.5, fs * 0.36), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)


func _draw_symbol(o: Node2D, sym: String, p: Vector2, r: float) -> void:
	var pts := PackedVector2Array()
	match sym:
		"circle":
			o.draw_circle(p, r * 1.25, UIK.INK)
			o.draw_circle(p, r, Color.WHITE)
			return
		"square":
			pts = PackedVector2Array([p + Vector2(-r, -r), p + Vector2(r, -r), p + Vector2(r, r), p + Vector2(-r, r)])
		"diamond":
			pts = PackedVector2Array([p + Vector2(0, -r * 1.3), p + Vector2(r * 1.1, 0), p + Vector2(0, r * 1.3), p + Vector2(-r * 1.1, 0)])
		"star":
			for i in 10:
				var a := -PI / 2 + i * PI / 5
				var rr := r * (1.35 if i % 2 == 0 else 0.6)
				pts.append(p + Vector2(cos(a), sin(a)) * rr)
		"heart":
			for i in 24:
				var t := i / 24.0 * TAU
				var x := 16 * pow(sin(t), 3)
				var y := -(13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t))
				pts.append(p + Vector2(x, y) * r / 13.0)
		"drop":
			pts.append(p + Vector2(0, -r * 1.55))
			for i in 17:
				var t := -PI / 6.0 + i / 16.0 * (PI * 4.0 / 3.0)
				pts.append(p + Vector2(0, r * 0.25) + Vector2(cos(t), sin(t)) * r)
		"leaf":
			for i in 20:
				var t := i / 20.0 * TAU
				pts.append(p + Vector2(cos(t) * r * 0.75, sin(t) * r * 1.3).rotated(0.6))
		"wave":
			pts = PackedVector2Array([p + Vector2(-r * 1.2, -r * 0.3), p + Vector2(-r * 0.4, r * 0.4), p + Vector2(r * 0.4, -r * 0.4), p + Vector2(r * 1.2, r * 0.3), p + Vector2(r * 1.2, r * 0.9), p + Vector2(r * 0.4, r * 0.2), p + Vector2(-r * 0.4, r), p + Vector2(-r * 1.2, r * 0.3)])
		"flower":
			for i in 5:
				var a := i * TAU / 5.0 - PI / 2
				o.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.7, r * 0.62, UIK.INK)
			for i in 5:
				var a := i * TAU / 5.0 - PI / 2
				o.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.7, r * 0.45, Color.WHITE)
			o.draw_circle(p, r * 0.4, Color("ffd23a"))
			return
		"moon":
			for i in 24:
				var t := PI * 0.35 + i / 23.0 * PI * 1.3
				pts.append(p + Vector2(cos(t), sin(t)) * r * 1.2)
			for i in 24:
				var t := PI * 0.35 + PI * 1.3 - i / 23.0 * PI * 1.3
				pts.append(p + Vector2(r * 0.45, 0) + Vector2(cos(t), sin(t)) * r * 0.8)
		_:
			o.draw_circle(p, r, Color.WHITE)
			return
	if pts.size() >= 3:
		var ol := pts.duplicate()
		ol.append(pts[0])
		o.draw_polyline(ol, UIK.INK, r * 0.45, true)
		o.draw_colored_polygon(pts, Color.WHITE)
