## First-run onboarding: 4 swipeable pages, page dots and a big Next button (no skip, by design).
## Router.params {"replay": true} = opened from Settings ("How to Play"): finishing returns to Settings.
extends Control

const GAME := "res://scenes/game/game.tscn"
const SETTINGS := "res://scenes/settings/settings.tscn"
const PAGE_WORLDS := [0, 1, 2, 4]   # background palette per page (Skins.WORLDS index)

const COPY := [
	["Meet the Cubies!", "These jelly friends are stuck in a toy box. Help every Cubie find its way home!"],
	["Slide them out", "Drag a Cubie to the gate of the same colour. Pop, it's free!"],
	["Beat the clock", "Clear the tray before time runs out. Be quick to earn up to 3 stars!"],
	["Coins & gifts", "Earn coins, unlock fun themes and grab a free gift every day!"],
]

var start_page := 0   # tests may open a page directly

var _replay := false
var _page := 0
var _pages: Array[Page] = []
var _bg: BgLayer
var _bg_mat: ShaderMaterial
var _bg_tw: Tween
var _pager: Control
var _track: Control
var _track_tw: Tween
var _dots: Array[Panel] = []
var _next: GameButton
var _finishing := false
# swipe state
var _press := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _drag_dx := 0.0
var _last_x := 0.0
var _vel := 0.0


## One onboarding page: art stage on top, title and text below. Tweens/timers started for the
## page's looping demo are tracked so they stop when the page is left.
class Page extends Control:
	var index := 0
	var stage: Control
	var art: Control
	var title: Label
	var body: Label
	var loops: Array = []

	func keep(o: Object) -> Object:
		loops.append(o)
		return o

	func stop_loops() -> void:
		for o in loops:
			if o is Tween and (o as Tween).is_valid():
				(o as Tween).kill()
			elif o is Node and is_instance_valid(o):
				(o as Node).queue_free()
		loops.clear()


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_replay = bool(Router.params.get("replay", false))
	Audio.music("music_home")
	_bg = UIK.screen_background(PAGE_WORLDS[0] * 100 + 1)
	_bg_mat = _bg.mat
	add_child(_bg)
	_build()
	_page = clampi(start_page, 0, COPY.size() - 1)
	_apply_world(_page, true)
	await get_tree().process_frame
	_layout_pages()
	_track.position.x = -_page * _pager.size.x
	_update_chrome(true)
	_enter_page(_page)


# ---------------------------------------------------------------- build

func _build() -> void:
	var ins := UIK.safe_insets(get_viewport())
	var m := UIK.margin(0, int(ins.x) + 40, 0, int(ins.y) + 70)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var col := UIK.vbox(0)
	m.add_child(col)

	_pager = Control.new()
	_pager.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pager.mouse_filter = Control.MOUSE_FILTER_STOP
	_pager.clip_contents = true
	_pager.gui_input.connect(_on_pager_input)
	_pager.resized.connect(_layout_pages)
	col.add_child(_pager)
	_track = Control.new()
	_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pager.add_child(_track)
	for i in COPY.size():
		var p := _make_page(i)
		_track.add_child(p)
		_pages.append(p)
	_build_art_meet(_pages[0])
	_build_art_slide(_pages[1])
	_build_art_clock(_pages[2])
	_build_art_gifts(_pages[3])

	col.add_child(UIK.spacer(36))
	var dots := UIK.hbox(18, BoxContainer.ALIGNMENT_CENTER)
	for i in COPY.size():
		var d := Panel.new()
		d.custom_minimum_size = Vector2(30, 30)
		d.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(15)
		sb.set_border_width_all(4)
		sb.border_color = UIK.INK
		sb.bg_color = Color(1, 1, 1, 0.55)
		d.add_theme_stylebox_override("panel", sb)
		dots.add_child(d)
		_dots.append(d)
	col.add_child(dots)
	col.add_child(UIK.spacer(44))
	_next = UIK.button("Next", "green", Vector2(660, 160), "", 62)
	_next.pressed.connect(_on_next)
	col.add_child(_next)


func _make_page(i: int) -> Page:
	var p := Page.new()
	p.index = i
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var v := UIK.vbox(18)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.add_child(v)
	p.stage = Control.new()
	p.stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.stage.custom_minimum_size = Vector2(0, 560)
	v.add_child(p.stage)
	p.art = Control.new()
	p.art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.stage.add_child(p.art)
	p.stage.resized.connect(func():
		p.art.position = p.stage.size * 0.5
		var s := clampf(minf(p.stage.size.x / 1040.0, p.stage.size.y / 1060.0), 0.5, 1.15)
		p.art.scale = Vector2(s, s))
	p.title = UIK.label(COPY[i][0], 104, UIK.GOLD)
	v.add_child(p.title)
	p.body = UIK.label(COPY[i][1], 48, Color.WHITE, "body", HORIZONTAL_ALIGNMENT_CENTER, 0)
	p.body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	p.body.label_settings = _body_settings()
	p.body.custom_minimum_size = Vector2(880, 0)
	p.body.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(p.body)
	v.add_child(UIK.spacer(10))
	return p


func _body_settings() -> LabelSettings:
	var fv := FontVariation.new()
	fv.base_font = UIK.BODY_FONT
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 600}
	var s := LabelSettings.new()
	s.font = fv
	s.font_size = 48
	s.font_color = Color.WHITE
	s.line_spacing = 2
	s.outline_size = 11
	s.outline_color = Color(0.106, 0.071, 0.251, 0.92)
	s.shadow_color = Color(0.06, 0.02, 0.18, 0.4)
	s.shadow_offset = Vector2(0, 5)
	s.shadow_size = 2
	return s


func _layout_pages() -> void:
	var w := _pager.size.x
	for p in _pages:
		p.size = _pager.size
		p.position = Vector2(p.index * w, 0)
	if not _dragging and (_track_tw == null or not _track_tw.is_running()):
		_track.position.x = -_page * w


# ---------------------------------------------------------------- helpers

static func _cubie(cells: Array, color: int, cs: float, face: int = 0, pad: float = 0.42) -> CubieSprite:
	var c := CubieSprite.new()
	c.pad = pad
	c.cells = cells
	c.color_idx = color
	c.face_mode = face
	var bw := 1
	var bh := 1
	for v in cells:
		bw = maxi(bw, (v as Vector2i).x + 1)
		bh = maxi(bh, (v as Vector2i).y + 1)
	c.size = Vector2(bw + pad * 2.0, bh + pad * 2.0) * cs
	c.pivot_offset = Vector2(c.size.x * 0.5, c.size.y - pad * cs)
	c.set_meta("cs", cs)
	return c


## Places a control so its centre sits at `p` (art space) and remembers that spot.
static func _at(c: Control, p: Vector2) -> Control:
	c.position = p - c.size * 0.5
	c.set_meta("home", c.position)
	return c


static func _tex(path: String, px: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = load(path)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.size = Vector2(px, px)
	t.pivot_offset = t.size * 0.5
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t


static func _icon(icon_name: String, px: float) -> TextureRect:
	var t := UIK.icon(icon_name, px)
	t.size = Vector2(px, px)
	t.pivot_offset = t.size * 0.5
	return t


func _glow(parent: Control, p: Vector2, px: float, col: Color) -> TextureRect:
	var g := _tex("res://assets/textures/soft_circle.png", px)
	g.modulate = col
	parent.add_child(g)
	_at(g, p)
	return g


## Sparkles that twinkle forever on a page's art layer.
func _twinkles(p: Page, spots: Array) -> void:
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.art.add_child(holder)
	var i := 0
	for spot in spots:
		var s := _tex("res://assets/textures/sparkle.png", randf_range(56, 84))
		s.modulate = Color(1.0, 0.95, 0.7, 0.0)
		holder.add_child(s)
		_at(s, spot)
		var tw := s.create_tween().set_loops()
		tw.tween_interval(0.3 + i * 0.37)
		tw.tween_property(s, "modulate:a", 0.95, 0.25)
		tw.parallel().tween_property(s, "scale", Vector2.ONE, 0.35).from(Vector2(0.2, 0.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(s, "rotation", 0.8, 0.6).from(0.0)
		tw.tween_property(s, "modulate:a", 0.0, 0.35)
		tw.parallel().tween_property(s, "scale", Vector2(0.3, 0.3), 0.35)
		tw.tween_interval(1.1)
		i += 1


func _is_current(p: Page) -> bool:
	return p.index == _page and is_inside_tree()


func _sfx(p: Page, sfx_name: String, pitch: float = 1.0, vol: float = -6.0) -> void:
	if _is_current(p) and not _dragging:
		Audio.sfx(sfx_name, pitch, vol)


func _burst(parent: Control, p: Vector2, col: Color, big: float = 1.0) -> void:
	var ring := _tex("res://assets/textures/ring.png", 120)
	ring.modulate = col
	parent.add_child(ring)
	_at(ring, p)
	var tw := ring.create_tween().set_parallel(true)
	tw.tween_property(ring, "scale", Vector2(3.0, 3.0) * big, 0.45).from(Vector2(0.3, 0.3)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(ring, "modulate:a", 0.0, 0.45).from(0.95)
	tw.chain().tween_callback(ring.queue_free)
	for i in 7:
		var s := _tex("res://assets/textures/sparkle.png", 64)
		s.modulate = col.lightened(0.4)
		parent.add_child(s)
		_at(s, p)
		var a := TAU * i / 7.0 + randf() * 0.4
		var d := randf_range(120, 190) * big
		var st := s.create_tween().set_parallel(true)
		st.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * d, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		st.tween_property(s, "rotation", randf_range(-3, 3), 0.5)
		st.tween_property(s, "scale", Vector2(0.2, 0.2), 0.5).from(Vector2(1.1, 1.1))
		st.tween_property(s, "modulate:a", 0.0, 0.25).set_delay(0.25)
		st.chain().tween_callback(s.queue_free)


# ---------------------------------------------------------------- page 1: meet the cubies

func _build_art_meet(p: Page) -> void:
	var a := p.art
	_glow(a, Vector2(0, -60), 1150, Color(1.0, 0.85, 0.5, 0.28))
	_twinkles(p, [Vector2(-420, -330), Vector2(400, -280), Vector2(-120, -420), Vector2(450, 60), Vector2(-460, 40)])
	var stage := UIK.box("purple", 60, 0)
	stage.lip = 18
	stage.size = Vector2(900, 110)
	stage.name = "Stage"
	a.add_child(stage)
	_at(stage, Vector2(0, 272))
	# ground row: (cells, colour, cs, face, x)
	var ground := [
		[[Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], 3, 118.0, 0, -300.0],
		[[Vector2i(0, 0)], 2, 236.0, 5, 0.0],
		[[Vector2i(0, 0), Vector2i(0, 1)], 5, 122.0, 1, 300.0],
	]
	var floor_y := 222.0
	var cubies: Array = []
	for g in ground:
		var c := _cubie(g[0], g[1], g[2], g[3], 0.1)
		c.set_param("shadow", 0.0)   # soft contact shadow on the stage instead
		var body_w: float = c.size.x - 2.0 * c.pad * c.get_meta("cs")
		var sh := _tex("res://assets/textures/soft_circle.png", 100)
		sh.stretch_mode = TextureRect.STRETCH_SCALE
		sh.size = Vector2(body_w * 1.3, 56)
		sh.pivot_offset = sh.size * 0.5
		sh.modulate = Color(0.08, 0.02, 0.2, 0.0)
		a.add_child(sh)
		_at(sh, Vector2(g[4], floor_y + 14))
		c.set_meta("shadow_node", sh)
		a.add_child(c)
		var body_h: float = c.size.y - 2.0 * c.pad * c.get_meta("cs")
		_at(c, Vector2(g[4], floor_y - body_h * 0.5))
		cubies.append(c)
	# riders stacked on the outer cubies (children, so they ride along when the base hops)
	var riders := [[0, [Vector2i(0, 0), Vector2i(1, 0)], 0, 104.0, 1], [2, [Vector2i(0, 0)], 6, 112.0, 0], [1, [Vector2i(0, 0)], 7, 92.0, 3]]
	for r in riders:
		var base: CubieSprite = cubies[r[0]]
		var c := _cubie(r[1], r[2], r[3], r[4], 0.1)
		c.set_param("shadow", 0.0)
		base.add_child(c)
		var bcs: float = base.get_meta("cs")
		var top := base.pad * bcs   # top of the base body in its local space
		var body_h: float = c.size.y - 2.0 * c.pad * c.get_meta("cs")
		_at(c, Vector2(base.size.x * 0.5, top - body_h * 0.5 + 6.0))
		c.set_meta("rider", true)
		cubies.append(c)
	p.set_meta("cubies", cubies)


func _enter_meet(p: Page) -> void:
	var cubies: Array = p.get_meta("cubies")
	var i := 0
	for c in cubies:
		var cs: CubieSprite = c
		var home: Vector2 = cs.get_meta("home")
		cs.rotation = 0.0
		cs.scale = Vector2.ONE
		if cs.has_meta("shadow_node"):
			var shn: Control = cs.get_meta("shadow_node")
			shn.scale = Vector2(0.2, 0.2)
			shn.modulate.a = 0.0
			var st: Tween = p.keep(shn.create_tween().set_parallel(true))
			st.tween_property(shn, "scale", Vector2.ONE, 0.34).set_delay(0.08 + i * 0.09).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			st.tween_property(shn, "modulate:a", 0.5, 0.34).set_delay(0.08 + i * 0.09)
		cs.position = home - Vector2(0, 900 if not cs.has_meta("rider") else 500)
		cs.modulate.a = 0.0
		var d := 0.08 + i * 0.09
		var tw: Tween = p.keep(cs.create_tween())
		tw.tween_interval(d)
		tw.tween_property(cs, "modulate:a", 1.0, 0.06)
		tw.parallel().tween_property(cs, "position", home, 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func(): _sfx(p, "cubie_drop", randf_range(0.95, 1.25), -9.0))
		tw.tween_property(cs, "scale", Vector2(1.28, 0.74), 0.07)
		tw.tween_property(cs, "scale", Vector2(0.92, 1.1), 0.1)
		tw.tween_property(cs, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		i += 1
	# idle: everyone hops in a wave, the hero rocks side to side (waving)
	var hero: CubieSprite = cubies[1]
	var wave: Tween = p.keep(hero.create_tween().set_loops())
	wave.tween_interval(1.3)
	wave.tween_property(hero, "rotation", deg_to_rad(9), 0.22).set_trans(Tween.TRANS_SINE)
	wave.tween_property(hero, "rotation", deg_to_rad(-9), 0.3).set_trans(Tween.TRANS_SINE)
	wave.tween_property(hero, "rotation", deg_to_rad(7), 0.28).set_trans(Tween.TRANS_SINE)
	wave.tween_property(hero, "rotation", 0.0, 0.25).set_trans(Tween.TRANS_SINE)
	var order := [0, 3, 2, 4, 1, 5]
	for k in order.size():
		var c: CubieSprite = cubies[order[k]]
		var home: Vector2 = c.get_meta("home")
		var h := 70.0 if c.has_meta("rider") else 40.0
		var hop: Tween = p.keep(c.create_tween().set_loops())
		hop.tween_interval(1.2 + k * 0.16)
		hop.tween_property(c, "scale", Vector2(1.14, 0.86), 0.08)
		hop.tween_callback(func(): c.face_mode = 5)
		hop.tween_property(c, "position", home - Vector2(0, h), 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		hop.parallel().tween_property(c, "scale", Vector2(0.92, 1.1), 0.12)
		if c.has_meta("shadow_node"):
			hop.parallel().tween_property(c.get_meta("shadow_node"), "scale", Vector2(0.7, 0.7), 0.2)
		hop.tween_property(c, "position", home, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		hop.parallel().tween_property(c, "scale", Vector2.ONE, 0.18)
		if c.has_meta("shadow_node"):
			hop.parallel().tween_property(c.get_meta("shadow_node"), "scale", Vector2.ONE, 0.18)
		hop.tween_property(c, "scale", Vector2(1.16, 0.86), 0.06)
		hop.tween_property(c, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		hop.tween_callback(func(): c.face_mode = [0, 1, 0, 1, 5, 0][k])
		hop.tween_interval(1.6 - k * 0.16)


# ---------------------------------------------------------------- page 2: slide them out

const T_COLS := 4
const T_ROWS := 3
const T_CS := 168.0
const T_PAD := 0.6


func _cell(x: float, y: float) -> Vector2:
	var origin := -Vector2(T_COLS, T_ROWS) * T_CS * 0.5
	return origin + Vector2(x, y) * T_CS


func _build_art_slide(p: Page) -> void:
	var a := p.art
	_glow(a, Vector2(0, 0), 1200, Color(0.6, 1.0, 0.95, 0.22))
	var tray := ColorRect.new()
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/tray.gdshader")
	var img := Image.create(T_COLS, T_ROWS, false, Image.FORMAT_R8)
	img.fill(Color.WHITE)
	m.set_shader_parameter("grid", ImageTexture.create_from_image(img))
	m.set_shader_parameter("cells", Vector2(T_COLS, T_ROWS))
	m.set_shader_parameter("pad", T_PAD)
	Skins.apply_tray(m)
	tray.material = m
	tray.size = (Vector2(T_COLS, T_ROWS) + Vector2(T_PAD, T_PAD) * 2.0) * T_CS
	a.add_child(tray)
	_at(tray, Vector2.ZERO)
	# gates: (colour, side, index, length)
	var gates := {}
	for g in [[5, "right", 1, 1], [0, "top", 2, 1], [3, "bottom", 0, 2], [2, "left", 0, 1]]:
		gates[g[0]] = _gate(a, g[0], g[1], g[2], g[3])
	p.set_meta("gates", gates)
	# cubies on the tray: yellow and green just sit there, blue and red escape in the loop
	var yellow := _cubie([Vector2i(0, 0)], 2, T_CS, 0, 0.3)
	a.add_child(yellow)
	_at(yellow, _cell(0.5, 0.5))
	var green := _cubie([Vector2i(0, 0), Vector2i(1, 0)], 3, T_CS, 4, 0.3)
	a.add_child(green)
	_at(green, _cell(1.0, 2.5))
	var blue := _cubie([Vector2i(0, 0), Vector2i(1, 0)], 5, T_CS, 0, 0.3)
	a.add_child(blue)
	_at(blue, _cell(1.0, 1.5))
	var red := _cubie([Vector2i(0, 0)], 0, T_CS, 1, 0.3)
	a.add_child(red)
	_at(red, _cell(2.5, 2.5))
	p.set_meta("movers", [blue, red])
	p.set_meta("statics", [yellow, green])
	# touch indicator
	var finger := Control.new()
	finger.size = Vector2(150, 150)
	finger.pivot_offset = finger.size * 0.5
	finger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := _tex("res://assets/textures/soft_circle.png", 150)
	fill.modulate = Color(1, 1, 1, 0.8)
	finger.add_child(fill)
	var ring := _tex("res://assets/textures/ring.png", 150)
	ring.modulate = Color(1, 0.95, 0.6, 1)
	finger.add_child(ring)
	finger.modulate.a = 0.0
	a.add_child(finger)
	p.set_meta("finger", finger)


func _gate(a: Control, color: int, side: String, idx: int, length: int) -> ColorRect:
	var g := ColorRect.new()
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/shaders/portal.gdshader")
	var pal := Skins.palette(color)
	m.set_shader_parameter("color", pal[0])
	m.set_shader_parameter("light", pal[1])
	m.set_shader_parameter("dark", pal[2])
	m.set_shader_parameter("length_cells", float(length))
	m.set_shader_parameter("depth", 0.55)
	g.material = m
	g.size = Vector2(length + 0.5, 0.55 + 0.5) * T_CS
	g.pivot_offset = g.size * 0.5
	var c := Vector2.ZERO
	var off := 0.2
	match side:
		"right":
			c = _cell(T_COLS + off, idx + length * 0.5)
			g.rotation = -PI * 0.5
		"left":
			c = _cell(-off, idx + length * 0.5)
			g.rotation = PI * 0.5
		"top":
			c = _cell(idx + length * 0.5, -off)
			g.rotation = PI
		"bottom":
			c = _cell(idx + length * 0.5, T_ROWS + off)
	a.add_child(g)
	_at(g, c)
	return g


func _enter_slide(p: Page) -> void:
	for c in (p.get_meta("statics") as Array) + (p.get_meta("movers") as Array):
		var cs: CubieSprite = c
		cs.position = cs.get_meta("home")
		UIK.pop_in(cs, 0.1 + randf() * 0.2, 0.3)
	var blue: CubieSprite = p.get_meta("movers")[0]
	var red: CubieSprite = p.get_meta("movers")[1]
	var finger: Control = p.get_meta("finger")
	finger.modulate.a = 0.0
	var gates: Dictionary = p.get_meta("gates")
	var tw: Tween = p.keep(create_tween().set_loops())
	tw.tween_interval(0.9)
	_slide_step(p, tw, blue, finger, Vector2(T_CS * 2.0, 0), gates[5], 5)
	tw.tween_interval(0.35)
	_slide_step(p, tw, red, finger, Vector2(0, -T_CS * 2.0), gates[0], 0)
	tw.tween_interval(0.9)
	# reset: movers pop back home
	for c in [blue, red]:
		var cs: CubieSprite = c
		tw.tween_callback(func():
			cs.position = cs.get_meta("home")
			cs.rotation = 0.0
			cs.face_mode = 0 if cs == blue else 1
			UIK.pop_in(cs, 0.0, 0.3))
		tw.tween_interval(0.12)
	tw.tween_interval(0.5)


## Appends one "touch, drag to the gate, pop" sequence to the loop tween.
func _slide_step(p: Page, tw: Tween, c: CubieSprite, finger: Control, to_edge: Vector2, gate: ColorRect, color: int) -> void:
	var home: Vector2 = c.get_meta("home")
	var dir := to_edge.normalized()
	var centre := home + c.size * 0.5
	var f_from := centre - finger.size * 0.5 + Vector2(20, 30)
	tw.tween_callback(func():
		finger.position = f_from
		finger.scale = Vector2(1.4, 1.4)
		c.face_mode = 3)
	tw.tween_property(finger, "modulate:a", 1.0, 0.15)
	tw.parallel().tween_property(finger, "scale", Vector2(0.85, 0.85), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): c.bounce(0.5))
	tw.tween_interval(0.15)
	# slide to the edge
	tw.tween_property(c, "position", home + to_edge, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(finger, "position", f_from + to_edge, 0.36).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func():
		c.face_mode = 5
		_sfx(p, "portal_exit", 1.0, -8.0)
		var m := gate.material as ShaderMaterial
		var gt := gate.create_tween()
		gt.tween_method(func(v): m.set_shader_parameter("pulse", v), 1.0, 0.0, 0.5))
	# dive into the gate
	tw.tween_property(c, "position", home + to_edge + dir * T_CS * 0.9, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(c, "scale", Vector2(0.25, 0.25), 0.18)
	tw.parallel().tween_property(c, "modulate:a", 0.0, 0.18)
	tw.parallel().tween_property(finger, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func():
		var gc := gate.position + gate.size * 0.5
		_burst(p.art, gc, Skins.palette(color)[1], 0.9))
	tw.tween_callback(func(): c.scale = Vector2.ONE)


# ---------------------------------------------------------------- page 3: beat the clock

func _build_art_clock(p: Page) -> void:
	var a := p.art
	_glow(a, Vector2(0, -160), 900, Color(1.0, 0.9, 0.5, 0.3))
	_twinkles(p, [Vector2(-170, -420), Vector2(200, -380), Vector2(-420, 20), Vector2(430, 0), Vector2(0, 430)])
	var timer := _icon("timer", 330)
	a.add_child(timer)
	_at(timer, Vector2(0, -230))
	p.set_meta("timer", timer)
	# time pill
	var pill := UIK.box("dark", 52, 0)
	pill.pad = Vector4(40, 14, 48, 18)
	pill.lip = 10
	var row := UIK.hbox(14, BoxContainer.ALIGNMENT_CENTER)
	row.add_child(UIK.icon("timer", 74))
	var tl := UIK.label("0:30", 78, Color.WHITE)
	tl.custom_minimum_size = Vector2(170, 0)
	row.add_child(tl)
	pill.add_child(row)
	a.add_child(pill)
	pill.size = pill.get_combined_minimum_size()
	_at(pill, Vector2(0, 30))
	p.set_meta("time_label", tl)
	p.set_meta("pill", pill)
	# stars: empty slots + filled stars that pop in
	var spots := [[Vector2(-250, 300), 190.0, -14.0], [Vector2(0, 262), 240.0, 0.0], [Vector2(250, 300), 190.0, 14.0]]
	var stars: Array = []
	for s in spots:
		var e := _icon("star_empty", s[1])
		e.rotation = deg_to_rad(s[2])
		e.modulate = Color(1, 1, 1, 0.85)
		a.add_child(e)
		_at(e, s[0])
		var f := _icon("star", s[1])
		f.rotation = deg_to_rad(s[2])
		a.add_child(f)
		_at(f, s[0])
		f.scale = Vector2.ZERO
		stars.append(f)
	p.set_meta("stars", stars)
	var buddy := _cubie([Vector2i(0, 0)], 1, 112.0, 3)
	a.add_child(buddy)
	_at(buddy, Vector2(300, -150))
	p.set_meta("buddy", buddy)
	var buddy2 := _cubie([Vector2i(0, 0), Vector2i(0, 1)], 7, 92.0, 2)
	a.add_child(buddy2)
	_at(buddy2, Vector2(-310, -170))
	p.set_meta("buddy2", buddy2)


func _enter_clock(p: Page) -> void:
	var timer: Control = p.get_meta("timer")
	var pill: Control = p.get_meta("pill")
	var buddy: CubieSprite = p.get_meta("buddy")
	var buddy2: CubieSprite = p.get_meta("buddy2")
	UIK.pop_in(timer, 0.05, 0.3)
	UIK.pop_in(pill, 0.2)
	UIK.pop_in(buddy, 0.3, 0.3)
	UIK.pop_in(buddy2, 0.36, 0.3)
	var tl: Label = p.get_meta("time_label")
	var stars: Array = p.get_meta("stars")
	for s in stars:
		(s as Control).scale = Vector2.ZERO
	var tw: Tween = p.keep(create_tween().set_loops())
	tw.tween_callback(func():
		tl.text = "0:30"
		tl.label_settings = UIK.settings(78, Color.WHITE)
		buddy.face_mode = 3
		buddy2.face_mode = 2)
	tw.tween_interval(0.4)
	for k in 12:
		var sec := 29 - k * 2
		tw.tween_callback(func():
			tl.text = "0:%02d" % sec
			if sec <= 9:
				tl.label_settings = UIK.settings(78, Color("ff6b7d"))
			var wt := timer.create_tween()
			wt.tween_property(timer, "rotation", deg_to_rad(7 if k % 2 == 0 else -7), 0.06)
			wt.tween_property(timer, "rotation", 0.0, 0.12)
			if k == 11:
				pill.pivot_offset = pill.size * 0.5
				var pt := pill.create_tween()
				pt.tween_property(pill, "scale", Vector2(1.15, 1.15), 0.08)
				pt.tween_property(pill, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT))
		tw.tween_interval(0.16)
	tw.tween_callback(func():
		buddy.face_mode = 5
		buddy2.face_mode = 5
		buddy.bounce()
		buddy2.bounce())
	for k in 3:
		var star: Control = stars[k]
		tw.tween_callback(func():
			_sfx(p, "star_%d" % (k + 1), 1.0, -8.0)
			_burst(p.art, star.position + star.size * 0.5, Color("ffd23a"), 0.7))
		tw.tween_property(star, "scale", Vector2.ONE, 0.42).from(Vector2(2.2, 2.2)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(star, "modulate:a", 1.0, 0.12).from(0.0)
		tw.tween_interval(0.05)
	tw.tween_interval(1.5)
	for k in 3:
		var st: PropertyTweener = tw.tween_property(stars[k], "scale", Vector2.ZERO, 0.2) if k == 0 \
			else tw.parallel().tween_property(stars[k], "scale", Vector2.ZERO, 0.2)
		st.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tw.tween_interval(0.25)


# ---------------------------------------------------------------- page 4: coins, themes, gifts

func _build_art_gifts(p: Page) -> void:
	var a := p.art
	_glow(a, Vector2(0, -60), 1100, Color(1.0, 0.75, 0.9, 0.26))
	var rain := Control.new()
	rain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	a.add_child(rain)
	p.set_meta("rain", rain)
	var tiles: Array = []
	for t in [["gift", "pink", Vector2(0, -205), 330.0, "Gifts"], ["coin", "gold", Vector2(-300, 120), 250.0, "Coins"],
			["palette", "teal", Vector2(300, 120), 250.0, "Themes"]]:
		var holder := Control.new()
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.size = Vector2(t[3], t[3])
		holder.pivot_offset = holder.size * 0.5
		var box := UIK.box(t[1], t[3] * 0.3, 0)
		box.lip = 14
		box.set_anchors_preset(Control.PRESET_FULL_RECT)
		holder.add_child(box)
		var ic := UIK.icon(t[0], t[3] * 0.66)
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		ic.offset_bottom = -12
		holder.add_child(ic)
		var cap := UIK.label(t[4], 52)
		cap.size = Vector2(t[3] + 80, 70)
		cap.position = Vector2(-40, t[3] + 2)
		holder.add_child(cap)
		a.add_child(holder)
		_at(holder, t[2])
		tiles.append(holder)
	p.set_meta("tiles", tiles)
	var skins: Array = []
	var skin_ids := ["cubie_candy", "cubie_neon", "cubie_pastel", "cubie_block"]
	for i in skin_ids.size():
		var c := _cubie([Vector2i(0, 0)], [7, 4, 6, 1][i], 92.0, [1, 0, 5, 0][i])
		c.skin_id = skin_ids[i]
		a.add_child(c)
		_at(c, Vector2(-270 + i * 180, 430))
		skins.append(c)
	p.set_meta("skins", skins)


func _enter_gifts(p: Page) -> void:
	var tiles: Array = p.get_meta("tiles")
	for i in tiles.size():
		var t: Control = tiles[i]
		var home: Vector2 = t.get_meta("home")
		t.position = home
		t.rotation = 0.0
		UIK.pop_in(t, 0.08 + i * 0.12, 0.3)
		var bob: Tween = p.keep(t.create_tween().set_loops())
		bob.tween_interval(0.5 + i * 0.25)
		bob.tween_property(t, "position", home - Vector2(0, 22), 0.6).set_trans(Tween.TRANS_SINE)
		bob.tween_property(t, "position", home, 0.6).set_trans(Tween.TRANS_SINE)
	var gift: Control = tiles[0]
	var wig: Tween = p.keep(gift.create_tween().set_loops())
	wig.tween_interval(1.4)
	for r in [8.0, -8.0, 6.0, -4.0, 0.0]:
		wig.tween_property(gift, "rotation", deg_to_rad(r), 0.08)
	var skins: Array = p.get_meta("skins")
	for i in skins.size():
		var c: CubieSprite = skins[i]
		c.position = c.get_meta("home")
		UIK.pop_in(c, 0.4 + i * 0.08, 0.3)
		var hop: Tween = p.keep(c.create_tween().set_loops())
		var home: Vector2 = c.get_meta("home")
		hop.tween_interval(1.0 + i * 0.22)
		hop.tween_property(c, "position", home - Vector2(0, 50), 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		hop.tween_property(c, "position", home, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		hop.tween_callback(func(): c.bounce(0.6))
		hop.tween_interval(1.2 - i * 0.22)
	# coin shower
	var rain: Control = p.get_meta("rain")
	for i in 10:
		_spawn_coin(rain, randf() * 0.6)
	var timer := Timer.new()
	timer.wait_time = 0.11
	timer.autostart = true
	timer.timeout.connect(func(): _spawn_coin(rain, 0.0))
	p.add_child(timer)
	p.keep(timer)
	var ct: Tween = p.keep(create_tween().set_loops())
	ct.tween_interval(2.2)
	ct.tween_callback(func(): _sfx(p, "coin_collect", randf_range(0.95, 1.1), -12.0))


func _spawn_coin(rain: Control, delay: float) -> void:
	if rain.get_child_count() > 26:
		return
	var px := randf_range(64, 104)
	var c := _icon("coin", px)
	var x := randf_range(-500, 500)
	c.position = Vector2(x, -620)
	c.modulate.a = 0.0
	rain.add_child(c)
	var dur := randf_range(1.3, 1.9)
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "modulate:a", 0.95, 0.15).set_delay(delay)
	tw.tween_property(c, "position:y", 560.0, dur).set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(c, "position:x", x + randf_range(-60, 60), dur).set_delay(delay)
	tw.tween_property(c, "rotation", randf_range(-2.5, 2.5), dur).set_delay(delay)
	tw.tween_property(c, "modulate:a", 0.0, 0.3).set_delay(delay + dur - 0.3)
	tw.chain().tween_callback(c.queue_free)
	# coin "spin" by squashing x
	var sp := c.create_tween().set_loops(int(dur / 0.4) + 2)
	sp.tween_property(c, "scale:x", 0.25, 0.2).set_trans(Tween.TRANS_SINE)
	sp.tween_property(c, "scale:x", 1.0, 0.2).set_trans(Tween.TRANS_SINE)


# ---------------------------------------------------------------- paging

func _enter_page(i: int) -> void:
	for p in _pages:
		if p.index != i:
			p.stop_loops()
	var p := _pages[i]
	p.stop_loops()
	UIK.pop_in(p.title, 0.05)
	UIK.pop_in(p.body, 0.14, 0.85)
	match i:
		0: _enter_meet(p)
		1: _enter_slide(p)
		2: _enter_clock(p)
		3: _enter_gifts(p)


func _go(i: int) -> void:
	i = clampi(i, 0, COPY.size() - 1)
	var changed := i != _page
	_page = i
	if _track_tw:
		_track_tw.kill()
	_track_tw = create_tween()
	_track_tw.tween_property(_track, "position:x", -i * _pager.size.x, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if changed:
		Audio.sfx("swipe", 1.0, -4.0)
		Haptics.tick()
		_apply_world(i, false)
		_update_chrome(false)
		_enter_page(i)


func _apply_world(i: int, instant: bool) -> void:
	var w: Dictionary = Skins.WORLDS[PAGE_WORLDS[i]]
	var keys := {"top_color": "top", "bottom_color": "bottom", "accent_a": "a", "accent_b": "b"}
	if _bg_tw:
		_bg_tw.kill()
	if instant:
		for k in keys:
			_bg_mat.set_shader_parameter(k, w[keys[k]])
		return
	var from := {}
	for k in keys:
		from[k] = _bg_mat.get_shader_parameter(k)
	_bg_tw = create_tween()
	_bg_tw.tween_method(func(t: float):
		for k in keys:
			_bg_mat.set_shader_parameter(k, (from[k] as Color).lerp(w[keys[k]], t)), 0.0, 1.0, 0.6)


func _update_chrome(instant: bool) -> void:
	for k in _dots.size():
		var d := _dots[k]
		var on := k == _page
		var sb := d.get_theme_stylebox("panel") as StyleBoxFlat
		sb.bg_color = UIK.GOLD if on else Color(1, 1, 1, 0.55)
		var w := 76.0 if on else 30.0
		if instant:
			d.custom_minimum_size.x = w
		else:
			d.create_tween().tween_property(d, "custom_minimum_size:x", w, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var last := _page == COPY.size() - 1
	_next.text = ("Got it!" if _replay else "Let's Play!") if last else "Next"
	_next.icon_name = "play" if last else ""
	_next.variant = "orange" if last else "green"
	_next.pulse = last
	if not instant:
		_next.pivot_offset = _next.size * 0.5
		var tw := _next.create_tween()
		tw.tween_property(_next, "scale", Vector2(1.08, 0.94), 0.08)
		tw.tween_property(_next, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _on_next() -> void:
	if _finishing:
		return
	if _page < COPY.size() - 1:
		_go(_page + 1)
	else:
		_finish()


func _finish() -> void:
	_finishing = true
	Haptics.success()
	if _replay:
		Router.goto(SETTINGS)
		return
	Save.d["onboarded"] = true
	Save.mark_dirty()
	Router.goto(GAME, {"level": 1})


func _on_pager_input(ev: InputEvent) -> void:
	if _finishing:
		return
	var w := maxf(1.0, _pager.size.x)
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_press = true
			_dragging = false
			_press_pos = ev.position
			_last_x = ev.position.x
			_vel = 0.0
		elif _press:
			_press = false
			if _dragging:
				_dragging = false
				var dx: float = ev.position.x - _press_pos.x
				var target := _page
				if dx < -w * 0.16 or _vel < -1.2:
					target = _page + 1
				elif dx > w * 0.16 or _vel > 1.2:
					target = _page - 1
				target = clampi(target, 0, COPY.size() - 1)
				if target == _page:
					_go(_page)   # snap back
				else:
					_go(target)
	elif ev is InputEventMouseMotion and _press:
		var dx: float = ev.position.x - _press_pos.x
		if not _dragging and absf(dx) > 24.0 and absf(dx) > absf(ev.position.y - _press_pos.y):
			_dragging = true
			if _track_tw:
				_track_tw.kill()
		if _dragging:
			_vel = lerpf(_vel, (ev.position.x - _last_x) / maxf(1.0, w) * 60.0, 0.5)
			_last_x = ev.position.x
			var at_edge := (_page == 0 and dx > 0) or (_page == COPY.size() - 1 and dx < 0)
			if at_edge:
				dx *= 0.3
			_track.position.x = -_page * w + dx


## Android Back: previous page; on the first page let the Router ask to quit (or return to Settings on replay).
func on_back() -> bool:
	if _finishing:
		return true
	if _page > 0:
		_go(_page - 1)
		return true
	if _replay:
		Router.goto(SETTINGS)
		return true
	return false
