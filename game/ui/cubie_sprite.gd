## A single living Cubie drawn with cubie.gdshader (menus, avatars, previews, onboarding).
## Blinks and glances around on its own; call bounce() for a happy squish.
class_name CubieSprite
extends Control

const SHADER := preload("res://assets/shaders/cubie.gdshader")

var color_idx := 0:
	set(v):
		color_idx = v
		_refresh()
var cells: Array = [Vector2i(0, 0)]:   # shape cells (x, y) inside a 4x4 box
	set(v):
		cells = v
		_refresh()
var face_mode := 0:
	set(v):
		face_mode = v
		if _mat:
			_mat.set_shader_parameter("face_mode", v if Skins.face_enabled() else -1)
var skin_id := ""          # preview a specific cubie skin ("" = equipped)
var alive := true           # idle blink / look animation
var pad := 0.32

var _mat: ShaderMaterial
var _bw := 1
var _bh := 1
var _t := 0.0
var _next_blink := 2.0
var _next_look := 1.0
var _look := Vector2.ZERO
var _look_target := Vector2.ZERO


## Where a shape's face goes (cell units): the true centre when a face fits there (bars, 2x2...),
## otherwise the centre of the cell nearest the centre of mass (L, T, S shapes).
static func face_point(shape: Array) -> Vector2:
	var com := Vector2.ZERO
	for c in shape:
		com += Vector2(c) + Vector2(0.5, 0.5)
	com /= float(maxi(1, shape.size()))
	var fits := true
	for o in [Vector2.ZERO, Vector2(-0.36, -0.22), Vector2(0.36, -0.22), Vector2(-0.36, 0.22), Vector2(0.36, 0.22)]:
		var q: Vector2 = com + o
		if not shape.has(Vector2i(int(floor(q.x)), int(floor(q.y)))):
			fits = false
			break
	if fits:
		return com
	var best: Vector2 = Vector2(shape[0]) + Vector2(0.5, 0.5)
	for c in shape:
		var cc := Vector2(c) + Vector2(0.5, 0.5)
		if cc.distance_to(com) < best.distance_to(com) - 0.001:
			best = cc
	return best


## Centre of the shape's extreme cell in direction (sx, sy) (e.g. 1, -1 = top-right), cell units.
static func corner_cell(shape: Array, sx: int, sy: int) -> Vector2:
	var best: Vector2i = shape[0]
	for c in shape:
		var v: Vector2i = c
		if v.y * sy > best.y * sy or (v.y == best.y and v.x * sx > best.x * sx):
			best = v
	return Vector2(best) + Vector2(0.5, 0.5)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	material = _mat
	_mat.set_shader_parameter("seed", randf() * 10.0)


func _ready() -> void:
	resized.connect(func():
		pivot_offset = Vector2(size.x * 0.5, size.y * 0.9)
		queue_redraw())
	Skins.changed.connect(_refresh)
	_refresh()
	_next_blink = randf_range(1.0, 3.5)


func set_param(p: String, v: Variant) -> void:
	_mat.set_shader_parameter(p, v)


func _refresh() -> void:
	if _mat == null:
		return
	var mask := 0
	_bw = 1
	_bh = 1
	for c in cells:
		var v: Vector2i = c
		mask |= 1 << (v.y * 4 + v.x)
		_bw = maxi(_bw, v.x + 1)
		_bh = maxi(_bh, v.y + 1)
	_mat.set_shader_parameter("bw", _bw)
	_mat.set_shader_parameter("bh", _bh)
	_mat.set_shader_parameter("mask", mask)
	_mat.set_shader_parameter("pad", pad)
	if skin_id != "" and Skins.CUBIE_SKINS.has(skin_id):
		var skin: Dictionary = Skins.CUBIE_SKINS[skin_id]
		var p := Skins.palette(color_idx, skin)
		_mat.set_shader_parameter("base_color", p[0])
		_mat.set_shader_parameter("light_color", p[1])
		_mat.set_shader_parameter("dark_color", p[2])
		for k in ["corner", "fillet", "bevel", "outline_w"]:
			_mat.set_shader_parameter(k, skin[k])
		_mat.set_shader_parameter("outline_color", (Skins.COLORS[color_idx][1] as Color).lightened(0.2) if skin.get("tone") == "neon" else UIK.INK)
		_mat.set_shader_parameter("face_mode", face_mode if skin.get("face", true) else -1)
	else:
		Skins.apply_cubie(_mat, color_idx)
		_mat.set_shader_parameter("face_mode", face_mode if Skins.face_enabled() else -1)
	_mat.set_shader_parameter("face_pos", face_point(cells))
	_mat.set_shader_parameter("face_size", 1.0)
	queue_redraw()


func _draw() -> void:
	var tw := float(_bw) + pad * 2.0
	var th := float(_bh) + pad * 2.0
	var cs := minf(size.x / tw, size.y / th)
	var r := Rect2(Vector2.ZERO, Vector2(tw, th) * cs)
	r.position = (size - r.size) * 0.5
	draw_rect(r, Color.WHITE)


func _process(delta: float) -> void:
	if not alive or not is_visible_in_tree():
		return
	_t += delta
	_next_blink -= delta
	if _next_blink <= 0.0:
		_next_blink = randf_range(2.0, 4.5)
		var tw := create_tween()
		tw.tween_method(func(v): _mat.set_shader_parameter("blink", v), 0.0, 1.0, 0.07)
		tw.tween_method(func(v): _mat.set_shader_parameter("blink", v), 1.0, 0.0, 0.1)
	_next_look -= delta
	if _next_look <= 0.0:
		_next_look = randf_range(1.2, 3.0)
		_look_target = Vector2(randf_range(-1, 1), randf_range(-0.6, 0.6)) if randf() < 0.7 else Vector2.ZERO
	_look = _look.lerp(_look_target, minf(1.0, delta * 8.0))
	_mat.set_shader_parameter("look", _look)


func look_at_point(global_p: Vector2) -> void:
	var c := global_position + size * 0.5
	_look_target = ((global_p - c) / 300.0).limit_length(1.0)
	_next_look = 1.5


func bounce(strength: float = 1.0) -> void:
	var tw := create_tween()
	tw.tween_property(self, "scale", Vector2(1.0 + 0.18 * strength, 1.0 - 0.16 * strength), 0.08)
	tw.tween_property(self, "scale", Vector2(1.0 - 0.08 * strength, 1.0 + 0.12 * strength), 0.1)
	tw.tween_property(self, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
