## Splash / boot screen (project main scene).
## Animated world background, a logo that assembles from bouncing Cubies, a candy loading bar that
## fills while the level pack, first level chunk, shaders and the next screen are warmed up.
extends Control

const MAIN := "res://scenes/main/main.tscn"
const ONBOARDING := "res://scenes/onboarding/onboarding.tscn"
const MIN_TIME := 2.2

const BAR_CODE := """
shader_type canvas_item;
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
uniform vec2 size = vec2(700.0, 48.0);
uniform float fill = 0.0;
uniform vec4 col_top : source_color = vec4(1.0, 0.94, 0.55, 1.0);
uniform vec4 col_bot : source_color = vec4(1.0, 0.62, 0.16, 1.0);
uniform vec4 edge : source_color = vec4(0.77, 0.36, 0.05, 1.0);
float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
void fragment() {
	vec2 p = UV * size;
	float w = max(size.y, size.x * clamp(fill, 0.0, 1.0));
	float r = size.y * 0.5;
	float d = sd_round_box(p - vec2(w * 0.5, r), vec2(w * 0.5, r), r);
	float inside = sstep(1.0, -1.0, d);
	vec3 col = mix(col_top.rgb, col_bot.rgb, sstep(0.1, 0.95, UV.y));
	float st = step(0.5, fract((p.x - p.y * 0.9 - TIME * 70.0) / (size.y * 1.1)));
	col = mix(col, col * 1.12 + vec3(0.06), st * 0.75);
	col = mix(col, edge.rgb, sstep(-6.0, -1.0, d) * 0.55 * step(0.5, UV.y));
	float gl = sstep(0.52, 0.3, UV.y) * sstep(0.08, 0.2, UV.y) * sstep(-2.0, -10.0, d);
	col = mix(col, vec3(1.0), gl * 0.42);
	COLOR = vec4(col, inside * step(0.002, fill));
}
"""

## (cells, colour, cell px, target centre in logo space, face, land delay)
const LOGO_CUBIES := [
	[[Vector2i(0, 0), Vector2i(1, 0)], 0, 92.0, Vector2(-300, -300), 1, 0.30],
	[[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], 5, 78.0, Vector2(310, -330), 0, 0.42],
	[[Vector2i(0, 0)], 2, 120.0, Vector2(10, -322), 5, 0.54],
	[[Vector2i(0, 0), Vector2i(0, 1)], 3, 88.0, Vector2(-430, 100), 0, 0.66],
	[[Vector2i(0, 0)], 1, 104.0, Vector2(430, 118), 1, 0.78],
]

var auto_continue := true   # tests can freeze the splash on screen

var _logo: Control
var _glow: TextureRect
var _bar_box: UIBox
var _bar_fill: ColorRect
var _bar_mat: ShaderMaterial
var _rider: CubieSprite
var _pct: Label
var _cubies: Array[CubieSprite] = []
var _elapsed := 0.0
var _shown := 0.0
var _work := 0.0
var _step := 0
var _next_path := ""
var _next_res: Resource
var _leaving := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Audio.music("music_home")
	_next_path = MAIN if bool(Save.d.get("onboarded", false)) else ONBOARDING
	if not ResourceLoader.exists(_next_path):
		_next_path = ONBOARDING
	_build_warmup()
	add_child(UIK.screen_background(1))
	_build_logo()
	_build_bottom()
	resized.connect(_layout)
	_layout()
	_animate_in()


# ---------------------------------------------------------------- build

func _build_warmup() -> void:
	# Tiny items hidden behind the background so the GL shaders compile during the splash.
	for sh in ["res://assets/shaders/tray.gdshader", "res://assets/shaders/portal.gdshader"]:
		if not ResourceLoader.exists(sh):
			continue
		var r := ColorRect.new()
		r.size = Vector2(4, 4)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m := ShaderMaterial.new()
		m.shader = load(sh)
		r.material = m
		add_child(r)


func _build_logo() -> void:
	_glow = TextureRect.new()
	_glow.texture = load("res://assets/textures/soft_circle.png")
	_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glow.stretch_mode = TextureRect.STRETCH_SCALE
	_glow.size = Vector2(1300, 1300)
	_glow.pivot_offset = _glow.size * 0.5
	_glow.modulate = Color(1.0, 0.8, 0.45, 0.0)
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_glow)

	_logo = Control.new()
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_logo)
	# title letters: two stacked words, each letter drops in on its own
	_word("Cubie", Vector2(0, -132), 0.0)
	_word("Gates", Vector2(0, 92), 0.22)
	for spec in LOGO_CUBIES:
		var c := CubieSprite.new()
		c.cells = spec[0]
		c.color_idx = spec[1]
		var bw := 1
		var bh := 1
		for v in spec[0]:
			bw = maxi(bw, v.x + 1)
			bh = maxi(bh, v.y + 1)
		var cs: float = spec[2]
		c.pad = 0.45
		c.size = Vector2(bw + 0.9, bh + 0.9) * cs
		c.position = (spec[3] as Vector2) - c.size * 0.5
		c.face_mode = spec[4]
		c.set_meta("land", spec[5])
		c.set_meta("home", c.position)
		c.visible = false
		_logo.add_child(c)
		c.pivot_offset = Vector2(c.size.x * 0.5, c.size.y - 0.45 * cs)
		_cubies.append(c)
	# twinkling sparkles around the title
	for spot in [Vector2(-360, -190), Vector2(380, -170), Vector2(-250, 230), Vector2(300, 250), Vector2(150, -360), Vector2(-120, 380)]:
		var sp := TextureRect.new()
		sp.texture = load("res://assets/textures/sparkle.png")
		sp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sp.size = Vector2(80, 80) * randf_range(0.7, 1.1)
		sp.pivot_offset = sp.size * 0.5
		sp.position = spot - sp.size * 0.5
		sp.modulate = Color(1.0, 0.95, 0.7, 0.0)
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sp.add_to_group("splash_sparkles")
		_logo.add_child(sp)
	# tagline ribbon
	var rib := UIK.box("pink", 44, 0)
	rib.pad = Vector4(54, 12, 54, 14)
	rib.lip = 10
	rib.add_child(UIK.label(AppConfig.TAGLINE, 66))
	rib.name = "Ribbon"
	_logo.add_child(rib)
	rib.size = rib.get_combined_minimum_size()
	rib.position = Vector2(-rib.size.x * 0.5, 300)
	rib.pivot_offset = rib.size * 0.5
	rib.rotation = deg_to_rad(-2.5)
	rib.modulate.a = 0.0


func _word(text: String, center: Vector2, delay: float) -> void:
	var px := 212
	var ls := UIK.settings(px, UIK.GOLD, "title", 34)
	var widths: Array[float] = []
	var total := 0.0
	for ch in text:
		var w := UIK.TITLE_FONT.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		widths.append(w)
		total += w
	var x := center.x - total * 0.5
	var i := 0
	for ch in text:
		var l := Label.new()
		l.text = ch
		l.label_settings = ls
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.size = Vector2(widths[i] + 40, px * 1.3)
		l.position = Vector2(x - 20, center.y - l.size.y * 0.5)
		l.pivot_offset = Vector2(l.size.x * 0.5, l.size.y * 0.8)
		l.set_meta("home", l.position)
		l.set_meta("delay", delay + i * 0.055)
		l.set_meta("from", -230.0 if center.y < 0.0 else 230.0)
		l.set_meta("tilt", deg_to_rad([-5.0, 3.0, -2.0, 4.0, -3.0][i % 5]))
		l.modulate.a = 0.0
		l.add_to_group("splash_letters")
		_logo.add_child(l)
		x += widths[i]
		i += 1


func _build_bottom() -> void:
	_bar_box = UIK.box("night", 40, 10)
	_bar_box.lip = 8
	_bar_box.custom_minimum_size = Vector2(760, 80)
	_bar_box.size = Vector2(760, 80)
	add_child(_bar_box)
	_bar_fill = ColorRect.new()
	_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = BAR_CODE
	_bar_mat = ShaderMaterial.new()
	_bar_mat.shader = sh
	_bar_fill.material = _bar_mat
	_bar_fill.resized.connect(func(): _bar_mat.set_shader_parameter("size", _bar_fill.size))
	_bar_box.add_child(_bar_fill)

	_rider = CubieSprite.new()
	_rider.color_idx = 4
	_rider.face_mode = 1
	_rider.size = Vector2(96, 96)
	_rider.pivot_offset = Vector2(48, 86)
	add_child(_rider)

	_pct = UIK.label("Loading 0%", 40, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_CENTER, 8)
	_pct.size = Vector2(600, 60)
	add_child(_pct)

	var studio := UIK.label(AppConfig.STUDIO, 42, Color(1, 1, 1, 0.85), "title", HORIZONTAL_ALIGNMENT_CENTER, 7)
	studio.name = "Studio"
	studio.size = Vector2(600, 60)
	add_child(studio)
	for n in [_bar_box, _rider, _pct, studio]:
		(n as CanvasItem).modulate.a = 0.0


func _layout() -> void:
	var vp := size
	var ins := UIK.safe_insets(get_viewport())
	var logo_c := Vector2(vp.x * 0.5, clampf(vp.y * 0.43, 620.0, vp.y - 960.0))
	_logo.position = logo_c
	var s := minf(1.0, (vp.x - 40.0) / 1000.0)
	_logo.scale = Vector2(s, s)
	_glow.position = logo_c - _glow.size * 0.5
	var bar_y := vp.y - ins.y - 440.0
	_bar_box.position = Vector2((vp.x - _bar_box.size.x) * 0.5, bar_y)
	_pct.position = Vector2((vp.x - _pct.size.x) * 0.5, bar_y + 104.0)
	var studio := get_node("Studio") as Control
	studio.position = Vector2((vp.x - studio.size.x) * 0.5, vp.y - ins.y - 110.0)
	_place_rider()


func _place_rider() -> void:
	var inner := _bar_fill.size
	var x := _bar_box.position.x + _bar_fill.position.x + maxf(inner.y, inner.x * _shown)
	_rider.position = Vector2(x - _rider.size.x * 0.5 - 6.0, _bar_box.position.y - _rider.size.y + 26.0)


# ---------------------------------------------------------------- animation

func _animate_in() -> void:
	var gt := create_tween().set_parallel(true)
	gt.tween_property(_glow, "modulate:a", 0.32, 0.6)
	gt.tween_property(_glow, "scale", Vector2(1.06, 1.06), 1.2).from(Vector2(0.6, 0.6)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	for l in get_tree().get_nodes_in_group("splash_letters"):
		_drop_letter(l as Label)
	for c in _cubies:
		_drop_cubie(c)
	var rib := _logo.get_node("Ribbon") as Control
	var rt := create_tween().set_parallel(true)
	rt.tween_property(rib, "modulate:a", 1.0, 0.15).set_delay(0.95)
	rt.tween_property(rib, "scale", Vector2.ONE, 0.5).from(Vector2(0.2, 0.2)).set_delay(0.95).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var bt := create_tween().set_parallel(true)
	for n in [_bar_box, _pct, _rider, get_node("Studio")]:
		bt.tween_property(n, "modulate:a", 1.0, 0.3).set_delay(0.35)
	var k := 0
	for sp in get_tree().get_nodes_in_group("splash_sparkles"):
		var st := create_tween().set_loops()
		st.tween_interval(0.9 + k * 0.23)
		st.tween_property(sp, "modulate:a", 1.0, 0.2)
		st.parallel().tween_property(sp, "scale", Vector2.ONE, 0.3).from(Vector2(0.1, 0.1)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		st.parallel().tween_property(sp, "rotation", 0.9, 0.55).from(0.0)
		st.tween_property(sp, "modulate:a", 0.0, 0.3)
		st.parallel().tween_property(sp, "scale", Vector2(0.3, 0.3), 0.3)
		st.tween_interval(0.5 + randf() * 0.6)
		k += 1
	# gentle idle sway of the whole logo once assembled
	var sway := create_tween().set_loops()
	sway.tween_interval(1.2)
	sway.tween_property(_logo, "rotation", deg_to_rad(1.2), 1.1).set_trans(Tween.TRANS_SINE)
	sway.tween_property(_logo, "rotation", deg_to_rad(-1.2), 1.1).set_trans(Tween.TRANS_SINE)


func _drop_letter(l: Label) -> void:
	var home: Vector2 = l.get_meta("home")
	var d: float = l.get_meta("delay")
	# top word drops from above, bottom word jumps up from below, so they never cross
	l.position = home + Vector2(0, float(l.get_meta("from")))
	l.rotation = float(l.get_meta("tilt")) * 3.0
	var tw := create_tween()
	tw.tween_interval(d)
	tw.tween_property(l, "modulate:a", 1.0, 0.08)
	tw.parallel().tween_property(l, "position", home, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(l, "rotation", float(l.get_meta("tilt")), 0.3)
	tw.tween_property(l, "scale", Vector2(1.22, 0.78), 0.06)
	tw.tween_property(l, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _drop_cubie(c: CubieSprite) -> void:
	var home: Vector2 = c.get_meta("home")
	var t: float = c.get_meta("land")
	var fall := 0.36
	c.position = home - Vector2(0, 1500)
	c.rotation = randf_range(-0.5, 0.5)
	var tw := create_tween()
	tw.tween_interval(maxf(0.0, t - fall))
	tw.tween_callback(func(): c.visible = true)
	tw.tween_property(c, "position", home, fall).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(c, "rotation", randf_range(-0.12, 0.12), fall)
	tw.tween_callback(func():
		Audio.sfx("cubie_drop", randf_range(0.9, 1.2), -5.0)
		_shake(_logo, 8.0))
	tw.tween_property(c, "scale", Vector2(1.3, 0.7), 0.07)
	tw.tween_property(c, "scale", Vector2(0.9, 1.14), 0.1)
	tw.tween_property(c, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	# idle hop loop afterwards
	tw.tween_interval(0.5 + randf() * 0.6)
	tw.tween_callback(func(): _idle_hop(c, home))


func _idle_hop(c: CubieSprite, home: Vector2) -> void:
	if not is_inside_tree():
		return
	var tw := create_tween()
	tw.tween_property(c, "position", home - Vector2(0, 46), 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "position", home, 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func(): c.bounce(0.7))
	tw.tween_interval(randf_range(0.8, 1.6))
	tw.tween_callback(func(): _idle_hop(c, home))


func _shake(n: Control, amt: float) -> void:
	var base := n.position
	var tw := create_tween()
	tw.tween_property(n, "position", base + Vector2(0, amt), 0.04)
	tw.tween_property(n, "position", base, 0.12).set_trans(Tween.TRANS_SINE)


# ---------------------------------------------------------------- loading

func _process(delta: float) -> void:
	_elapsed += delta
	_do_work_step()
	var time_p := clampf(_elapsed / (MIN_TIME - 0.25), 0.0, 1.0)
	var target := minf(time_p, _work)
	_shown = move_toward(_shown, target, delta * 1.6)
	_bar_mat.set_shader_parameter("fill", _shown)
	_pct.text = "Loading %d%%" % int(round(_shown * 100.0))
	_place_rider()
	_rider.rotation = sin(_elapsed * 14.0) * 0.08 * (1.0 if _shown < 1.0 else 0.0)
	if _shown >= 1.0 and _elapsed >= MIN_TIME and not _leaving and auto_continue:
		_leaving = true
		_rider.bounce(1.0)
		Router.goto(_next_path)


## One slice of warm-up work per frame so the bar animates smoothly.
func _do_work_step() -> void:
	match _step:
		0:
			_work = 0.1
		1:
			var n := Levels.count()   # forces the level pack into memory
			if n <= 0:
				push_warning("Splash: level pack reports 0 levels")
			_work = 0.35
		2:
			var lv := clampi(Save.unlocked(), 1, maxi(1, Levels.count()))
			Levels.get_level(lv)      # decompress the chunk the player will open first
			_work = 0.5
		3:
			for p in ["res://assets/shaders/cubie.gdshader", "res://assets/shaders/tray.gdshader",
					"res://assets/shaders/portal.gdshader", "res://assets/textures/confetti.png",
					"res://assets/textures/star_particle.png", "res://assets/textures/sparkle.png"]:
				if ResourceLoader.exists(p):
					load(p)
			_work = 0.6
		4:
			if ResourceLoader.load_threaded_request(_next_path) != OK:
				_work = 1.0
				_step = 99
				return
			_work = 0.65
		5:
			var prog := []
			var st := ResourceLoader.load_threaded_get_status(_next_path, prog)
			if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
				_work = 0.65 + 0.35 * float(prog[0] if not prog.is_empty() else 0.0)
				return   # stay on this step
			if st == ResourceLoader.THREAD_LOAD_LOADED:
				_next_res = ResourceLoader.load_threaded_get(_next_path)
			_work = 1.0
		_:
			return
	_step += 1
