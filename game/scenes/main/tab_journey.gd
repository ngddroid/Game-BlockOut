## Journey tab: a virtualised level map for up to 10,000 levels. Level 1 sits at the bottom and the winding
## candy road climbs upward, grouped into chapters of 100 with world banners and a per-chapter sky tint.
## Only the nodes on screen (plus a margin) exist; they are pooled and recycled while you drag. Drag
## scrolling has inertia and rubber-band edges; a floating button jumps back to the current level.
extends Control

const GAME_SCENE := "res://scenes/game/game.tscn"
const PER := 100
const STEP := 232.0           # vertical distance between level nodes
const GAP := 440.0            # room for a chapter banner below each chapter's first level
const R := 68.0               # node radius
const R_CUR := 86.0           # current level node radius
const MARGIN := 360.0         # build nodes this far beyond the screen edges
const END_ROOM := 330.0       # space above the last level for the "more soon" sign
const CHAPTER_STYLE := ["teal", "orange", "blue", "pink", "teal", "gold", "blue", "pink", "teal", "green"]
const LOCKED_COLS := [Color("aaa4cc"), Color("7c76a6"), Color("4b4577")]

enum { LOCKED, OPEN, DONE, CURRENT }

var _count := 0
var _scroll := 0.0
var _vel := 0.0
var _pressing := false
var _dragging := false
var _press_pos := Vector2.ZERO
var _last_pos := Vector2.ZERO
var _last_us := 0
var _press_node: LevelNode = null
var _scroll_tw: Tween
var _lo := 1
var _hi := 0
var _active := {}            # level -> LevelNode
var _pool: Array[LevelNode] = []
var _banners := {}           # chapter -> ChapterBanner
var _banner_pool: Array[ChapterBanner] = []
var _tiers := {}             # level -> tier (decoded lazily, only for visible levels)
var _path: PathLayer
var _sparks: SparkleLayer   # twinkles redraw every frame; the road only when the view moves
var _banner_layer: Control
var _node_layer: Control
var _avatar: CubieSprite
var _end_sign: UIBox
var _jump: GameButton
var _jump_dir := 0
var _jump_arrow: TextureRect
var _jump_label: Label
var _jump_tw: Tween
var _top_h := 180.0
var _bot_h := 200.0
var _centered := false
var _t := 0.0
var _hop_t := 0.0
var _world_key := ""


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_count = Levels.count()

	_path = PathLayer.new()
	_path.j = self
	_path.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_path)
	_sparks = SparkleLayer.new()
	_sparks.j = self
	_sparks.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_sparks)
	_banner_layer = _layer()
	_node_layer = _layer()

	_avatar = CubieSprite.new()
	_avatar.cells = [Vector2i(0, 0)]
	_avatar.pad = 0.0  # pad 0 avoids the cubie shader's bounding-box seam
	_avatar.size = Vector2(108, 108)
	_avatar.face_mode = 5
	_avatar.visible = false
	add_child(_avatar)
	_avatar.set_param("shadow", 0.0)

	_end_sign = UIK.box("night", 44, 0)
	_end_sign.pad = Vector4(40, 22, 40, 26)
	var ev := UIK.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	var sleepy := CubieSprite.new()
	sleepy.cells = [Vector2i(0, 0), Vector2i(1, 0)]
	sleepy.face_mode = 4
	sleepy.color_idx = 7
	sleepy.pad = 0.0
	sleepy.custom_minimum_size = Vector2(150, 75)
	sleepy.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ev.add_child(sleepy)
	sleepy.set_param("shadow", 0.0)
	ev.add_child(UIK.label("More levels soon!" if _count < AppConfig.MAX_LEVEL else "You reached the top!", 54, UIK.GOLD))
	ev.add_child(UIK.label("New worlds are being built", 34, Color(1, 1, 1, 0.85), "body"))
	_end_sign.add_child(ev)
	add_child(_end_sign)

	_jump = UIK.button("", "green", Vector2(370, 124), "", 46)
	_jump.visible = false
	_jump.pressed.connect(scroll_to_current)
	add_child(_jump)
	# own content so the arrow can rotate (containers reset child rotation)
	var jh := UIK.hbox(12, BoxContainer.ALIGNMENT_CENTER)
	jh.set_anchors_preset(Control.PRESET_FULL_RECT)
	jh.offset_bottom = -_jump.lip
	_jump.add_child(jh)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(60, 60)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	jh.add_child(holder)
	_jump_arrow = UIK.icon("play", 60)
	_jump_arrow.size = Vector2(60, 60)
	_jump_arrow.pivot_offset = Vector2(30, 30)
	holder.add_child(_jump_arrow)
	_jump_label = UIK.label("Level 1", 46)
	jh.add_child(_jump_label)

	if _count == 0:
		var l := UIK.label("Levels are missing.\nPlease reinstall the game.", 48)
		l.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(l)

	Save.progress_changed.connect(_on_progress)
	resized.connect(_on_resized)
	_on_resized.call_deferred()


func _layer() -> Control:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(c)
	return c


# ---------------------------------------------------------------- shell hooks

func on_shown() -> void:
	_refresh_all()
	if not _centered and size.y > 0.0:
		_center_now()
	_update_view()
	_apply_world(true)


func on_reselect() -> void:
	scroll_to_current()


func badge() -> int:
	return 0


func _shell() -> Node:
	var n: Node = get_parent()
	while n and not n.has_method("switch_tab"):
		n = n.get_parent()
	return n if n else get_tree().current_scene


# ---------------------------------------------------------------- map geometry

func _chapters() -> int:
	return ceili(_count / float(PER))


func _bottom_pad() -> float:
	return _bot_h + 20.0


func _chapter_base(c: int) -> float:
	return _bottom_pad() + c * (GAP + PER * STEP)


func _level_y(n: int) -> float:
	var c := (n - 1) / PER
	var i := (n - 1) % PER
	return _chapter_base(c) + GAP + i * STEP + STEP * 0.5


func _banner_y(c: int) -> float:
	return _chapter_base(c) + GAP * 0.5 + 6.0


func _level_x(n: int) -> float:
	var amp := minf(size.x * 0.3, 330.0)
	var k := float(n - 1)
	return size.x * 0.5 + amp * sin(k * 0.82 + 0.9) * (0.78 + 0.22 * sin(k * 0.21 + 1.0))


func _sy(map_y: float) -> float:
	return size.y - (map_y - _scroll)


func _pt(n: int) -> Vector2:
	return Vector2(_level_x(n), _sy(_level_y(n)))


func _max_scroll() -> float:
	if _count == 0:
		return 0.0
	return maxf(0.0, _level_y(_count) + END_ROOM + _top_h + 40.0 - size.y)


func _level_at(map_y: float) -> int:
	var span := GAP + PER * STEP
	var c := clampi(int(floor((map_y - _bottom_pad()) / span)), 0, maxi(0, _chapters() - 1))
	var o := map_y - _chapter_base(c) - GAP
	var i := clampi(int(floor(o / STEP)), 0, PER - 1)
	return clampi(c * PER + i + 1, 1, maxi(1, _count))


func _current() -> int:
	return mini(Save.unlocked(), _count)


func _state(n: int) -> int:
	var cur := Save.unlocked()
	if n == cur:
		return CURRENT
	if n < cur or Save.stars_for(n) > 0:
		return DONE
	if Save.is_unlocked(n):
		return OPEN
	return LOCKED


func _tier(n: int) -> int:
	if not _tiers.has(n):
		_tiers[n] = int(Levels.get_level(n).get("tier", 0))
	return _tiers[n]


func _style_of(n: int) -> String:
	return CHAPTER_STYLE[Skins.world_index(n) % CHAPTER_STYLE.size()]


func _cols_of(n: int) -> Array:
	return UIK.STYLES[_style_of(n)]


# ---------------------------------------------------------------- view

func _on_resized() -> void:
	if size.y <= 0.0:
		return
	var s := _shell()
	if s and s.has_method("top_bar_height"):
		_top_h = float(s.top_bar_height())
		_bot_h = float(s.bottom_bar_height())
	if not _centered:
		_center_now()
	_scroll = clampf(_scroll, 0.0, _max_scroll())
	_update_view()


func _center_now() -> void:
	if _count == 0 or size.y <= 0.0:
		return
	_centered = true
	_scroll = clampf(_target_for(_current()), 0.0, _max_scroll())
	_vel = 0.0


func _target_for(n: int) -> float:
	# put level n in the middle of the area between the bars
	var mid := (_top_h + (size.y - _bot_h)) * 0.5
	return _level_y(n) - (size.y - mid)


func scroll_to_current() -> void:
	if _count == 0:
		return
	_vel = 0.0
	if _scroll_tw and _scroll_tw.is_valid():
		_scroll_tw.kill()
	var target := clampf(_target_for(_current()), 0.0, _max_scroll())
	var dist := absf(target - _scroll)
	var dur := clampf(0.35 + dist / 9000.0, 0.35, 1.1)
	_scroll_tw = create_tween()
	_scroll_tw.tween_method(_set_scroll, _scroll, target, dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_scroll_tw.tween_callback(func():
		if _active.has(_current()):
			(_active[_current()] as LevelNode).celebrate()
		_avatar_hop())
	Audio.sfx("swipe", 0.9, -6.0)


func _set_scroll(v: float) -> void:
	_scroll = v
	_update_view()


func _update_view() -> void:
	if _count == 0 or size.y <= 0.0:
		return
	var lo := _level_at(_scroll - MARGIN)
	var hi := _level_at(_scroll + size.y + MARGIN)
	for n in _active.keys():
		if n < lo or n > hi:
			_release(n)
	for n in range(lo, hi + 1):
		if not _active.has(n):
			_acquire(n)
	_lo = lo
	_hi = hi
	for n in _active:
		var nd: LevelNode = _active[n]
		var p := _pt(n)
		nd.position = p - nd.size * 0.5
		nd.modulate.a = _top_fade(p.y)

	# chapter banners
	var c0 := (lo - 1) / PER
	var c1 := mini((hi - 1) / PER + 1, _chapters() - 1)
	for c in _banners.keys():
		if c < c0 or c > c1 or not _banner_visible(c):
			var b: ChapterBanner = _banners[c]
			b.visible = false
			_banner_pool.append(b)
			_banners.erase(c)
	for c in range(c0, c1 + 1):
		if _banner_visible(c) and not _banners.has(c):
			var b: ChapterBanner = _banner_pool.pop_back() if not _banner_pool.is_empty() else _new_banner()
			b.visible = true
			b.setup(c)
			_banners[c] = b
	for c in _banners:
		var b: ChapterBanner = _banners[c]
		b.position = Vector2((size.x - b.size.x) * 0.5, _sy(_banner_y(c)) - b.size.y * 0.5)
		b.modulate.a = _top_fade(b.position.y + b.size.y * 0.5)

	# avatar on the current level
	var cur := Save.unlocked()
	_avatar.visible = cur <= _count and _active.has(cur)
	if _avatar.visible:
		_place_avatar()

	# end sign
	var end_y := _sy(_level_y(_count) + END_ROOM * 0.62)
	_end_sign.size = _end_sign.get_combined_minimum_size()
	_end_sign.position = Vector2((size.x - _end_sign.size.x) * 0.5, end_y - _end_sign.size.y * 0.5)
	_end_sign.visible = end_y > -300.0 and end_y < size.y + 300.0
	_end_sign.modulate.a = _top_fade(end_y)

	_update_jump()
	_path.queue_redraw()
	_apply_world(false)


## 1 below the top bar, fading to 0 as content slides under it.
func _top_fade(y: float) -> float:
	return clampf((y - (_top_h - 120.0)) / 150.0, 0.0, 1.0)


func _banner_visible(c: int) -> bool:
	var y := _sy(_banner_y(c))
	return y > -260.0 and y < size.y + 260.0


func _acquire(n: int) -> void:
	var nd: LevelNode
	if _pool.is_empty():
		nd = LevelNode.new()
		_node_layer.add_child(nd)
	else:
		nd = _pool.pop_back()
		nd.visible = true
	_active[n] = nd
	_setup_node(nd, n)


func _release(n: int) -> void:
	var nd: LevelNode = _active[n]
	_active.erase(n)
	nd.visible = false
	nd.reset_fx()
	if nd == _press_node:
		_press_node = null
	_pool.append(nd)


func _setup_node(nd: LevelNode, n: int) -> void:
	var st := _state(n)
	var cols: Array = LOCKED_COLS if st == LOCKED else _cols_of(n)
	nd.setup(n, st, Save.stars_for(n), _tier(n), n % AppConfig.MILESTONE_EVERY == 0, cols)


func _refresh_all() -> void:
	for n in _active:
		_setup_node(_active[n], n)
	for c in _banners:
		(_banners[c] as ChapterBanner).setup(c)


func _on_progress() -> void:
	_refresh_all()
	_update_view()


func _new_banner() -> ChapterBanner:
	var b := ChapterBanner.new()
	b.j = self
	_banner_layer.add_child(b)
	return b


func _place_avatar() -> void:
	var cur := Save.unlocked()
	var p := _pt(cur)
	var hop := 0.0
	var sq := 0.0
	var ph := _hop_t
	if ph < 0.55:
		hop = -sin(ph / 0.55 * PI) * 46.0
	elif ph < 0.75:
		sq = sin((ph - 0.55) / 0.2 * PI) * 0.12
	_avatar.position = p + Vector2(-_avatar.size.x * 0.5, -R_CUR - _avatar.size.y + 8.0 + hop)
	_avatar.pivot_offset = Vector2(_avatar.size.x * 0.5, _avatar.size.y)
	_avatar.scale = Vector2(1.0 + sq, 1.0 - sq)
	var idx := clampi(int(Save.d["profile"].get("avatar", 5)), 0, 9)
	if _avatar.color_idx != idx:
		_avatar.color_idx = idx


func _avatar_hop() -> void:
	_hop_t = 0.0


func _update_jump() -> void:
	var cur := _current()
	var dir := 0
	if cur >= 1:
		var y := _sy(_level_y(cur))
		if y < _top_h - 260.0:
			dir = -1   # current level is above the view
		elif y > size.y - _bot_h + 260.0:
			dir = 1    # below the view
	if dir == _jump_dir:
		return
	_jump_dir = dir
	if _jump_tw and _jump_tw.is_valid():
		_jump_tw.kill()
	if dir == 0:
		_jump_tw = create_tween()
		_jump_tw.tween_property(_jump, "scale", Vector2(0.3, 0.3), 0.14)
		_jump_tw.tween_callback(func(): _jump.visible = false)
		return
	_jump_label.text = "Level %d" % cur
	_jump_arrow.rotation = -PI * 0.5 if dir < 0 else PI * 0.5
	_jump.size = _jump.get_combined_minimum_size()
	var x := size.x - _jump.size.x - 34.0
	var y2 := _top_h + 24.0 if dir < 0 else size.y - _bot_h - _jump.size.y - 40.0
	_jump.position = Vector2(x, y2)
	_jump.pivot_offset = _jump.size * 0.5
	_jump.visible = true
	_jump.scale = Vector2(0.3, 0.3)
	_jump_tw = create_tween()
	_jump_tw.tween_property(_jump, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _apply_world(force: bool) -> void:
	if not is_visible_in_tree():
		return
	var s := _shell()
	if s == null or not s.has_method("set_bg_world") or str(s.get("current")) != "journey":
		return
	var span := GAP + PER * STEP
	var cy := _scroll + size.y * 0.5
	var c0 := clampi(int(floor((cy - _banner_y(0)) / span)), 0, maxi(0, _chapters() - 1))
	var next_y := _banner_y(c0 + 1)
	var t := clampf(1.0 - (next_y - cy) / (size.y * 0.7), 0.0, 1.0)
	if c0 + 1 >= _chapters():
		t = 0.0
	var a: Dictionary = Skins.WORLDS[c0 % Skins.WORLDS.size()]
	var b: Dictionary = Skins.WORLDS[(c0 + 1) % Skins.WORLDS.size()]
	var key := "%d:%.2f" % [c0, t]
	if key == _world_key and not force:
		return
	_world_key = key
	s.set_bg_world({"top": (a["top"] as Color).lerp(b["top"], t), "bottom": (a["bottom"] as Color).lerp(b["bottom"], t),
		"a": (a["a"] as Color).lerp(b["a"], t), "b": (a["b"] as Color).lerp(b["b"], t)})


# ---------------------------------------------------------------- input & motion

func _gui_input(ev: InputEvent) -> void:
	if _count == 0:
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			_stop_tween()
			_vel += 1600.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1600.0
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_stop_tween()
			_pressing = true
			_dragging = false
			_vel = 0.0
			_press_pos = mb.position
			_last_pos = mb.position
			_last_us = Time.get_ticks_usec()
			_press_node = _node_at(mb.position)
			if _press_node:
				_press_node.set_pressed(true)
		elif _pressing:
			_pressing = false
			if _press_node:
				_press_node.set_pressed(false)
			if not _dragging:
				var nd := _node_at(mb.position)
				if nd and not (_jump.visible and _jump.get_rect().grow(10).has_point(mb.position)):
					_on_level_tap(nd.n)
				else:
					_avatar.look_at_point(get_global_transform() * mb.position)
			elif Time.get_ticks_usec() - _last_us > 90000:
				_vel = 0.0
			_dragging = false
			_press_node = null
		accept_event()
	elif ev is InputEventMouseMotion and _pressing:
		var mm := ev as InputEventMouseMotion
		if not _dragging and mm.position.distance_to(_press_pos) > 22.0:
			_dragging = true
			if _press_node:
				_press_node.set_pressed(false)
				_press_node = null
			_last_pos = mm.position
			_last_us = Time.get_ticks_usec()
		if _dragging:
			var now := Time.get_ticks_usec()
			var dt := maxf(0.001, float(now - _last_us) / 1000000.0)
			var dy := mm.position.y - _last_pos.y
			var out := _scroll < 0.0 or _scroll > _max_scroll()
			_scroll += dy * (0.4 if out else 1.0)
			_vel = lerpf(_vel, clampf(dy / dt, -12000.0, 12000.0), 0.4)
			_last_us = now
			_last_pos = mm.position
			_update_view()
		accept_event()


func _stop_tween() -> void:
	if _scroll_tw and _scroll_tw.is_valid():
		_scroll_tw.kill()


func _node_at(p: Vector2) -> LevelNode:
	var best: LevelNode = null
	var best_d := INF
	for n in _active:
		var nd: LevelNode = _active[n]
		var d := (nd.position + nd.size * 0.5).distance_to(p)
		if d < nd.radius + 30.0 and d < best_d:
			best = nd
			best_d = d
	return best


func _process(delta: float) -> void:
	if not is_visible_in_tree() or _count == 0:
		return
	_t += delta
	_hop_t += delta
	if _hop_t > 2.6:
		_hop_t = 0.0
	var moving := false
	var tweening := _scroll_tw != null and _scroll_tw.is_valid() and _scroll_tw.is_running()
	if not _pressing and not tweening:
		var mx := _max_scroll()
		if _scroll < 0.0 or _scroll > mx:
			_vel *= exp(-delta * 14.0)
			var target := clampf(_scroll, 0.0, mx)
			_scroll = lerpf(_scroll, target, 1.0 - exp(-delta * 11.0))
			if absf(_scroll - target) < 0.6:
				_scroll = target
			moving = true
		if absf(_vel) > 6.0:
			_scroll += _vel * delta
			_vel *= exp(-delta * 2.4)
			moving = true
		else:
			_vel = 0.0
	if moving:
		_update_view()
	elif _avatar.visible:
		_place_avatar()
	_sparks.queue_redraw()


# ---------------------------------------------------------------- taps

func _on_level_tap(n: int) -> void:
	if Save.is_unlocked(n):
		Haptics.tap()
		Audio.sfx("ui_click")
		if _active.has(n):
			(_active[n] as LevelNode).celebrate()
		_play(n)
		return
	if _active.has(n):
		(_active[n] as LevelNode).shake()
	if Ads.available():
		Audio.sfx("ui_click")
		_unlock_popup(n)
	else:
		Audio.sfx("error", 1.0, -4.0)
		Haptics.tick()
		Router.toast("Finish level %d first!" % Save.unlocked(), "lock")


func _play(n: int) -> void:
	if ResourceLoader.exists(GAME_SCENE):
		Router.goto(GAME_SCENE, {"level": n})
	else:
		Router.toast("The game board is still being built!", "info")


func _unlock_popup(n: int) -> void:
	var p := GamePopup.new("Unlock Level %d?" % n, true)
	p.ribbon_style = "purple"
	Router.open_popup(p)
	var art := Control.new()
	art.custom_minimum_size = Vector2(300, 260)
	art.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nd := LevelNode.new()
	art.add_child(nd)
	nd.setup(n, LOCKED, 0, _tier(n), n % AppConfig.MILESTONE_EVERY == 0, LOCKED_COLS)
	nd.position = Vector2(150, 120) - nd.size * 0.5
	nd.scale = Vector2(1.35, 1.35)
	nd.celebrate()
	p.body.add_child(art)
	var tier := _tier(n)
	var msg := "Watch a short video to play this level right now."
	if tier == 1:
		msg += "\nHeads up: it's a Hard one!"
	elif tier >= 2:
		msg += "\nHeads up: it's Super Hard!"
	p.body.add_child(UIK.body(msg, 44))
	var row := UIK.hbox(28, BoxContainer.ALIGNMENT_CENTER)
	var no := UIK.button("Cancel", "gray", Vector2(320, 132), "", 48)
	no.sound = "ui_back"
	no.pressed.connect(p.close)
	row.add_child(no)
	var yes := UIK.button("Watch Ad", "purple", Vector2(420, 132), "ad", 48)
	yes.icon_px = 74
	yes.pressed.connect(func():
		p.close()
		Ads.show_rewarded("unlock_level", func(ok: bool):
			if ok and is_instance_valid(self):
				_did_unlock(n)))
	row.add_child(yes)
	p.body.add_child(UIK.spacer(6))
	p.body.add_child(row)
	get_tree().create_timer(0.5).timeout.connect(func():
		if is_instance_valid(yes):
			yes.pulse = true)


func _did_unlock(n: int) -> void:
	Save.unlock_single(n)
	Audio.sfx("unlock")
	Haptics.success()
	Router.toast("Level %d unlocked!" % n, "unlock")
	_refresh_all()
	if _active.has(n):
		(_active[n] as LevelNode).celebrate(true)
	Router.confirm("Level %d is open!" % n, "Ready to play it now?", "Play now", func(): _play(n), "Later", "green")


# ================================================================ inner classes

## The road (Catmull-Rom through the visible nodes) plus twinkling decorations.
class PathLayer extends Control:
	const SUB := 8
	var j  # journey tab
	var _sparkle: Texture2D = preload("res://assets/textures/sparkle.png")
	var _soft: Texture2D = preload("res://assets/textures/soft_circle.png")

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if j == null or j._count == 0 or j._hi < j._lo:
			return
		var lo: int = maxi(1, j._lo - 1)
		var hi: int = mini(j._count, j._hi + 1)
		# soft bubbles + sparkles beside the road (deterministic per level)
		for n in range(lo, hi + 1):
			var h := _hash(n)
			var p: Vector2 = j._pt(n)
			var side := -1.0 if p.x > j.size.x * 0.5 else 1.0
			var bp := p + Vector2(side * (180.0 + 120.0 * h), -60.0 + 90.0 * _hash(n + 7))
			var bs := 60.0 + 90.0 * _hash(n + 3)
			var cols: Array = j._cols_of(n)
			draw_texture_rect(_soft, Rect2(bp - Vector2(bs, bs) * 0.5, Vector2(bs, bs)), false,
				Color((cols[0] as Color).r, (cols[0] as Color).g, (cols[0] as Color).b, 0.16))
		if hi <= lo:
			return
		var cur: int = Save.unlocked()
		var pts: Array[Vector2] = []
		for n in range(lo, hi + 1):
			pts.append(j._pt(n))
		var poly := PackedVector2Array()
		var lvl := PackedInt32Array()
		for i in pts.size() - 1:
			var p0: Vector2 = pts[maxi(i - 1, 0)]
			var p1: Vector2 = pts[i]
			var p2: Vector2 = pts[i + 1]
			var p3: Vector2 = pts[mini(i + 2, pts.size() - 1)]
			for k in SUB:
				poly.append(_cr(p0, p1, p2, p3, float(k) / SUB))
				lvl.append(lo + i)
		poly.append(pts[pts.size() - 1])
		lvl.append(hi)
		# outline + base
		draw_polyline(poly, Color(0.06, 0.02, 0.16, 0.55), 70.0, true)
		draw_polyline(poly, Color(1, 1, 1, 0.16), 52.0, true)
		# coloured, travelled part, chapter by chapter
		var seg := PackedVector2Array()
		var seg_col := Color.TRANSPARENT
		for i in poly.size():
			var n: int = lvl[i]
			var done := n < cur
			var col: Color = (j._cols_of(n)[0] as Color) if done else Color.TRANSPARENT
			if col != seg_col and seg.size() > 0:
				if seg_col.a > 0.0 and seg.size() > 1:
					seg.append(poly[i])
					_road(seg, seg_col)
				seg = PackedVector2Array()
			seg_col = col
			seg.append(poly[i])
		if seg_col.a > 0.0 and seg.size() > 1:
			_road(seg, seg_col)
		# centre dashes
		for i in range(0, poly.size(), 2):
			var n: int = lvl[i]
			var a := 0.85 if n < cur else 0.35
			draw_circle(poly[i], 7.0, Color(1, 1, 1, a), true, -1.0, true)

	func _road(seg: PackedVector2Array, col: Color) -> void:
		draw_polyline(seg, col.darkened(0.12), 52.0, true)
		draw_polyline(seg, col.lightened(0.18), 30.0, true)

	func _cr(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
		var t2 := t * t
		var t3 := t2 * t
		return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)

	func _hash(n: int) -> float:
		var x := sin(float(n) * 12.9898 + 4.1) * 43758.5453
		return x - floor(x)


## Twinkling sparkles beside the road (same deterministic layout as PathLayer's bubbles).
class SparkleLayer extends Control:
	var j  # journey tab
	var _sparkle: Texture2D = preload("res://assets/textures/sparkle.png")

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if j == null or j._count == 0 or j._hi < j._lo:
			return
		var t: float = j._t
		for n in range(maxi(1, j._lo - 1), mini(j._count, j._hi + 1) + 1):
			var h := _hash(n)
			if h <= 0.45:
				continue
			var p: Vector2 = j._pt(n)
			var side := -1.0 if p.x > j.size.x * 0.5 else 1.0
			var bp := p + Vector2(side * (180.0 + 120.0 * h), -60.0 + 90.0 * _hash(n + 7))
			var tw := 0.5 + 0.5 * sin(t * 2.0 + n * 1.7)
			var s := 26.0 + 30.0 * tw
			var sp := bp + Vector2(side * 40.0, -50.0)
			draw_texture_rect(_sparkle, Rect2(sp - Vector2(s, s) * 0.5, Vector2(s, s)), false, Color(1, 1, 1, 0.2 + 0.55 * tw))

	func _hash(n: int) -> float:
		var x := sin(float(n) * 12.9898 + 4.1) * 43758.5453
		return x - floor(x)


## One round candy level button (pooled).
class LevelNode extends Control:
	const SIZE := 300.0
	var n := 0
	var state := 0
	var stars := 0
	var tier := 0
	var milestone := false
	var cols: Array = []
	var radius := 68.0
	var label: Label
	var _t := 0.0
	var _press := 1.0
	var _pop := 1.0
	var _shake := 0.0
	var _fx_tw: Tween
	var _press_tw: Tween
	var _star: Texture2D
	var _star_e: Texture2D
	var _lock: Texture2D
	var _unlock: Texture2D
	var _fire: Texture2D
	var _gift: Texture2D
	var _glow: Texture2D = preload("res://assets/textures/soft_circle.png")

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size = Vector2(SIZE, SIZE)
		pivot_offset = size * 0.5
		_star = UIK.icon_tex("star")
		_star_e = UIK.icon_tex("star_empty")
		_lock = UIK.icon_tex("lock")
		_unlock = UIK.icon_tex("unlock")
		_fire = UIK.icon_tex("fire")
		_gift = UIK.icon_tex("gift")
		label = Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.size = size
		add_child(label)

	func setup(p_n: int, p_state: int, p_stars: int, p_tier: int, p_milestone: bool, p_cols: Array) -> void:
		n = p_n
		state = p_state
		stars = p_stars
		tier = p_tier
		milestone = p_milestone
		cols = p_cols
		radius = 86.0 if state == 3 else 68.0
		var digits := str(n).length()
		var px := 60 if digits <= 3 else (48 if digits == 4 else 40)
		if state == 3:
			px += 12
		var fc := Color.WHITE if state != 0 else Color(0.93, 0.91, 1.0)
		label.label_settings = UIK.settings(px, fc)
		label.text = str(n)
		label.position = Vector2(0, -radius * 0.08)
		label.modulate.a = 0.8 if state == 0 else 1.0
		_apply_scale()
		queue_redraw()

	func reset_fx() -> void:
		if _fx_tw and _fx_tw.is_valid():
			_fx_tw.kill()
		if _press_tw and _press_tw.is_valid():
			_press_tw.kill()
		_press = 1.0
		_pop = 1.0
		_shake = 0.0
		_apply_scale()

	func set_pressed(v: bool) -> void:
		if _press_tw and _press_tw.is_valid():
			_press_tw.kill()
		_press_tw = create_tween()
		if v:
			_press_tw.tween_method(_set_press, _press, 0.88, 0.08)
		else:
			_press_tw.tween_method(_set_press, _press, 1.0, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	func _set_press(v: float) -> void:
		_press = v
		_apply_scale()

	func celebrate(big: bool = false) -> void:
		if _fx_tw and _fx_tw.is_valid():
			_fx_tw.kill()
		_pop = 1.4 if big else 1.18
		_apply_scale()
		_fx_tw = create_tween()
		_fx_tw.tween_method(func(v: float):
			_pop = v
			_apply_scale(), _pop, 1.0, 0.6 if big else 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	func shake() -> void:
		if _fx_tw and _fx_tw.is_valid():
			_fx_tw.kill()
		_fx_tw = create_tween()
		_fx_tw.tween_method(func(v: float):
			_shake = sin(v * PI * 6.0) * (1.0 - v) * 0.16
			rotation = _shake, 0.0, 1.0, 0.45)

	func _apply_scale() -> void:
		var pulse := 1.0
		if state == 3:
			pulse = 1.0 + 0.035 * sin(_t * 4.0)
		var s := _press * _pop * pulse
		scale = Vector2(s, s)

	func _process(delta: float) -> void:
		if state != 3 or not is_visible_in_tree():
			return
		_t += delta
		_apply_scale()
		queue_redraw()

	func _draw() -> void:
		if cols.is_empty():
			return
		var c := size * 0.5
		var r := radius
		var lip := r * 0.17
		var top: Color = cols[0]
		var bot: Color = cols[1]
		var dark: Color = cols[2]
		if state == 3:
			draw_texture_rect(_glow, Rect2(c - Vector2(r, r) * 2.2, Vector2(r, r) * 4.4), false, Color(1.0, 0.86, 0.35, 0.5))
			for k in 2:
				var ph := fmod(_t * 0.75 + k * 0.5, 1.0)
				draw_arc(c + Vector2(0, lip * 0.5), r + 12.0 + ph * 52.0, 0.0, TAU, 72, Color(1.0, 0.9, 0.4, (1.0 - ph) * 0.9), 4.0 + 6.0 * (1.0 - ph), true)
		# drop shadow
		draw_circle(c + Vector2(0, lip + 12.0), r + 7.0, Color(0.03, 0.0, 0.1, 0.32), true, -1.0, true)
		# danger rim for hard levels
		if tier > 0:
			var rc := Color("ff9a2e") if tier == 1 else Color("ff3d55")
			draw_circle(c + Vector2(0, lip * 0.5), r + 21.0, UIK.INK, true, -1.0, true)
			draw_circle(c + Vector2(0, lip * 0.5), r + 16.0, rc, true, -1.0, true)
			draw_arc(c + Vector2(0, lip * 0.5 - 2.0), r + 12.0, PI * 1.1, PI * 1.9, 24, rc.lightened(0.45), 4.0, true)
		# body: ink outline, lip, face gradient, gloss
		draw_circle(c + Vector2(0, lip), r + 5.5, UIK.INK, true, -1.0, true)
		draw_circle(c, r + 5.5, UIK.INK, true, -1.0, true)
		draw_circle(c + Vector2(0, lip), r, dark, true, -1.0, true)
		draw_circle(c, r, bot, true, -1.0, true)
		for k in 5:
			var f := float(k + 1) / 5.0
			draw_circle(c + Vector2(0, -r * 0.1 * f), r * (1.0 - 0.13 * f), bot.lerp(top, f), true, -1.0, true)
		draw_set_transform(c + Vector2(0, -r * 0.5), 0.0, Vector2(1.0, 0.48))
		draw_circle(Vector2.ZERO, r * 0.62, Color(1, 1, 1, 0.3), true, -1.0, true)
		draw_set_transform(Vector2.ZERO)
		# stars in a little smile under completed levels
		if state == 2:
			var angs := [PI * 0.74, PI * 0.5, PI * 0.26]
			for i in 3:
				var a: float = angs[i]
				var sz := 54.0 if i == 1 else 48.0
				var sp := c + Vector2(cos(a), sin(a)) * (r + 18.0)
				draw_texture_rect(_star if i < stars else _star_e, Rect2(sp - Vector2(sz, sz) * 0.5, Vector2(sz, sz)), false)
		elif state == 0:
			draw_texture_rect(_lock, Rect2(c + Vector2(r * 0.42, r * 0.28), Vector2(60, 60)), false)
		elif state == 1:
			draw_texture_rect(_unlock, Rect2(c + Vector2(r * 0.42, r * 0.28), Vector2(60, 60)), false)
		if tier > 0:
			var fs := 64.0
			var fp := c + Vector2(r * 0.62, -r * 0.98)
			draw_circle(fp + Vector2(0, 4), fs * 0.46, UIK.INK, true, -1.0, true)
			draw_circle(fp + Vector2(0, 2), fs * 0.4, Color("ff9a2e") if tier == 1 else Color("ff3d55"), true, -1.0, true)
			draw_texture_rect(_fire, Rect2(fp - Vector2(fs, fs) * 0.36, Vector2(fs, fs) * 0.72), false)
		if milestone:
			var gs := 68.0
			draw_texture_rect(_gift, Rect2(c + Vector2(-r * 1.05 - gs * 0.5, -r * 0.95 - gs * 0.5), Vector2(gs, gs)), false,
				Color(1, 1, 1, 0.55) if state == 2 else Color.WHITE)


## Chapter banner (pooled): world name ribbon with chapter number, star tally and two peeking Cubies.
class ChapterBanner extends Control:
	var j
	var chapter := -1
	var _box: UIBox
	var _small: Label
	var _big: Label
	var _stars: Label
	var _lock: TextureRect
	var _cubie_l: CubieSprite
	var _cubie_r: CubieSprite

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _ready() -> void:
		_cubie_l = _peek()
		_cubie_r = _peek()
		_box = UIK.box("pink", 46, 0)
		_box.lip = 12
		_box.pad = Vector4(48, 16, 48, 18)
		_box.custom_minimum_size = Vector2(660, 0)
		add_child(_box)
		var v := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
		_small = UIK.label("", 34, Color(1, 1, 1, 0.95))
		v.add_child(_small)
		_big = UIK.label("", 66)
		v.add_child(_big)
		var sh := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
		_lock = UIK.icon("lock", 44)
		sh.add_child(_lock)
		sh.add_child(UIK.icon("star", 44))
		_stars = UIK.label("", 36)
		sh.add_child(_stars)
		v.add_child(sh)
		_box.add_child(v)
		_box.resized.connect(_place)
		if chapter >= 0:
			setup(chapter)

	func _peek() -> CubieSprite:
		var c := CubieSprite.new()
		c.cells = [Vector2i(0, 0)]
		c.pad = 0.0
		c.size = Vector2(78, 78)
		c.pivot_offset = Vector2(39, 78)
		add_child(c)
		c.set_param("shadow", 0.0)
		return c

	func _get_minimum_size() -> Vector2:
		return _box.get_combined_minimum_size() if _box else Vector2.ZERO

	func _place() -> void:
		size = _box.size
		_cubie_l.position = Vector2(-30, -50)
		_cubie_r.position = Vector2(_box.size.x - 48, -50)
		_cubie_l.rotation = -0.18
		_cubie_r.rotation = 0.18

	func setup(c: int) -> void:
		chapter = c
		if _big == null:
			return
		var wi := c % Skins.WORLDS.size()
		var first := c * 100 + 1
		var last := mini((c + 1) * 100, int(j._count))
		_box.style = j._style_of(first)
		_small.text = "CHAPTER %d" % (c + 1)
		_big.text = Skins.WORLDS[wi]["name"]
		var got := 0
		for n in range(first, last + 1):
			got += Save.stars_for(n)
		_stars.text = "%d / %d" % [got, (last - first + 1) * 3]
		var locked := not Save.is_unlocked(first)
		_lock.visible = locked
		_box.modulate = Color(0.8, 0.78, 0.9) if locked else Color.WHITE
		_cubie_l.color_idx = (c * 3 + 1) % 10
		_cubie_r.color_idx = (c * 3 + 6) % 10
		_cubie_l.face_mode = 4 if locked else 0
		_cubie_r.face_mode = 4 if locked else 1
		_box.size = _box.get_combined_minimum_size()
		_place()
