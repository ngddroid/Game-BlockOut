## Settings screen: audio / haptics / colour-symbol toggles, How to Play, legal pages and progress reset.
extends Control

const MAIN := "res://scenes/main/main.tscn"
const ONBOARDING := "res://scenes/onboarding/onboarding.tscn"
const LEGAL := "res://scenes/legal/legal.tscn"
const SELF := "res://scenes/settings/settings.tscn"

## key, title, subtitle, icon on, icon off, badge style
const TOGGLES := [
	["music", "Music", "Background tunes", "music_on", "music_off", "pink"],
	["sfx", "Sound", "Sound effects", "sound_on", "sound_off", "blue"],
	["haptics", "Vibration", "Buzz on taps", "vibrate", "vibrate", "orange"],
	["colorblind", "Colour symbols", "Show shapes on Cubies", "eye", "eye", "teal"],
]

var _peeker: CubieSprite
var _anim_targets: Array[Control] = []
var _leaving := false


## Candy on/off switch with a springy knob. Purely visual; the row it sits in handles taps.
class CandySwitch extends Control:
	signal toggled(on: bool)
	var on := false
	var _t := 0.0      # 0 off .. 1 on (animated)
	var _squish := 0.0
	var _tw: Tween
	const ON_TOP := Color("8ef56b")
	const ON_BOT := Color("3fc43a")
	const ON_LIP := Color("23862a")
	const OFF_TOP := Color("cfc9e6")
	const OFF_BOT := Color("a49fc0")
	const OFF_LIP := Color("6e6992")

	func _init(start: bool) -> void:
		on = start
		_t = 1.0 if start else 0.0
		custom_minimum_size = Vector2(164, 92)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER

	func set_on(v: bool, animate: bool = true) -> void:
		if v == on:
			return
		on = v
		if _tw:
			_tw.kill()
		if not animate:
			_t = 1.0 if v else 0.0
			queue_redraw()
			return
		_tw = create_tween().set_parallel(true)
		_tw.tween_method(_set_t, _t, 1.0 if v else 0.0, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_tw.tween_method(_set_squish, 1.0, 0.0, 0.34).set_trans(Tween.TRANS_SINE)
		toggled.emit(v)

	func _set_t(v: float) -> void:
		_t = v
		queue_redraw()

	func _set_squish(v: float) -> void:
		_squish = sin(v * PI)
		queue_redraw()

	func _draw() -> void:
		var s := size
		var r := s.y * 0.5
		var k := clampf(_t, 0.0, 1.0)
		var lip := 8.0
		# outer ink + lip
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(int(r))
		sb.bg_color = UIK.INK
		sb.anti_aliasing = true
		draw_style_box(sb, Rect2(Vector2.ZERO, s))
		var inner := Rect2(Vector2(5, 5), s - Vector2(10, 10))
		var lsb := StyleBoxFlat.new()
		lsb.set_corner_radius_all(int(r - 5))
		lsb.bg_color = OFF_LIP.lerp(ON_LIP, k)
		draw_style_box(lsb, inner)
		var face := Rect2(inner.position, inner.size - Vector2(0, lip))
		var fsb := StyleBoxFlat.new()
		fsb.set_corner_radius_all(int(r - 5))
		fsb.bg_color = OFF_BOT.lerp(ON_BOT, k)
		draw_style_box(fsb, face)
		var gl := StyleBoxFlat.new()
		gl.set_corner_radius_all(int(r * 0.5))
		gl.bg_color = Color(OFF_TOP.lerp(ON_TOP, k), 0.9)
		draw_style_box(gl, Rect2(face.position + Vector2(14, 6), Vector2(face.size.x - 28, face.size.y * 0.36)))
		# ON / OFF text
		var f := UIK.TITLE_FONT
		var fs := 30
		var off_w := f.get_string_size("OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var ty := face.position.y + face.size.y * 0.5 + fs * 0.36
		draw_string_outline(f, Vector2(26, ty), "ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(UIK.INK, k))
		draw_string(f, Vector2(26, ty), "ON", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, k))
		draw_string_outline(f, Vector2(s.x - 24 - off_w, ty), "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 6, Color(UIK.INK, 1.0 - k))
		draw_string(f, Vector2(s.x - 24 - off_w, ty), "OFF", HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 1.0 - k))
		# knob
		var kr := r - 9.0
		var x := lerpf(r, s.x - r, _t)
		var c := Vector2(x, r - 3.0)
		draw_set_transform(c, 0.0, Vector2(1.0 + 0.22 * _squish, 1.0 - 0.1 * _squish))
		draw_circle(Vector2(0, 5), kr + 4.0, Color(0.05, 0.02, 0.15, 0.35))
		draw_circle(Vector2.ZERO, kr + 5.0, UIK.INK)
		draw_circle(Vector2.ZERO, kr, Color("e9e3f7"))
		draw_circle(Vector2(0, -3), kr - 3.0, Color.WHITE)
		draw_circle(Vector2(-kr * 0.32, -kr * 0.36), kr * 0.26, Color(1, 1, 1, 1))
		var dot := Color("3fc43a").lerp(Color("ff8fa0"), 1.0 - k)
		draw_circle(Vector2(0, -1), kr * 0.28, Color(dot, 0.9))
		draw_set_transform(Vector2.ZERO)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Audio.music("music_home")
	add_child(UIK.screen_background(1))
	_build()
	await get_tree().process_frame
	var i := 0
	for c in _anim_targets:
		UIK.pop_in(c, 0.04 + i * 0.07)
		i += 1
	_peek_in()


func _build() -> void:
	var ins := UIK.safe_insets(get_viewport())
	var m := UIK.margin(36, int(ins.x) + 30, 36, int(ins.y) + 24)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var col := UIK.vbox(22)
	m.add_child(col)

	# header
	var head := UIK.hbox(16)
	var back := UIK.icon_button("back", "purple", 120)
	back.sound = "ui_back"
	back.pressed.connect(_go_back)
	head.add_child(back)
	var title := UIK.label("Settings", 100, Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var gear := UIK.icon("gear", 110)
	gear.custom_minimum_size = Vector2(120, 120)
	gear.resized.connect(func(): gear.pivot_offset = gear.size * 0.5)
	head.add_child(gear)
	gear.create_tween().set_loops().tween_property(gear, "rotation", TAU, 9.0).from(0.0)
	col.add_child(head)
	_anim_targets.append(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = false
	col.add_child(scroll)
	var inner := UIK.margin(10, 104, 10, 30)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	var list := UIK.vbox(28)
	inner.add_child(list)

	# toggle card with a Cubie peeking over its top edge
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_child(holder)
	_peeker = CubieSprite.new()
	_peeker.pad = 0.42
	_peeker.cells = [Vector2i(0, 0), Vector2i(1, 0)]
	_peeker.color_idx = 7
	_peeker.face_mode = 0
	_peeker.size = Vector2(2.84, 1.84) * 116.0
	_peeker.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_peeker.position = Vector2(0, 0)
	holder.add_child(_peeker)
	var card := UIK.box("card", 48, 0)
	card.pad = Vector4(34, 18, 30, 22)
	card.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.add_child(card)
	var rows := UIK.vbox(0)
	card.add_child(rows)
	for k in TOGGLES.size():
		if k > 0:
			var sep := ColorRect.new()
			sep.color = Color("e6def8")
			sep.custom_minimum_size = Vector2(0, 4)
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			rows.add_child(sep)
		rows.add_child(_toggle_row(TOGGLES[k]))
	card.minimum_size_changed.connect(func(): holder.custom_minimum_size.y = card.get_combined_minimum_size().y)
	holder.custom_minimum_size.y = card.get_combined_minimum_size().y
	holder.resized.connect(func(): _peeker.position = Vector2(holder.size.x - _peeker.size.x - 50, -_peeker.size.y + 116.0 * 0.42 + 22))
	_anim_targets.append(holder)

	list.add_child(UIK.spacer(6))
	var btns := [
		["How to Play", "blue", "info", _how_to_play],
		["Terms of Use", "purple", "document", func(): _open_legal("terms")],
		["Privacy Policy", "purple", "shield", func(): _open_legal("privacy")],
		["Reset Progress", "red", "restart", _reset],
	]
	for b in btns:
		var gb := UIK.button(b[0], b[1], Vector2(860, 140), b[2], 52)
		gb.icon_px = 76.0
		gb.pressed.connect(b[3])
		list.add_child(gb)
		_anim_targets.append(gb)

	# footer (pushed to the bottom on tall screens)
	list.add_child(UIK.spacer(30, 0, true))
	var foot := UIK.vbox(4, BoxContainer.ALIGNMENT_CENTER)
	foot.add_child(UIK.label(AppConfig.APP_NAME, 54, UIK.GOLD))
	var ver := UIK.label("Version %s  ·  %s" % [AppConfig.VERSION, AppConfig.STUDIO], 36, Color(1, 1, 1, 0.85), "body")
	ver.label_settings = _text_settings(36, Color(1, 1, 1, 0.88), 500)
	foot.add_child(ver)
	list.add_child(foot)
	_anim_targets.append(foot)


static func _font(weight: int) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = UIK.BODY_FONT
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return fv


static func _text_settings(px: int, color: Color, weight: int = 500, title := false) -> LabelSettings:
	var s := LabelSettings.new()
	s.font = UIK.TITLE_FONT if title else _font(weight)
	s.font_size = px
	s.font_color = color
	return s


func _toggle_row(spec: Array) -> Control:
	var key: String = spec[0]
	var on := bool(Save.setting(key))
	var row := UIK.hbox(26)
	row.custom_minimum_size = Vector2(0, 156)
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	var badge := UIK.box(spec[5], 32, 0)
	badge.lip = 8
	badge.custom_minimum_size = Vector2(104, 104)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := UIK.icon(spec[3] if on else spec[4], 70)
	badge.add_child(ic)
	row.add_child(badge)
	var texts := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := Label.new()
	t.text = spec[1]
	t.label_settings = _text_settings(52, Color("2e2068"), 0, true)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.add_child(t)
	var sub := Label.new()
	sub.text = spec[2]
	sub.label_settings = _text_settings(36, Color("7a6fae"), 500)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	texts.add_child(sub)
	row.add_child(texts)
	var sw := CandySwitch.new(on)
	row.add_child(sw)
	_dim_badge(badge, ic, spec, on)
	# whole row is the tap target (cancels if the finger drags, so the list still scrolls)
	var state := {"down": false, "pos": Vector2.ZERO}
	row.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				state["down"] = true
				state["pos"] = ev.global_position
			elif state["down"]:
				state["down"] = false
				_flip(key, sw, badge, ic, spec)
		elif ev is InputEventMouseMotion and state["down"]:
			if ev.global_position.distance_to(state["pos"]) > 28.0:
				state["down"] = false)
	return row


func _flip(key: String, sw: CandySwitch, badge: UIBox, ic: TextureRect, spec: Array) -> void:
	var v := not sw.on
	if key == "sfx" and not v:
		Audio.sfx("ui_toggle")     # last click before muting
	Save.set_setting(key, v)
	if not (key == "sfx" and not v):
		Audio.sfx("ui_toggle")
	if key == "haptics" and v:
		Haptics.tap()
	else:
		Haptics.tick()
	sw.set_on(v)
	_dim_badge(badge, ic, spec, v)
	badge.pivot_offset = badge.size * 0.5
	var tw := badge.create_tween()
	tw.tween_property(badge, "scale", Vector2(1.18, 0.86), 0.07)
	tw.tween_property(badge, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	if _peeker:
		_peeker.face_mode = 5 if v else 3
		_peeker.bounce(0.8)
		var ft := _peeker.create_tween()
		ft.tween_interval(0.9)
		ft.tween_callback(func(): _peeker.face_mode = 0)


func _dim_badge(badge: UIBox, ic: TextureRect, spec: Array, on: bool) -> void:
	ic.texture = UIK.icon_tex(spec[3] if on else spec[4])
	badge.style = spec[5] if on else "gray"
	ic.modulate = Color.WHITE if on else Color(1, 1, 1, 0.75)


func _peek_in() -> void:
	if _peeker == null:
		return
	var home := _peeker.position
	_peeker.position = home + Vector2(0, 120)
	_peeker.modulate.a = 0.0   # hidden until the card in front of it is fully opaque
	var tw := _peeker.create_tween()
	tw.tween_interval(0.45)
	tw.tween_property(_peeker, "modulate:a", 1.0, 0.01)
	tw.tween_property(_peeker, "position", home, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func(): _peeker.bounce(0.6))
	# idle: peek around now and then
	var idle := _peeker.create_tween().set_loops()
	idle.tween_interval(2.6)
	idle.tween_property(_peeker, "rotation", deg_to_rad(-7), 0.3).set_trans(Tween.TRANS_SINE)
	idle.tween_interval(0.6)
	idle.tween_property(_peeker, "rotation", deg_to_rad(5), 0.4).set_trans(Tween.TRANS_SINE)
	idle.tween_property(_peeker, "rotation", 0.0, 0.3).set_trans(Tween.TRANS_SINE)


# ---------------------------------------------------------------- actions

func _how_to_play() -> void:
	_nav(ONBOARDING, {"replay": true})


func _open_legal(doc: String) -> void:
	_nav(LEGAL, {"doc": doc, "back": SELF})


func _reset() -> void:
	if _peeker:
		_peeker.face_mode = 2
	Router.confirm("Reset Progress?", "All levels, stars, coins and themes will be lost. This can't be undone!",
		"Reset", func():
			Save.reset_progress()
			Audio.sfx("ui_back")
			Haptics.heavy()
			Router.toast("Progress reset", "restart")
			if _peeker:
				_peeker.face_mode = 3
				_peeker.bounce(), "Cancel", "red")


func _nav(path: String, params: Dictionary = {}) -> void:
	if _leaving:
		return
	_leaving = true
	Router.goto(path, params)


func _go_back() -> void:
	_nav(MAIN, {"tab": "home"})


func on_back() -> bool:
	_go_back()
	return true
