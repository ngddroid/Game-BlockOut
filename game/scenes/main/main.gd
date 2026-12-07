## Main shell: animated world background, top bar (avatar, coins, stars, settings), a 5-tab bottom bar and
## horizontally sliding tab pages. Tabs are separate scripts (scenes/main/tab_*.gd) created lazily and kept.
## Public API for tabs: switch_tab(name), top_bar_height(), bottom_bar_height(), get_tab(name),
## set_bg_world(world) / reset_bg_world() (used by the Journey map to tint the sky per chapter).
extends Control

const TABS := ["shop", "themes", "home", "journey", "rewards"]
const TAB_INFO := {
	"shop": {"label": "Shop", "icon": "shop", "style": "orange"},
	"themes": {"label": "Themes", "icon": "palette", "style": "pink"},
	"home": {"label": "Home", "icon": "home", "style": "gold"},
	"journey": {"label": "Journey", "icon": "map", "style": "blue"},
	"rewards": {"label": "Rewards", "icon": "gift", "style": "purple"},
}
const TOP_H := 168.0
const BAR_H := 188.0
const SETTINGS_SCENE := "res://scenes/settings/settings.tscn"
const PROFILE_SCRIPT := "res://scenes/main/profile_popup.gd"
const ACH_SCRIPT := "res://config/achievements.gd"

var current := ""

var _insets := Vector2.ZERO
var _bg: BgLayer
var _bg_mat: ShaderMaterial
var _bg_cur := {}
var _bg_target := {}
var _pages: Control
var _holders := {}   # name -> holder Control (the thing that slides)
var _page := {}      # name -> tab Control
var _top: Control
var _bar: Control
var _buttons := {}   # name -> TabButton
var _coins: CoinPill
var _stars_label: Label
var _avatar_btn: GameButton
var _avatar: CubieSprite
var _avatar_idx := -1
var _switch_tw: Tween
var _badge_timer := 0.0
var _badge_queued := false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_insets = UIK.safe_insets(get_viewport())

	_bg = UIK.screen_background(_level_for_world())
	_bg_mat = _bg.mat
	add_child(_bg)
	_bg_cur = _world_copy(Skins.world_for(_level_for_world()))
	_bg_target = _bg_cur.duplicate()

	_pages = Control.new()
	_pages.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pages.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pages)

	_build_top_bar()
	_build_bottom_bar()

	Audio.music("music_home")
	Save.coins_changed.connect(func(_v): _queue_badges())
	Save.progress_changed.connect(_on_progress)
	Save.inventory_changed.connect(_queue_badges)

	var start := str(Router.params.get("tab", "home"))
	if OS.is_debug_build() and OS.get_environment("CG_TAB") != "":
		start = OS.get_environment("CG_TAB")
	if not TAB_INFO.has(start):
		start = "home"
	switch_tab(start, true)
	_intro()


# ---------------------------------------------------------------- public API

func top_bar_height() -> float:
	return _insets.x + TOP_H


func bottom_bar_height() -> float:
	return _insets.y + BAR_H


func get_tab(tab_name: String) -> Control:
	return _page.get(tab_name, null)


func switch_tab(tab_name: String, instant: bool = false) -> void:
	if not TAB_INFO.has(tab_name):
		return
	if tab_name == current:
		var p: Control = _page.get(tab_name)
		if p and p.has_method("on_reselect"):
			p.on_reselect()
		return
	var old := current
	current = tab_name
	if tab_name != "journey":
		reset_bg_world()
	for k in _buttons:
		(_buttons[k] as TabButton).set_selected(k == tab_name, not instant)
	if _switch_tw and _switch_tw.is_valid():
		_switch_tw.kill()
	for k in _holders:
		if k != old:
			(_holders[k] as Control).visible = false
		(_holders[k] as Control).position.x = 0.0
		(_holders[k] as Control).modulate = Color.WHITE
	var holder := _ensure_tab(tab_name)
	holder.visible = true
	var page: Control = _page[tab_name]
	if instant or old == "" or not _holders.has(old):
		if _holders.has(old):
			(_holders[old] as Control).visible = false
	else:
		var dir := 1.0 if TABS.find(tab_name) > TABS.find(old) else -1.0
		var old_h: Control = _holders[old]
		var w := maxf(size.x, 1.0)
		holder.position.x = dir * w
		_switch_tw = create_tween().set_parallel(true)
		_switch_tw.tween_property(holder, "position:x", 0.0, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_switch_tw.tween_property(old_h, "position:x", -dir * w, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_switch_tw.tween_property(old_h, "modulate:a", 0.35, 0.42)
		_switch_tw.chain().tween_callback(func():
			old_h.visible = false
			old_h.position.x = 0.0
			old_h.modulate = Color.WHITE)
		Audio.sfx("swipe", 1.25, -10.0)
	if page.has_method("on_shown"):
		page.on_shown()
	_queue_badges()


## Smoothly retint the shell background (Journey map uses this per chapter).
func set_bg_world(world: Dictionary) -> void:
	_bg_target = _world_copy(world)


func reset_bg_world() -> void:
	_bg_target = _world_copy(Skins.world_for(_level_for_world()))


func _level_for_world() -> int:
	return clampi(Save.unlocked(), 1, maxi(1, Levels.count()))


## Android Back: go home first, then let the Router ask to quit.
func on_back() -> bool:
	if current != "home":
		Audio.sfx("ui_back")
		switch_tab("home")
		return true
	return false


# ---------------------------------------------------------------- tabs

func _ensure_tab(tab_name: String) -> Control:
	if _holders.has(tab_name):
		return _holders[tab_name]
	var holder := Control.new()
	holder.name = "Tab_" + tab_name
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pages.add_child(holder)
	_holders[tab_name] = holder
	var page: Control = null
	var path := "res://scenes/main/tab_%s.gd" % tab_name
	if ResourceLoader.exists(path):
		var s = load(path)
		if s is GDScript and (s as GDScript).can_instantiate():
			var inst = (s as GDScript).new()
			if inst is Control:
				page = inst
			elif inst is Node:
				inst.queue_free()
	if page == null:
		page = _placeholder(tab_name)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	_page[tab_name] = page
	holder.add_child(page)
	return holder


func _placeholder(tab_name: String) -> Control:
	var c := Control.new()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.add_child(center)
	var card := UIK.box("glass", 50, 50)
	card.custom_minimum_size = Vector2(760, 0)
	center.add_child(card)
	var v := UIK.vbox(24, BoxContainer.ALIGNMENT_CENTER)
	card.add_child(v)
	v.add_child(UIK.icon(TAB_INFO[tab_name]["icon"], 180))
	v.add_child(UIK.label(TAB_INFO[tab_name]["label"], 80, UIK.GOLD))
	v.add_child(UIK.label("Coming soon!", 44, Color(1, 1, 1, 0.85), "body"))
	return c


func _on_tab_pressed(tab_name: String) -> void:
	Haptics.tap()
	switch_tab(tab_name)


# ---------------------------------------------------------------- top bar

func _build_top_bar() -> void:
	_top = Control.new()
	_top.name = "TopBar"
	_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_top.offset_bottom = top_bar_height()
	add_child(_top)

	# soft shade so scrolled content under the bar stays readable
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.06, 0.03, 0.17, 0.62))
	g.set_color(1, Color(0.06, 0.03, 0.17, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 8
	gt.height = 128
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.offset_bottom = 90
	_top.add_child(shade)

	var row := UIK.hbox(20)
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 30
	row.offset_right = -30
	row.offset_top = _insets.x + 14
	row.offset_bottom = -10
	_top.add_child(row)

	# avatar: a living Cubie in a candy frame
	_avatar_btn = UIK.icon_button("", "gold", 136)
	_avatar_btn.radius = 42
	row.add_child(_avatar_btn)
	_avatar = CubieSprite.new()
	_avatar.cells = [Vector2i(0, 0)]
	_avatar.pad = 0.0  # pad 0 avoids the cubie shader's bounding-box seam
	_avatar.set_anchors_preset(Control.PRESET_FULL_RECT)
	_avatar.offset_left = 24
	_avatar.offset_top = 18
	_avatar.offset_right = -24
	_avatar.offset_bottom = -30
	_avatar_btn.add_child(_avatar)
	_avatar.set_param("shadow", 0.0)
	_refresh_avatar()
	_avatar_btn.pressed.connect(_open_profile)

	_coins = CoinPill.new(true)
	_coins.plus_pressed.connect(func(): switch_tab("shop"))
	row.add_child(_coins)

	row.add_child(_make_star_pill())
	row.add_child(UIK.spacer(0, 0, true))

	var gear := UIK.icon_button("gear", "purple", 126)
	gear.pressed.connect(_open_settings)
	row.add_child(gear)


func _make_star_pill() -> Control:
	var pill := UIK.box("night", 40, 0)
	pill.pad = Vector4(14, 6, 26, 6)
	pill.lip = 6
	pill.shadow_px = 10
	pill.gloss = 0.35
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := UIK.hbox(8)
	pill.add_child(h)
	h.add_child(UIK.icon("star", 70))
	_stars_label = UIK.label(UIK.fmt(Save.total_stars()), 46)
	_stars_label.custom_minimum_size.x = UIK.TITLE_FONT.get_string_size("8,888", HORIZONTAL_ALIGNMENT_LEFT, -1, 46).x + 6
	h.add_child(_stars_label)
	return pill


func _refresh_avatar() -> void:
	var idx := clampi(int(Save.d.get("profile", {}).get("avatar", 5)), 0, Skins.COLORS.size() - 1)
	if idx != _avatar_idx:
		_avatar_idx = idx
		_avatar.color_idx = idx


func _open_profile() -> void:
	var p: Control = null
	if ResourceLoader.exists(PROFILE_SCRIPT):
		var s = load(PROFILE_SCRIPT)
		if s is GDScript and (s as GDScript).can_instantiate():
			var inst = (s as GDScript).new()
			if inst is Control:
				p = inst
	if p == null:
		var gp := GamePopup.new("Profile", true)
		Router.open_popup(gp)
		gp.body.add_child(UIK.body("Your profile is on its way!", 44))
		p = gp
	else:
		Router.open_popup(p)
	if p.has_signal("closed"):
		p.connect("closed", func():
			_refresh_avatar()
			_avatar.bounce())


func _open_settings() -> void:
	if ResourceLoader.exists(SETTINGS_SCENE):
		Router.goto(SETTINGS_SCENE)
	else:
		Router.toast("Settings coming soon!", "gear")


# ---------------------------------------------------------------- bottom bar

func _build_bottom_bar() -> void:
	_bar = Control.new()
	_bar.name = "BottomBar"
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_bar.offset_top = -bottom_bar_height()
	_bar.offset_bottom = 0
	add_child(_bar)

	var plate := UIK.box("night", 64, 0)
	plate.lip = 0
	plate.gloss = 0.22
	plate.shadow_px = 30
	plate.shadow_alpha = 0.55
	plate.set_anchors_preset(Control.PRESET_FULL_RECT)
	plate.offset_left = -24
	plate.offset_right = 24
	plate.offset_bottom = 120
	plate.mouse_filter = Control.MOUSE_FILTER_STOP  # taps on the bar never fall through to the page
	_bar.add_child(plate)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 8
	row.offset_right = -8
	row.offset_bottom = -_insets.y
	_bar.add_child(row)
	for key in TABS:
		var b := TabButton.new(key, TAB_INFO[key], key == "home")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = 1.25 if key == "home" else 1.0
		b.tapped.connect(_on_tab_pressed.bind(key))
		row.add_child(b)
		_buttons[key] = b


# ---------------------------------------------------------------- badges & refresh

func _queue_badges() -> void:
	if _badge_queued:
		return
	_badge_queued = true
	_refresh_badges.call_deferred()


func _refresh_badges() -> void:
	_badge_queued = false
	for key in TABS:
		var n := 0
		var p: Control = _page.get(key)
		if p:
			if p.has_method("badge"):
				n = int(p.badge())
		else:
			n = _fallback_badge(key)
		(_buttons[key] as TabButton).set_badge(n)
	if _stars_label:
		_stars_label.text = UIK.fmt(Save.total_stars())
	_refresh_avatar()


## Best guess for tabs that have not been opened yet (their own badge() takes over once created).
func _fallback_badge(key: String) -> int:
	if key != "rewards":
		return 0
	var n := 0
	var daily: Dictionary = Save.d.get("daily", {})
	var today := Save.today()
	if str(daily.get("last_login", "")) != today or not bool(daily.get("claimed_today", false)):
		n += 1
	if str(daily.get("last_spin", "")) != today:
		n += 1
	if int(Save.d.get("chest_progress", 0)) >= AppConfig.STAR_CHEST_EVERY:
		n += 1
	if ResourceLoader.exists(ACH_SCRIPT):
		var a = load(ACH_SCRIPT)
		if a is GDScript and (a as GDScript).has_method("unclaimed_count"):
			n += int(a.unclaimed_count())
	return n


func _on_progress() -> void:
	if current != "journey":
		reset_bg_world()
	_queue_badges()


func _process(delta: float) -> void:
	_badge_timer += delta
	if _badge_timer > 2.0:
		_badge_timer = 0.0
		_queue_badges()
	# ease the background towards its target world colours
	var k := 1.0 - exp(-delta * 4.0)
	var changed := false
	for key in ["top", "bottom", "a", "b"]:
		var c: Color = _bg_cur[key]
		var t: Color = _bg_target[key]
		if not c.is_equal_approx(t):
			_bg_cur[key] = c.lerp(t, k) if _color_dist(c, t) > 0.002 else t
			changed = true
	if changed:
		_bg_mat.set_shader_parameter("top_color", _bg_cur["top"])
		_bg_mat.set_shader_parameter("bottom_color", _bg_cur["bottom"])
		_bg_mat.set_shader_parameter("accent_a", _bg_cur["a"])
		_bg_mat.set_shader_parameter("accent_b", _bg_cur["b"])


func _world_copy(w: Dictionary) -> Dictionary:
	return {"top": w.get("top", Color.BLACK), "bottom": w.get("bottom", Color.BLACK),
		"a": w.get("a", Color.WHITE), "b": w.get("b", Color.WHITE)}


func _color_dist(a: Color, b: Color) -> float:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b)


func _intro() -> void:
	_top.modulate.a = 0.0
	_bar.modulate.a = 0.0
	await get_tree().process_frame
	var th := top_bar_height()
	var bh := bottom_bar_height()
	_top.position.y = -th * 0.6
	_bar.position.y = _bar.position.y + bh * 0.7
	var bar_y := _bar.position.y - bh * 0.7
	var tw := create_tween().set_parallel(true)
	tw.tween_property(_top, "position:y", 0.0, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(_top, "modulate:a", 1.0, 0.25)
	tw.tween_property(_bar, "position:y", bar_y, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.05)
	tw.tween_property(_bar, "modulate:a", 1.0, 0.25).set_delay(0.05)
	var i := 0
	for key in TABS:
		var b: Control = _buttons[key]
		b.icon_pop(0.18 + i * 0.06)
		i += 1


# ---------------------------------------------------------------- bottom bar button

class TabButton extends Control:
	signal tapped

	var key := ""
	var info: Dictionary
	var big := false
	var selected := false
	var tile: UIBox
	var glow: TextureRect
	var icon: TextureRect
	var label: Label
	var badge: UIBox
	var badge_label: Label
	var _t := 0.0
	var _press := 1.0
	var _pop := 1.0
	var _time := 0.0
	var _tw: Tween
	var _press_tw: Tween
	var _down := false
	var _down_pos := Vector2.ZERO
	var _icon_px := 96.0

	func _init(k: String, inf: Dictionary, is_big: bool) -> void:
		key = k
		info = inf
		big = is_big
		mouse_filter = Control.MOUSE_FILTER_STOP
		_icon_px = 122.0 if big else 96.0

	func _ready() -> void:
		tile = UIK.box(info["style"], 58 if big else 42, 0)
		tile.lip = 10
		tile.shadow_px = 16
		add_child(tile)
		glow = TextureRect.new()
		glow.texture = load("res://assets/textures/soft_circle.png")
		glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
		glow.modulate = Color(1, 1, 1, 0)
		add_child(glow)
		icon = UIK.icon(info["icon"], _icon_px)
		icon.size = Vector2(_icon_px, _icon_px)
		icon.pivot_offset = icon.size * 0.5
		add_child(icon)
		label = UIK.label(info["label"], 36)
		add_child(label)
		badge = UIK.box("red", 30, 0)
		badge.lip = 5
		badge.shadow_px = 8
		badge.pad = Vector4(10, 2, 10, 2)
		badge_label = UIK.label("", 32)
		badge.add_child(badge_label)
		badge.visible = false
		add_child(badge)
		resized.connect(func(): _apply(_t))
		_apply(_t)

	func set_selected(v: bool, animate: bool = true) -> void:
		selected = v
		if _tw and _tw.is_valid():
			_tw.kill()
		if not is_inside_tree() or not animate:
			_apply(1.0 if v else 0.0)
			return
		_tw = create_tween()
		if v:
			_tw.tween_method(_apply, _t, 1.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		else:
			_tw.tween_method(_apply, _t, 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	func set_badge(n: int) -> void:
		if badge == null:
			return
		var show := n > 0
		if show and (not badge.visible or badge_label.text != str(mini(n, 99))):
			badge_label.text = str(mini(n, 99))
			badge.visible = true
			_place_badge()
			badge.pivot_offset = badge.size * 0.5
			badge.scale = Vector2(0.4, 0.4)
			badge.create_tween().tween_property(badge, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		elif not show:
			badge.visible = false

	func icon_pop(delay: float) -> void:
		_pop = 0.0
		_apply(_t)
		var tw := create_tween()
		tw.tween_interval(delay)
		tw.tween_method(func(v: float):
			_pop = v
			_apply(_t), 0.0, 1.0, 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func _apply(t: float) -> void:
		_t = t
		if tile == null:
			return
		var w := size.x
		var h := size.y
		var tc := clampf(t, 0.0, 1.0)
		var icon_c: Vector2
		if big:
			var ts := 176.0 * (1.0 + 0.06 * t)
			tile.size = Vector2(ts, ts)
			tile.position = Vector2((w - ts) * 0.5, -54.0 - 16.0 * t)
			tile.pivot_offset = tile.size * 0.5
			tile.scale = Vector2.ONE * _pop
			icon_c = Vector2(w * 0.5, tile.position.y + (ts - tile.lip) * 0.5)
		else:
			var tw := minf(w - 12.0, 196.0)
			var th := h + 6.0
			tile.size = Vector2(tw, th)
			tile.position = Vector2((w - tw) * 0.5, -26.0 + (1.0 - tc) * 30.0)
			tile.pivot_offset = Vector2(tw * 0.5, th)
			tile.scale = Vector2(lerpf(0.6, 1.0, t), lerpf(0.6, 1.0, t))
			tile.modulate.a = tc
			tile.visible = tc > 0.01
			icon_c = Vector2(w * 0.5, lerpf(74.0, 54.0, t))
		var s := (1.0 + (0.14 if big else 0.22) * t) * _press * _pop
		icon.scale = Vector2(s, s)
		icon.position = icon_c - icon.size * 0.5
		var gs := _icon_px * 2.4
		glow.size = Vector2(gs, gs)
		glow.position = icon_c - glow.size * 0.5
		var gcol: Color = UIK.STYLES[info["style"]][0]
		glow.modulate = Color(gcol.r, gcol.g, gcol.b, 0.75 * tc)
		label.size = Vector2(w, 50)
		label.position = Vector2(0, h - 62.0 - 4.0 * t)
		label.modulate = Color(0.72, 0.66, 0.95, 0.9).lerp(Color.WHITE, tc)
		label.pivot_offset = label.size * 0.5
		label.scale = Vector2.ONE * lerpf(0.9, 1.05, tc)
		_place_badge()

	func _place_badge() -> void:
		if badge == null or not badge.visible or icon == null:
			return
		badge.size = badge.get_combined_minimum_size().max(Vector2(54, 54))
		var c := icon.position + icon.size * 0.5
		badge.position = c + Vector2(_icon_px * 0.3, -_icon_px * 0.62)

	func _process(delta: float) -> void:
		if not selected:
			return
		_time += delta
		var p := 1.0 + 0.06 * sin(_time * 3.0)
		glow.scale = Vector2(p, p)
		glow.pivot_offset = glow.size * 0.5

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			if ev.pressed:
				_down = true
				_down_pos = ev.position
				_squash(true)
			elif _down:
				_down = false
				_squash(false)
				if Rect2(Vector2(0, -60), size + Vector2(0, 60)).has_point(ev.position):
					Audio.sfx("ui_click")
					tapped.emit()
		elif ev is InputEventMouseMotion and _down and ev.position.distance_to(_down_pos) > 40.0:
			_down = false
			_squash(false)

	func _squash(down: bool) -> void:
		if _press_tw and _press_tw.is_valid():
			_press_tw.kill()
		_press_tw = create_tween()
		var to := 0.84 if down else 1.0
		var tr := Tween.TRANS_QUAD if down else Tween.TRANS_ELASTIC
		_press_tw.tween_method(func(v: float):
			_press = v
			_apply(_t), _press, to, 0.08 if down else 0.4).set_trans(tr).set_ease(Tween.EASE_OUT)
