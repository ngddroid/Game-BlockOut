## Profile popup: editable player name, Cubie avatar picker (10 colours) and a stats grid.
class_name ProfilePopup
extends GamePopup

const NAME_COLOR := Color("3b2391")
const MAX_NAME := 14

var _avatar: CubieSprite
var _name_edit: LineEdit
var _tiles: Array = []


func _init() -> void:
	super("Profile", true)
	ribbon_style = "purple"


func build() -> void:
	var prof: Dictionary = Save.d["profile"]
	var sel := clampi(int(prof.get("avatar", 5)), 0, 9)
	# ---- avatar + name
	var top := UIK.hbox(28)
	var av_box := UIK.box("night", 44, 0)
	av_box.pad = Vector4(10, 10, 10, 10)
	av_box.custom_minimum_size = Vector2(230, 230)
	_avatar = CubieSprite.new()
	_avatar.color_idx = sel
	_avatar.face_mode = 1
	_avatar.cells = [Vector2i(0, 0)]
	_avatar.pad = 0.18
	av_box.add_child(_avatar)
	top.add_child(av_box)
	var nv := UIK.vbox(10, BoxContainer.ALIGNMENT_CENTER)
	nv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nv.add_child(UIK.label("Your name", 36, Color(UIK.INK, 0.6), "body", HORIZONTAL_ALIGNMENT_LEFT))
	_name_edit = _make_name_edit(str(prof.get("name", "Player")))
	nv.add_child(_name_edit)
	var lvl := UIK.hbox(10)
	lvl.add_child(UIK.icon("map", 46))
	lvl.add_child(UIK.label("Level %s" % UIK.fmt(Save.unlocked()), 40, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_LEFT, 0))
	lvl.add_child(UIK.spacer(0, 16))
	lvl.add_child(UIK.icon("star", 46))
	lvl.add_child(UIK.label(UIK.fmt(Save.total_stars()), 40, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_LEFT, 0))
	nv.add_child(lvl)
	top.add_child(nv)
	body.add_child(top)
	# ---- avatar picker
	body.add_child(_heading("Pick your Cubie"))
	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 18)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_tiles.clear()
	for i in 10:
		var t := _avatar_tile(i)
		grid.add_child(t["box"])
		_tiles.append(t)
	body.add_child(grid)
	_mark_selected(sel)
	# ---- stats
	body.add_child(_heading("Stats"))
	var st: Dictionary = Save.d["stats"]
	var stats := [
		["map", UIK.fmt(Save.d["stars"].size()), "Levels done"],
		["star", UIK.fmt(Save.total_stars()), "Total stars"],
		["trophy", UIK.fmt(int(st.get("perfect", 0))), "Perfect levels"],
		["fire", "x%d" % int(st.get("best_combo", 0)), "Best combo"],
		["cubie", UIK.fmt(int(st.get("exits", 0))), "Cubies freed"],
		["timer", _fmt_playtime(float(st.get("playtime", 0.0))), "Play time"],
		["calendar", UIK.fmt(int(st.get("daily_wins", 0))), "Daily wins"],
		["chest", UIK.fmt(int(Save.d.get("chests_opened", 0))), "Chests opened"],
	]
	var sg := GridContainer.new()
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 18)
	sg.add_theme_constant_override("v_separation", 18)
	sg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cells: Array[Control] = []
	for s in stats:
		var c := _stat_tile(s[0], s[1], s[2])
		sg.add_child(c)
		cells.append(c)
	body.add_child(sg)
	_stagger.call_deferred(cells)


func _stagger(cells: Array[Control]) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	for i in cells.size():
		UIK.pop_in(cells[i], 0.2 + 0.04 * i, 0.7)
	for i in _tiles.size():
		UIK.pop_in(_tiles[i]["box"], 0.12 + 0.025 * i, 0.6)
	await get_tree().create_timer(0.4).timeout
	if is_instance_valid(_avatar):
		_avatar.bounce()


func _heading(t: String) -> Control:
	var h := UIK.hbox(14)
	var l := UIK.label(t, 46, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_LEFT, 0)
	h.add_child(l)
	var line := ColorRect.new()
	line.color = Color(UIK.INK, 0.14)
	line.custom_minimum_size = Vector2(0, 4)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(line)
	return h


func _make_name_edit(text: String) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.max_length = MAX_NAME
	e.placeholder_text = "Your name"
	e.custom_minimum_size = Vector2(0, 112)
	e.alignment = HORIZONTAL_ALIGNMENT_LEFT
	e.context_menu_enabled = false
	e.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_DEFAULT
	e.add_theme_font_override("font", UIK.TITLE_FONT)
	e.add_theme_font_size_override("font_size", 54)
	e.add_theme_color_override("font_color", NAME_COLOR)
	e.add_theme_color_override("font_placeholder_color", Color(NAME_COLOR, 0.35))
	e.add_theme_color_override("caret_color", Color("ff4fae"))
	e.add_theme_color_override("selection_color", Color(1.0, 0.31, 0.68, 0.3))
	e.add_theme_constant_override("caret_width", 4)
	for state in ["normal", "focus", "read_only"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color.WHITE
		sb.border_color = Color("ff4fae") if state == "focus" else UIK.INK
		sb.set_border_width_all(5)
		sb.border_width_bottom = 10
		sb.set_corner_radius_all(32)
		sb.content_margin_left = 30
		sb.content_margin_right = 30
		sb.content_margin_top = 8
		sb.content_margin_bottom = 12
		sb.anti_aliasing = true
		e.add_theme_stylebox_override(state, sb)
	e.text_changed.connect(_on_name_changed)
	e.text_submitted.connect(func(_t):
		_commit_name()
		e.release_focus())
	e.focus_exited.connect(_commit_name)
	e.focus_entered.connect(func(): Audio.sfx("ui_click"))
	return e


func _on_name_changed(t: String) -> void:
	var clean := _sanitize(t)
	if clean != "":
		Save.d["profile"]["name"] = clean
		Save.mark_dirty()


func _sanitize(t: String) -> String:
	var s := t.strip_edges().replace("\n", " ").replace("\t", " ")
	return s.substr(0, MAX_NAME)


func _commit_name() -> void:
	if _name_edit == null:
		return
	var clean := _sanitize(_name_edit.text)
	if clean == "":
		clean = "Player"
		_name_edit.text = clean
	if str(Save.d["profile"].get("name", "")) != clean:
		Save.d["profile"]["name"] = clean
	Save.mark_dirty()
	_notify_shell()


func _avatar_tile(i: int) -> Dictionary:
	var box := UIK.box("card", 34, 0)
	box.pad = Vector4(6, 6, 6, 6)
	box.lip = 8
	box.custom_minimum_size = Vector2(148, 148)
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	var c := CubieSprite.new()
	c.color_idx = i
	c.cells = [Vector2i(0, 0)]
	c.pad = 0.2
	box.add_child(c)
	var down := [false]
	box.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				down[0] = true
			elif down[0]:
				down[0] = false
				if Rect2(Vector2.ZERO, box.size).has_point(ev.position):
					_pick(i))
	return {"box": box, "cubie": c}


func _mark_selected(sel: int) -> void:
	for i in _tiles.size():
		var t: Dictionary = _tiles[i]
		var box: UIBox = t["box"]
		box.style = "gold" if i == sel else "card"
		(t["cubie"] as CubieSprite).face_mode = 5 if i == sel else 0


func _pick(i: int) -> void:
	Audio.sfx("ui_toggle")
	Haptics.tick()
	Save.d["profile"]["avatar"] = i
	Save.mark_dirty()
	_mark_selected(i)
	_avatar.color_idx = i
	_avatar.bounce()
	var t: Dictionary = _tiles[i]
	(t["cubie"] as CubieSprite).bounce(0.8)
	var box: Control = t["box"]
	box.pivot_offset = box.size * 0.5
	var tw := box.create_tween()
	tw.tween_property(box, "scale", Vector2(1.12, 1.12), 0.08)
	tw.tween_property(box, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_notify_shell()


func _stat_tile(icon_name: String, value: String, caption: String) -> Control:
	var b := UIK.box("card", 30, 0)
	b.pad = Vector4(18, 14, 18, 16)
	b.lip = 7
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var h := UIK.hbox(16)
	var ic := UIK.icon(icon_name, 70)
	ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(ic)
	var v := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UIK.label(value, 50, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_LEFT, 0))
	v.add_child(UIK.label(caption, 34, Color(UIK.INK, 0.62), "body", HORIZONTAL_ALIGNMENT_LEFT))
	h.add_child(v)
	b.add_child(h)
	return b


func _fmt_playtime(sec: float) -> String:
	var m := int(sec / 60.0)
	if m < 60:
		return "%dm" % m
	return "%dh %02dm" % [m / 60, m % 60]


func _notify_shell() -> void:
	var s := get_tree().current_scene if is_inside_tree() else null
	if s and s.has_method("refresh_profile"):
		s.call("refresh_profile")


func close() -> void:
	_commit_name()
	super()
