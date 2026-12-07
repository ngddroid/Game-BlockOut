## Lucky wheel drawn in code: shader-rendered segments, gold rim with chasing bulbs, rotating prize icons,
## a bouncing pointer pin, decelerating spin with per-segment ticks.
extends Control

signal finished(index: int)
signal tapped

const SEG_COLORS := [Color("ff5c8a"), Color("ffad33"), Color("ffd84a"), Color("62d94e"),
	Color("2fd0c0"), Color("3d8bff"), Color("9b5cff"), Color("ff6fd0")]

const WHEEL_SHADER := """
shader_type canvas_item;
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
uniform float rot = 0.0;
uniform float n = 8.0;
uniform float bulbs_t = 0.0;
uniform vec4 seg[8];
uniform vec4 ink : source_color = vec4(0.106, 0.071, 0.251, 1.0);

vec3 rim_col(float k) {
	vec3 a = vec3(1.0, 0.94, 0.60);
	vec3 b = vec3(1.0, 0.77, 0.23);
	vec3 c = vec3(0.77, 0.50, 0.04);
	return k < 0.5 ? mix(a, b, k * 2.0) : mix(b, c, (k - 0.5) * 2.0);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float aa = max(fwidth(r), 0.002) * 1.1;
	float a = atan(p.x, -p.y);
	float seg_a = 6.2831853 / n;
	float la = mod(a - rot, 6.2831853);
	float sf = la / seg_a;
	int si = int(floor(sf)) % 8;
	float fs = fract(sf);

	float R_out = 0.955;
	float R_seg = 0.80;
	float R_hub = 0.17;

	// drop shadow
	float sh = 1.0 - sstep(0.90, 1.0, length(p - vec2(0.0, 0.045)));
	vec4 col = vec4(0.03, 0.0, 0.1, sh * 0.5);

	// rim
	float rim_k = clamp(0.5 + p.y * 0.45 - p.x * 0.1, 0.0, 1.0);
	vec3 c = rim_col(rim_k);
	float band = (r - R_seg) / (R_out - R_seg);
	c *= 0.86 + 0.28 * sstep(0.0, 0.5, band) * (1.0 - sstep(0.6, 1.0, band));
	// bulbs
	float nb = 16.0;
	float bsz = 6.2831853 / nb;
	float bi = floor(la / bsz);
	float bang = (bi + 0.5) * bsz + rot;
	vec2 bc = vec2(sin(bang), -cos(bang)) * ((R_out + R_seg) * 0.5);
	float bd = length(p - bc);
	bool lit = mod(bi + floor(bulbs_t), 2.0) < 0.5;
	vec3 bulb_on = vec3(1.0, 1.0, 0.86);
	vec3 bulb_off = vec3(0.95, 0.62, 0.25);
	float bmask = sstep(0.042 + aa, 0.042 - aa, bd);
	float bring = sstep(0.050 + aa, 0.050 - aa, bd) - bmask;
	c = mix(c, ink.rgb, bring * 0.85);
	vec3 bcol = lit ? bulb_on : bulb_off;
	bcol += vec3(0.25) * sstep(0.03, 0.0, length(p - bc - vec2(-0.012, -0.014)));
	c = mix(c, bcol, bmask);
	if (lit) c += vec3(1.0, 0.85, 0.4) * sstep(0.11, 0.04, bd) * 0.35 * (1.0 - bmask);

	// segments
	vec3 s = seg[si].rgb;
	if (si % 2 == 1) s *= 0.93;
	vec3 sc = mix(s * 1.18 + vec3(0.06), s * 0.86, sstep(0.15, R_seg, r));
	sc += vec3(1.0) * 0.10 * sstep(R_seg - 0.12, R_seg - 0.03, r);
	float dl = min(fs, 1.0 - fs) * seg_a * r;
	float sep = sstep(0.016 + aa, 0.016 - aa, dl);
	float sep_hi = sstep(0.030 + aa, 0.030 - aa, dl) - sep;
	sc = mix(sc, sc + vec3(0.18), sep_hi * 0.6);
	sc = mix(sc, ink.rgb, sep);
	// gloss (fixed light from top-left)
	float g = 1.0 - sstep(0.0, 0.62, length((p - vec2(-0.22, -0.34)) * vec2(1.0, 1.7)));
	sc += vec3(1.0) * g * 0.16;

	vec3 fc = r < R_seg ? sc : c;
	float outline_seg = sstep(0.016 + aa, 0.016 - aa, abs(r - R_seg));
	fc = mix(fc, ink.rgb, outline_seg);
	float outline_out = sstep(R_out - 0.018 - aa, R_out - 0.018 + aa, r);
	fc = mix(fc, ink.rgb, outline_out);

	// hub
	if (r < R_hub + 0.03) {
		float hk = clamp(0.5 + p.y / R_hub * 0.45, 0.0, 1.0);
		vec3 hc = rim_col(hk);
		hc += vec3(1.0) * 0.35 * (1.0 - sstep(0.0, R_hub * 0.6, length(p - vec2(-0.04, -0.05))));
		float hin = sstep(R_hub + aa, R_hub - aa, r);
		fc = mix(fc, ink.rgb, sstep(R_hub + 0.028 + aa, R_hub + 0.028 - aa, r));
		fc = mix(fc, hc, hin);
	}
	float inside = sstep(R_out + aa, R_out - aa, r);
	col.rgb = mix(col.rgb, fc, inside);
	col.a = max(col.a, inside);
	COLOR = col;
}
"""

var prizes: Array = AppConfig.SPIN_PRIZES
var angle := 0.0
var spinning := false

var _mat: ShaderMaterial
var _wheel: ColorRect
var _spinner: Control
var _pointer: Control
var _hub_icon: TextureRect
var _items: Array[Control] = []
var _last_seg := -1
var _bulbs := 0.0
var _ptr_tw: Tween
var _down := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	custom_minimum_size = Vector2(760, 800)


func _ready() -> void:
	var sh := Shader.new()
	sh.code = WHEEL_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = sh
	var cols := []
	for i in 8:
		cols.append(SEG_COLORS[i % SEG_COLORS.size()])
	_mat.set_shader_parameter("seg", cols)
	_mat.set_shader_parameter("n", float(prizes.size()))
	_wheel = ColorRect.new()
	_wheel.material = _mat
	_wheel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_wheel)
	_spinner = Control.new()
	_spinner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_spinner)
	for i in prizes.size():
		_items.append(_make_item(prizes[i]))
		_spinner.add_child(_items[i])
	_hub_icon = UIK.icon("star", 96)
	add_child(_hub_icon)
	_pointer = Pointer.new()
	add_child(_pointer)
	resized.connect(_layout)
	_layout()


func _make_item(p: Dictionary) -> Control:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size = Vector2(170, 190)
	var v := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(v)
	var t := str(p["type"])
	var amt := int(p["amount"])
	var txt := UIK.fmt(amt) if t == "coins" else "x%d" % amt
	v.add_child(UIK.label(txt, 50 if txt.length() <= 3 else 44, Color.WHITE))
	var ic := UIK.icon("coin" if t == "coins" else t, 92 if t == "coins" else 100)
	v.add_child(ic)
	return holder


func _layout() -> void:
	var d := minf(size.x, size.y - 40.0)
	var top := 40.0
	var rect := Rect2(Vector2((size.x - d) * 0.5, top), Vector2(d, d))
	_wheel.position = rect.position
	_wheel.size = rect.size
	_spinner.position = rect.position
	_spinner.size = rect.size
	_spinner.pivot_offset = rect.size * 0.5
	var n := prizes.size()
	var rad := d * 0.5 * 0.53
	for i in n:
		var it := _items[i]
		var th := (i + 0.5) * TAU / n
		var c := rect.size * 0.5 + Vector2(sin(th), -cos(th)) * rad
		it.position = c - it.size * 0.5
		it.pivot_offset = it.size * 0.5
		it.rotation = th
	_hub_icon.position = rect.position + rect.size * 0.5 - _hub_icon.custom_minimum_size * 0.5
	_hub_icon.size = _hub_icon.custom_minimum_size
	_hub_icon.pivot_offset = _hub_icon.size * 0.5
	_pointer.size = Vector2(120, 150)
	_pointer.position = Vector2(size.x * 0.5 - 60, top - 62)
	_pointer.pivot_offset = Vector2(60, 50)
	_set_angle(angle)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_bulbs += delta * (14.0 if spinning else 2.2)
	_mat.set_shader_parameter("bulbs_t", _bulbs)
	if not spinning:
		_hub_icon.rotation += delta * 0.6


func _set_angle(v: float) -> void:
	angle = v
	_mat.set_shader_parameter("rot", fmod(angle, TAU))
	_spinner.rotation = fmod(angle, TAU)
	var n := prizes.size()
	var seg := int(floor(fposmod(-angle, TAU) / (TAU / n)))
	if seg != _last_seg:
		if _last_seg != -1 and spinning:
			_tick()
		_last_seg = seg


func _tick() -> void:
	Audio.sfx("spin_tick", randf_range(0.96, 1.06), -2.0, 0.0)
	Haptics.tick()
	if _ptr_tw:
		_ptr_tw.kill()
	_pointer.rotation = -0.38
	_ptr_tw = _pointer.create_tween()
	_ptr_tw.tween_property(_pointer, "rotation", 0.0, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Index under the pointer right now.
func current_index() -> int:
	return int(floor(fposmod(-angle, TAU) / (TAU / prizes.size())))


## Weighted random prize index.
func pick() -> int:
	var total := 0.0
	for p in prizes:
		total += float(p["weight"])
	var r := randf() * total
	for i in prizes.size():
		r -= float(prizes[i]["weight"])
		if r <= 0.0:
			return i
	return prizes.size() - 1


func spin_to(index: int, duration: float = 4.8) -> void:
	if spinning:
		return
	spinning = true
	var seg := TAU / prizes.size()
	var local := (index + 0.5) * seg + randf_range(-0.3, 0.3) * seg
	var base := -local
	var final: float = base + TAU * ceilf((angle - base) / TAU) + TAU * 6.0
	var tw := create_tween()
	# little wind-up, then the long decelerating spin
	tw.tween_method(_set_angle, angle, angle - 0.18, 0.22).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_method(_set_angle, angle - 0.18, final, duration).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		spinning = false
		_angle_settle()
		finished.emit(index))


func _angle_settle() -> void:
	var tw := create_tween()
	tw.tween_property(_spinner, "scale", Vector2(1.03, 1.03), 0.1)
	tw.tween_property(_spinner, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var it := _items[current_index()]
	var t2 := it.create_tween()
	t2.tween_property(it, "scale", Vector2(1.35, 1.35), 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t2.tween_property(it, "scale", Vector2.ONE, 0.35).set_delay(0.4)


func item_global_center(i: int) -> Vector2:
	return _items[i].get_global_rect().get_center()


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		var c := _wheel.position + _wheel.size * 0.5
		var inside := (ev.position as Vector2).distance_to(c) < _wheel.size.x * 0.5
		if ev.pressed:
			_down = inside
		elif _down and inside:
			_down = false
			tapped.emit()
	elif ev is InputEventMouseMotion and _down and (ev as InputEventMouseMotion).relative.length() > 14.0:
		_down = false


## Red map-pin pointer with ink outline.
class Pointer extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _shape(grow: float) -> Array:
		var head := Vector2(60, 50)
		var r := 42.0 + grow
		var tip := Vector2(60, 140 + grow * 1.4)
		var a := 0.95
		var left := head + Vector2(-sin(a), cos(a)) * r
		var right := head + Vector2(sin(a), cos(a)) * r
		return [head, r, PackedVector2Array([left, tip, right])]

	func _draw() -> void:
		var o := _shape(7.0)
		draw_circle(o[0] + Vector2(0, 8), o[1], Color(0.03, 0.0, 0.1, 0.35))
		draw_colored_polygon(o[2], UIK.INK)
		draw_circle(o[0], o[1], UIK.INK, true, -1.0, true)
		var f := _shape(0.0)
		draw_colored_polygon(f[2], Color("e8263f"))
		draw_circle(f[0], f[1], Color("ff3d55"), true, -1.0, true)
		draw_circle(f[0] + Vector2(0, 6), f[1] * 0.78, Color("e8263f"), true, -1.0, true)
		draw_circle(f[0] + Vector2(-2, -4), f[1] * 0.74, Color("ff5a6e"), true, -1.0, true)
		draw_circle(f[0], 16.0, UIK.INK, true, -1.0, true)
		draw_circle(f[0], 11.0, Color("fff3b0"), true, -1.0, true)
		draw_circle(f[0] + Vector2(-16, -18), 9.0, Color(1, 1, 1, 0.75), true, -1.0, true)
