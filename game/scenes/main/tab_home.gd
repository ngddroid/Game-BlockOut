## Home tab (hero screen): chapter title + streak, a stage of living Cubies that hop when tapped and watch
## your finger, the big pulsing "Level N" button, and feature cards (Daily Challenge, Star Chest, Lucky Spin).
extends Control

const GAME_SCENE := "res://scenes/game/game.tscn"
const SIDE := 50.0

var _col: VBoxContainer
var _world_label: Label
var _chapter_label: Label
var _streak_icon: TextureRect
var _streak_label: Label
var _stage: HomeStage
var _play: GameButton
var _tier_tag: UIBox
var _tier_label: Label
var _daily_play: GameButton
var _daily_done: Control
var _daily_sub: Label
var _daily_coin: Control
var _countdown: Label
var _chest_btn: GameButton
var _chest_icon: TextureRect
var _chest_title: Label
var _chest_bar: Control
var _chest_fill: UIBox
var _chest_text: Label
var _spin_btn: GameButton
var _spin_icon: TextureRect
var _spin_free: UIBox
var _spin_sub: Label
var _pop_items: Array[Control] = []
var _intro_done := false
var _sec := 0.0
var _level := 1


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()
	_refresh()
	resized.connect(_layout)
	Save.progress_changed.connect(_refresh)
	Save.inventory_changed.connect(_refresh)
	_col.modulate.a = 0.0
	await get_tree().process_frame
	_layout()
	await get_tree().process_frame
	_layout()
	_intro()


func on_shown() -> void:
	_refresh()
	if _intro_done:
		_stage.cheer_all()


func badge() -> int:
	return 0


# ---------------------------------------------------------------- build

func _build() -> void:
	_col = UIK.vbox(24, BoxContainer.ALIGNMENT_CENTER)
	add_child(_col)

	# header: world name + chapter / streak pills
	var head := UIK.vbox(8, BoxContainer.ALIGNMENT_CENTER)
	_world_label = UIK.label("", 96, UIK.GOLD)
	head.add_child(_world_label)
	var pills := UIK.hbox(18, BoxContainer.ALIGNMENT_CENTER)
	var ch := _pill()
	var chh := UIK.hbox(10)
	chh.add_child(UIK.icon("map", 50))
	_chapter_label = UIK.label("", 36)
	chh.add_child(_chapter_label)
	ch.add_child(chh)
	pills.add_child(ch)
	var st := _pill()
	var sth := UIK.hbox(8)
	_streak_icon = UIK.icon("fire", 52)
	sth.add_child(_streak_icon)
	_streak_label = UIK.label("", 36)
	sth.add_child(_streak_label)
	st.add_child(sth)
	pills.add_child(st)
	head.add_child(pills)
	_col.add_child(head)
	_pop_items.append(head)

	# stage
	_stage = HomeStage.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage.custom_minimum_size = Vector2(0, 340)
	_col.add_child(_stage)

	# play button + difficulty tag
	var pv := UIK.vbox(10, BoxContainer.ALIGNMENT_CENTER)
	_play = UIK.button("Level 1", "green", Vector2(740, 196), "play", 84)
	_play.icon_px = 92
	_play.radius = 56
	_play.lip = 16
	_play.pressed.connect(_on_play)
	pv.add_child(_play)
	_tier_tag = UIK.box("orange", 30, 0)
	_tier_tag.pad = Vector4(22, 4, 28, 4)
	_tier_tag.lip = 6
	_tier_tag.shadow_px = 10
	_tier_tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var th := UIK.hbox(8)
	th.add_child(UIK.icon("fire", 48))
	_tier_label = UIK.label("Hard", 38)
	th.add_child(_tier_label)
	_tier_tag.add_child(th)
	pv.add_child(_tier_tag)
	_col.add_child(pv)
	_pop_items.append(_play)
	_pop_items.append(_tier_tag)

	_col.add_child(_build_daily())
	var row := UIK.hbox(24, BoxContainer.ALIGNMENT_CENTER)
	row.custom_minimum_size = Vector2(980, 0)
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_col.add_child(row)
	_build_row(row)
	_col.add_child(UIK.spacer(4))


func _pill() -> UIBox:
	var p := UIK.box("night", 36, 0)
	p.pad = Vector4(18, 6, 26, 6)
	p.lip = 6
	p.shadow_px = 10
	p.gloss = 0.3
	return p


func _build_daily() -> Control:
	var card := UIK.box("night", 46, 0)
	card.pad = Vector4(22, 20, 24, 20)
	card.lip = 10
	card.custom_minimum_size = Vector2(980, 0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var row := UIK.hbox(22)
	card.add_child(row)
	var tile := UIK.box("orange", 34, 12)
	tile.lip = 8
	tile.shadow_px = 10
	tile.custom_minimum_size = Vector2(128, 128)
	tile.add_child(UIK.icon("calendar", 96))
	row.add_child(tile)
	var txt := UIK.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_child(UIK.label("Daily Challenge", 50, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	var sub := UIK.hbox(8)
	_daily_coin = UIK.icon("coin", 46)
	sub.add_child(_daily_coin)
	_daily_sub = UIK.label("", 36, Color("e6dcff"), "body", HORIZONTAL_ALIGNMENT_LEFT)
	sub.add_child(_daily_sub)
	txt.add_child(sub)
	row.add_child(txt)
	_daily_play = UIK.button("Play", "orange", Vector2(230, 124), "", 54)
	_daily_play.pressed.connect(_on_daily)
	row.add_child(_daily_play)
	_daily_done = UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	_daily_done.custom_minimum_size = Vector2(230, 0)
	var dh := UIK.hbox(6, BoxContainer.ALIGNMENT_CENTER)
	dh.add_child(UIK.icon("check", 52))
	dh.add_child(UIK.label("Done", 46, Color("8ef56b")))
	_daily_done.add_child(dh)
	_countdown = UIK.label("00:00:00", 40, Color.WHITE)
	_daily_done.add_child(_countdown)
	row.add_child(_daily_done)
	_pop_items.append(card)
	return card


func _build_row(row: HBoxContainer) -> void:
	# Star Chest
	_chest_btn = UIK.button("", "purple", Vector2(600, 196), "", 40)
	_chest_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chest_btn.radius = 44
	_chest_btn.pressed.connect(func(): _go_tab("rewards"))
	row.add_child(_chest_btn)
	var cm := _card_content(_chest_btn, Vector4(18, 14, 26, 14))
	var ch := UIK.hbox(14)
	cm.add_child(ch)
	_chest_icon = UIK.icon("chest", 132)
	_chest_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ch.add_child(_chest_icon)
	var cv := UIK.vbox(10, BoxContainer.ALIGNMENT_CENTER)
	cv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chest_title = UIK.label("Star Chest", 46, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT)
	cv.add_child(_chest_title)
	var bar_bg := UIK.box("night", 26, 6)
	bar_bg.lip = 0
	bar_bg.shadow_px = 0
	bar_bg.gloss = 0.0
	bar_bg.custom_minimum_size = Vector2(0, 58)
	_chest_bar = Control.new()
	_chest_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(_chest_bar)
	_chest_fill = UIK.box("gold", 20, 0)
	_chest_fill.lip = 4
	_chest_fill.shadow_px = 0
	_chest_fill.border = 3.0
	_chest_bar.add_child(_chest_fill)
	_chest_bar.resized.connect(_update_chest_fill)
	var ct := UIK.hbox(4, BoxContainer.ALIGNMENT_CENTER)
	ct.add_child(UIK.icon("star", 40))
	_chest_text = UIK.label("0/30", 36)
	ct.add_child(_chest_text)
	bar_bg.add_child(ct)
	cv.add_child(bar_bg)
	ch.add_child(cv)
	_pop_items.append(_chest_btn)

	# Lucky Spin
	_spin_btn = UIK.button("", "teal", Vector2(350, 196), "", 40)
	_spin_btn.radius = 44
	_spin_btn.pressed.connect(func(): _go_tab("rewards"))
	row.add_child(_spin_btn)
	var sm := _card_content(_spin_btn, Vector4(10, 8, 10, 10))
	var sv := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	sm.add_child(sv)
	_spin_icon = UIK.icon("spin", 104)
	_spin_icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_spin_icon.size = Vector2(104, 104)
	_spin_icon.pivot_offset = Vector2(52, 52)
	sv.add_child(_spin_icon)
	sv.add_child(UIK.label("Lucky Spin", 42))
	_spin_sub = UIK.label("", 30, Color(1, 1, 1, 0.92), "body")
	_spin_sub.visible = false
	sv.add_child(_spin_sub)
	_spin_free = UIK.box("red", 24, 0)
	_spin_free.pad = Vector4(16, 2, 16, 2)
	_spin_free.lip = 5
	_spin_free.shadow_px = 8
	_spin_free.add_child(UIK.label("FREE", 30))
	_spin_btn.add_child(_spin_free)
	_spin_btn.resized.connect(_place_spin_badge)
	_pop_items.append(_spin_btn)


func _place_spin_badge() -> void:
	_spin_free.size = _spin_free.get_combined_minimum_size()
	_spin_free.position = Vector2(_spin_btn.size.x - _spin_free.size.x + 16, -20)
	_spin_free.pivot_offset = _spin_free.size * 0.5


## Full-rect content layer on top of a GameButton (sits on the face, above the lip).
func _card_content(b: GameButton, pad: Vector4) -> MarginContainer:
	var m := UIK.margin(int(pad.x), int(pad.y), int(pad.z), int(pad.w))
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	m.offset_bottom = -b.lip
	b.add_child(m)
	return m


# ---------------------------------------------------------------- data

func _refresh() -> void:
	if _play == null:
		return
	_level = Save.unlocked()
	var total := Levels.count()
	var disp := clampi(_level, 1, maxi(total, 1))
	var chapter := int((disp - 1) / 100) + 1
	_world_label.text = Skins.chapter_name(disp)
	_chapter_label.text = "Chapter %d" % chapter
	var streak := int(Save.d["daily"].get("streak", 0))
	if streak > 0:
		_streak_label.text = "%d-day streak" % streak
		_streak_icon.modulate = Color.WHITE
	else:
		_streak_label.text = "Start a streak!"
		_streak_icon.modulate = Color(0.75, 0.7, 0.85, 0.75)

	if _level > total:
		_play.text = "All levels done!"
		_play.icon_name = "trophy"
		_play.variant = "gold"
		_tier_tag.visible = false
	else:
		_play.text = "Level %d" % _level
		_play.icon_name = "play"
		_play.variant = "green"
		var tier := int(Levels.get_level(_level).get("tier", 0))
		_tier_tag.visible = tier > 0
		if tier == 1:
			_tier_tag.style = "orange"
			_tier_label.text = "Hard"
		elif tier >= 2:
			_tier_tag.style = "red"
			_tier_label.text = "Super Hard"
	_fit_play_text()

	var done: bool = Save.d["daily"].get("done", {}).has(Save.today())
	_daily_play.visible = not done
	_daily_done.visible = done
	_daily_coin.visible = not done
	if done:
		_daily_sub.text = "Come back tomorrow!"
	else:
		_daily_sub.text = "+%d reward" % AppConfig.DAILY_CHALLENGE_REWARD
	_daily_play.pulse = not done and _intro_done
	_update_countdown()

	var prog := int(Save.d.get("chest_progress", 0))
	var ready := prog >= AppConfig.STAR_CHEST_EVERY
	_chest_text.text = "%d/%d" % [mini(prog, AppConfig.STAR_CHEST_EVERY), AppConfig.STAR_CHEST_EVERY]
	_chest_title.text = "Chest ready!" if ready else "Star Chest"
	_chest_icon.texture = UIK.icon_tex("chest_open" if ready else "chest")
	_chest_btn.variant = "gold" if ready else "purple"
	_chest_btn.pulse = ready and _intro_done
	_update_chest_fill()

	var spin_free := str(Save.d["daily"].get("last_spin", "")) != Save.today()
	_spin_free.visible = spin_free
	_spin_sub.visible = not spin_free
	_spin_sub.text = "See you tomorrow"
	_stage.set_hero_color(clampi(int(Save.d["profile"].get("avatar", 5)), 0, 9))


func _fit_play_text() -> void:
	var px := 84
	while px > 50 and UIK.TITLE_FONT.get_string_size(_play.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > 520:
		px -= 4
	_play.font_px = px
	_play.set_text_color(Color.WHITE)


func _update_chest_fill() -> void:
	if _chest_bar == null:
		return
	var prog := int(Save.d.get("chest_progress", 0))
	var r := clampf(float(prog) / float(AppConfig.STAR_CHEST_EVERY), 0.0, 1.0)
	var h := _chest_bar.size.y
	_chest_fill.visible = r > 0.0
	_chest_fill.position = Vector2.ZERO
	_chest_fill.size = Vector2(maxf(h, _chest_bar.size.x * r), h)


func _update_countdown() -> void:
	if _countdown == null or not _daily_done.visible:
		return
	var t := Time.get_time_dict_from_system()
	var left := 86400 - (int(t["hour"]) * 3600 + int(t["minute"]) * 60 + int(t["second"]))
	_countdown.text = "%02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]


# ---------------------------------------------------------------- layout & motion

func _layout() -> void:
	if _col == null or size.x <= 0.0:
		return
	var top := _shell_h(true)
	var bot := _shell_h(false)
	var avail := maxf(200.0, size.y - top - bot - 10.0)
	_col.scale = Vector2.ONE
	var min_h := _col.get_combined_minimum_size().y
	var s := minf(1.0, avail / maxf(1.0, min_h))
	_col.scale = Vector2(s, s)
	_col.size = Vector2(size.x / s, avail / s)
	_col.position = Vector2(0, top)
	if _spin_free:
		_place_spin_badge.call_deferred()


func _shell() -> Node:
	var n: Node = get_parent()
	while n and not n.has_method("switch_tab"):
		n = n.get_parent()
	return n if n else get_tree().current_scene


func _shell_h(top: bool) -> float:
	var s := _shell()
	if s and s.has_method("top_bar_height"):
		return float(s.top_bar_height()) if top else float(s.bottom_bar_height())
	return 180.0 if top else 200.0


func _go_tab(tab_name: String) -> void:
	var s := _shell()
	if s and s.has_method("switch_tab"):
		s.switch_tab(tab_name)


func _intro() -> void:
	_col.modulate.a = 1.0
	var d := 0.08
	for c in _pop_items:
		if c.visible:
			UIK.pop_in(c, d)
			var dd := d
			get_tree().create_timer(dd).timeout.connect(func(): Audio.sfx("ui_toggle", 1.1 + dd * 0.6, -12.0))
			d += 0.09
	_stage.drop_in(0.15)
	get_tree().create_timer(d + 0.45).timeout.connect(func():
		_intro_done = true
		_play.pulse = _level <= Levels.count()
		_refresh())


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_sec += delta
	if _sec >= 1.0:
		_sec = 0.0
		_update_countdown()
	if _spin_icon:
		_spin_icon.rotation += delta * 0.6
	if _spin_free and _spin_free.visible:
		var k := 1.0 + 0.07 * sin(Time.get_ticks_msec() * 0.006)
		_spin_free.scale = Vector2(k, k)


func _input(ev: InputEvent) -> void:
	if not is_visible_in_tree() or _stage == null:
		return
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		_stage.look_all(ev.global_position)


# ---------------------------------------------------------------- actions

func _on_play() -> void:
	if _level > Levels.count():
		Router.toast("New levels are on the way!", "trophy")
		_go_tab("journey")
		return
	_go_game({"level": _level})


func _on_daily() -> void:
	_go_game({"daily": true})


func _go_game(params: Dictionary) -> void:
	if ResourceLoader.exists(GAME_SCENE):
		Router.goto(GAME_SCENE, params)
	else:
		Router.toast("The game board is still being built!", "info")


# ---------------------------------------------------------------- the Cubie stage

class HomeStage extends Control:
	const G := 5200.0
	## cells, colour slot (0 = hero), x (cells from centre), depth (0 front .. 1 back), size
	const SPECS := [
		{"cells": [Vector2i(0, 0)], "slot": 3, "x": -3.95, "back": -0.3, "s": 0.66, "face": 1},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0)], "slot": 4, "x": 2.05, "back": 1.0, "s": 0.76, "face": 4},
		{"cells": [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1)], "slot": 1, "x": -3.0, "back": 0.25, "s": 0.86, "face": 0},
		{"cells": [Vector2i(0, 0), Vector2i(0, 1)], "slot": 2, "x": 1.25, "back": 0.25, "s": 0.9, "face": 3},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], "slot": 0, "x": -1.0, "back": 0.0, "s": 1.0, "face": 0},
	]
	const OTHER_COLORS := [6, 2, 0, 4, 3, 7, 1, 5]

	var cubies: Array[CubieSprite] = []
	var _st: Array = []
	var _t := 0.0
	var _idle := 2.0
	var _u := 80.0
	var _floor := Vector2.ZERO
	var _rx := 400.0
	var _hero := -1
	var _glow_tex: Texture2D
	var _sparkle_tex: Texture2D
	var _star_tex: Texture2D
	var _swirl_tex: Texture2D
	var _accent := Color("ff6fc8")
	var _accent2 := Color("59d8ff")
	var _sky := Color("2a145f")

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_glow_tex = load("res://assets/textures/soft_circle.png")
		_sparkle_tex = load("res://assets/textures/sparkle.png")
		_star_tex = load("res://assets/textures/star_particle.png")
		_swirl_tex = load("res://assets/textures/swirl.png")

	func _ready() -> void:
		var w: Dictionary = Skins.world_for(Save.unlocked())
		_accent = w["a"]
		_accent2 = w["b"]
		_sky = w["top"]
		for i in SPECS.size():
			var sp: Dictionary = SPECS[i]
			var c := CubieSprite.new()
			c.cells = sp["cells"]
			c.face_mode = sp["face"]
			c.pad = 0.0  # pad 0 avoids the shader's bounding-box seam; we draw our own soft shadows
			add_child(c)
			c.set_param("shadow", 0.0)
			cubies.append(c)
			_st.append({"y": 0.0, "vy": 0.0, "sq": 0.0, "sqv": 0.0, "delay": -1.0, "launch": 0.0, "lv": 0.0, "face_t": 0.0})
		set_hero_color(clampi(int(Save.d["profile"].get("avatar", 5)), 0, 9))
		Skins.changed.connect(_hero_face)  # runs after each CubieSprite's own refresh
		resized.connect(_place)
		_place()

	func set_hero_color(idx: int) -> void:
		if idx == _hero or cubies.is_empty():
			return
		_hero = idx
		var others: Array = []
		for c in OTHER_COLORS:
			if c != idx:
				others.append(c)
		for i in SPECS.size():
			var slot: int = SPECS[i]["slot"]
			cubies[i].color_idx = idx if slot == 0 else others[slot - 1]
		_hero_face()

	## Big centred face on the 2x2 hero (CubieSprite puts it on the first cell by default).
	func _hero_face() -> void:
		for i in SPECS.size():
			if int(SPECS[i]["slot"]) == 0:
				cubies[i].set_param("face_pos", Vector2(1.0, 0.95))
				cubies[i].set_param("face_size", 1.55)

	func _place() -> void:
		if cubies.is_empty() or size.x <= 0.0:
			return
		_u = minf(size.x / 9.4, size.y / 4.7)
		_floor = Vector2(size.x * 0.5, size.y - _u * 1.3)
		_rx = _u * 4.0
		for i in cubies.size():
			var c := cubies[i]
			var sp: Dictionary = SPECS[i]
			var cs: float = _u * float(sp["s"])
			var bw := 1
			var bh := 1
			for v in sp["cells"]:
				bw = maxi(bw, (v as Vector2i).x + 1)
				bh = maxi(bh, (v as Vector2i).y + 1)
			c.size = Vector2(bw, bh) * cs
			c.pivot_offset = Vector2(c.size.x * 0.5, c.size.y)
			c.set_meta("cs", cs)
		_apply()
		queue_redraw()

	func _base(i: int) -> Vector2:
		var sp: Dictionary = SPECS[i]
		var c := cubies[i]
		var fy := _floor.y - float(sp["back"]) * _u * 0.4
		return Vector2(_floor.x + float(sp["x"]) * _u, fy - c.size.y)

	func drop_in(delay: float) -> void:
		var order := [4, 2, 3, 0, 1]
		for k in order.size():
			var i: int = order[k]
			_st[i]["y"] = -_u * 3.6
			_st[i]["vy"] = 0.0
			_st[i]["delay"] = delay + k * 0.11
			cubies[i].visible = false
			cubies[i].modulate.a = 0.0
		_apply()

	func cheer_all() -> void:
		for i in cubies.size():
			_hop(i, 0.28 + randf() * 0.12, 0.05 * i, false)

	func look_all(p: Vector2) -> void:
		for c in cubies:
			c.look_at_point(p)

	func _hop(i: int, height_cells: float, delay: float = 0.0, cheer: bool = true) -> void:
		var st: Dictionary = _st[i]
		if float(st["y"]) < -1.0 or float(st["launch"]) > 0.0:
			return
		var h := height_cells * _u
		st["launch"] = 0.09 + delay
		st["lv"] = -sqrt(2.0 * G * h)
		st["sqv"] = float(st["sqv"]) + 2.2
		if cheer:
			cubies[i].face_mode = 5
			st["face_t"] = 1.3

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			for i in range(cubies.size() - 1, -1, -1):
				var c := cubies[i]
				var r := Rect2(c.position, c.size).grow(-c.size.x * 0.08)
				if r.has_point(ev.position):
					_hop(i, 0.9 + randf() * 0.4)
					Audio.sfx("cubie_pick", 0.9 + randf() * 0.3)
					Haptics.tap()
					_burst(r.get_center() - Vector2(0, r.size.y * 0.3))
					accept_event()
					return

	func _burst(p: Vector2) -> void:
		for k in 7:
			var s := TextureRect.new()
			s.texture = _star_tex if k % 2 == 0 else _sparkle_tex
			s.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			s.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var px := randf_range(34.0, 58.0)
			s.size = Vector2(px, px)
			s.pivot_offset = s.size * 0.5
			s.position = p - s.size * 0.5
			var cols := [UIK.GOLD, _accent, _accent2, Color.WHITE]
			s.modulate = cols[k % cols.size()]
			add_child(s)
			var a := -PI * 0.5 + randf_range(-1.3, 1.3)
			var dist := randf_range(110.0, 210.0)
			var tw := s.create_tween().set_parallel(true)
			tw.tween_property(s, "position", s.position + Vector2(cos(a), sin(a)) * dist, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_property(s, "rotation", randf_range(-3.0, 3.0), 0.6)
			tw.tween_property(s, "scale", Vector2(0.2, 0.2), 0.6).set_delay(0.15)
			tw.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(0.35)
			tw.chain().tween_callback(s.queue_free)

	func _process(delta: float) -> void:
		if not is_visible_in_tree():
			return
		_t += delta
		_idle -= delta
		if _idle <= 0.0:
			_idle = randf_range(1.6, 3.6)
			_hop(randi() % cubies.size(), randf_range(0.22, 0.42), 0.0, false)
		for i in cubies.size():
			var st: Dictionary = _st[i]
			if float(st["delay"]) >= 0.0:
				st["delay"] = float(st["delay"]) - delta
				if float(st["delay"]) < 0.0:
					cubies[i].visible = true
					cubies[i].create_tween().tween_property(cubies[i], "modulate:a", 1.0, 0.12)
				else:
					continue
			if float(st["launch"]) > 0.0:
				st["launch"] = float(st["launch"]) - delta
				if float(st["launch"]) <= 0.0:
					st["launch"] = 0.0
					st["vy"] = st["lv"]
			if float(st["y"]) < 0.0 or float(st["vy"]) < 0.0:
				st["vy"] = float(st["vy"]) + G * delta
				st["y"] = float(st["y"]) + float(st["vy"]) * delta
				if float(st["y"]) >= 0.0:
					var impact := float(st["vy"])
					st["y"] = 0.0
					st["vy"] = 0.0
					st["sqv"] = float(st["sqv"]) + minf(impact, 3200.0) * 0.0016
					if impact > 1300.0:
						Audio.sfx("cubie_drop", 0.85 + randf() * 0.35, -4.0 if impact > 2400.0 else -9.0)
			var acc := -float(st["sq"]) * 300.0 - float(st["sqv"]) * 13.0
			st["sqv"] = float(st["sqv"]) + acc * delta
			st["sq"] = float(st["sq"]) + float(st["sqv"]) * delta
			if float(st["face_t"]) > 0.0:
				st["face_t"] = float(st["face_t"]) - delta
				if float(st["face_t"]) <= 0.0:
					cubies[i].face_mode = SPECS[i]["face"]
		_apply()
		queue_redraw()

	func _apply() -> void:
		for i in cubies.size():
			var st: Dictionary = _st[i]
			var c := cubies[i]
			var air := float(st["y"]) < -0.5
			var stretch := clampf(absf(float(st["vy"])) / 9000.0, 0.0, 0.14) if air else 0.0
			var breath := 0.0 if air else 0.022 * sin(_t * 2.6 + i * 1.9)
			var sq := clampf(float(st["sq"]), -0.3, 0.35) + breath - stretch
			c.scale = Vector2(1.0 + sq, 1.0 - sq)
			c.position = _base(i) + Vector2(0, float(st["y"]))

	func _draw() -> void:
		if cubies.is_empty():
			return
		var f := _floor
		var rx := _rx
		var ry := _u * 0.85
		# halo behind the gang
		var hs := Vector2(rx * 2.3, rx * 1.6)
		var pulse := 1.0 + 0.04 * sin(_t * 1.7)
		draw_texture_rect(_glow_tex, Rect2(f - Vector2(hs.x * 0.5, hs.y * 0.78) * pulse, hs * pulse), false,
			Color(_accent.r, _accent.g, _accent.b, 0.42))
		_draw_gate(f, ry)
		# podium: ink outline, side, top face, gloss
		var depth := _u * 0.42
		_ellipse(f + Vector2(0, depth + 16), rx * 1.04, ry * 1.04, Color(0.03, 0.0, 0.1, 0.35))
		_ellipse(f + Vector2(0, depth), rx + 5, ry + 5, UIK.INK)
		draw_rect(Rect2(f.x - rx - 5, f.y, (rx + 5) * 2.0, depth), UIK.INK)
		_ellipse(f, rx + 5, ry + 5, UIK.INK)
		var side := _accent.darkened(0.35)
		_ellipse(f + Vector2(0, depth), rx, ry, side.darkened(0.2))
		draw_rect(Rect2(f.x - rx, f.y, rx * 2.0, depth), side)
		var top := Color("fff8ec").lerp(_accent, 0.35)
		_ellipse(f, rx, ry, top.darkened(0.08))
		_ellipse(f + Vector2(0, -ry * 0.08), rx * 0.94, ry * 0.86, top)
		_ellipse(f + Vector2(-rx * 0.15, -ry * 0.4), rx * 0.55, ry * 0.25, Color(1, 1, 1, 0.35))
		# shadows under each cubie (shrink while airborne)
		for i in cubies.size():
			var c := cubies[i]
			if not c.visible:
				continue
			var fy := _floor.y - float(SPECS[i]["back"]) * _u * 0.4
			var lift := clampf(-float(_st[i]["y"]) / (_u * 2.0), 0.0, 1.0)
			var wpx := c.size.x * 0.56 * (1.0 - lift * 0.5)
			_ellipse(Vector2(c.position.x + c.size.x * 0.5, fy + 2), wpx, wpx * 0.2, Color(0.05, 0.0, 0.15, 0.35 * (1.0 - lift * 0.6)))
		# twinkles
		for k in 6:
			var a := float(k) * 1.7 + 0.4
			var p := f + Vector2(cos(a) * rx * 1.05, -ry - absf(sin(a * 1.3)) * _u * 2.6 - _u * 0.4)
			var tw := 0.5 + 0.5 * sin(_t * 2.2 + k * 1.3)
			var s := _u * (0.25 + 0.2 * tw)
			draw_texture_rect(_sparkle_tex, Rect2(p - Vector2(s, s) * 0.5, Vector2(s, s)), false, Color(1, 1, 1, 0.25 + 0.6 * tw))

	## A candy portal gate behind the gang (the game's namesake).
	func _draw_gate(f: Vector2, ry: float) -> void:
		var gw := _u * 3.3
		var bottom := f.y - ry * 0.35
		var cx := f.x
		var thick := _u * 0.36
		var gh := clampf(bottom - thick - 14.0, gw * 0.6, _u * 3.35)
		var col_a := _accent
		var inner := _sky.darkened(0.25).lerp(_accent, 0.12)
		_arch(cx, bottom, gw + thick * 2.0 + 12.0, gh + thick + 6.0, UIK.INK)
		_arch(cx, bottom, gw + thick * 2.0, gh + thick, col_a.darkened(0.15))
		_arch(cx, bottom - thick * 0.25, gw + thick * 1.3, gh + thick * 0.6, col_a.lightened(0.25))
		_arch(cx, bottom, gw + 12.0, gh + 6.0, UIK.INK)
		_arch(cx, bottom, gw, gh, inner)
		# swirling portal light inside the arch
		var sw := gw * 0.95
		var sc := Vector2(cx, bottom - gh + gw * 0.5 + _u * 0.2)
		draw_set_transform(sc, _t * 0.5, Vector2.ONE)
		draw_texture_rect(_swirl_tex, Rect2(-Vector2(sw, sw) * 0.5, Vector2(sw, sw)), false,
			Color(_accent.r, _accent.g, _accent.b, 0.55))
		draw_set_transform(sc, -_t * 0.3, Vector2.ONE)
		draw_texture_rect(_swirl_tex, Rect2(-Vector2(sw, sw) * 0.35, Vector2(sw, sw) * 0.7), false,
			Color(1, 1, 1, 0.35))
		draw_set_transform(Vector2.ZERO)
		draw_texture_rect(_glow_tex, Rect2(sc - Vector2(sw, sw) * 0.5, Vector2(sw, sw)), false, Color(1, 1, 1, 0.18))
		# little bulbs on the frame
		for k in 9:
			var a := PI + PI * float(k) / 8.0
			var bp := Vector2(cx, bottom - gh + gw * 0.5) + Vector2(cos(a), sin(a)) * (gw * 0.5 + thick * 0.5)
			var on := 0.5 + 0.5 * sin(_t * 4.0 + k * 0.9)
			draw_circle(bp, thick * 0.26, UIK.INK, true, -1.0, true)
			draw_circle(bp, thick * 0.19, Color(1, 0.95, 0.7).lerp(UIK.GOLD, on), true, -1.0, true)

	## Filled arch: rectangle with a semicircle on top, bottom-centre at (cx, bottom).
	func _arch(cx: float, bottom: float, w: float, h: float, col: Color) -> void:
		var r := w * 0.5
		var top := bottom - h
		draw_circle(Vector2(cx, top + r), r, col, true, -1.0, true)
		draw_rect(Rect2(cx - r, top + r, w, h - r), col)

	func _ellipse(c: Vector2, rx: float, ry: float, col: Color) -> void:
		draw_set_transform(c, 0.0, Vector2(1.0, ry / maxf(rx, 1.0)))
		draw_circle(Vector2.ZERO, rx, col, true, -1.0, true)
		draw_set_transform(Vector2.ZERO)
