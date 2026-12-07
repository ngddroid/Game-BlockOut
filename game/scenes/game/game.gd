## Game screen: HUD, timer & stars, combos, boosters, mechanic intros, win / fail / pause flow.
extends Control

const POP := preload("res://scenes/game/game_popups.gd")
const MAIN := "res://scenes/main/main.tscn"
const SELF := "res://scenes/game/game.tscn"
const STAR_AT := [0.6, 0.85]   # fraction of the timer used for 3 / 2 stars
const COMBO_WINDOW := 3.0
const TIPS := {
	"drag": "Drag the Cubie into the gate of the same colour!",
	"match": "Every Cubie leaves only through its own colour.",
	"order": "Someone is in the way. Who should go first?",
	"size": "Big Cubies need gates that are wide enough.",
	"shape": "Odd shapes can squeeze around corners.",
	"timer": "Now the clock is ticking. Finish fast for 3 stars!",
	"path": "Slide Cubies around each other to clear a path.",
	"plan": "Lots of colours! Plan a few moves ahead.",
	"double": "Some colours have two gates. Pick the easy one!",
	"packed": "A full house! Free a little space first.",
}

var n := 1
var daily := false
var lv: Dictionary = {}
var board: BoardView
var hint: HintSolver
var state := "intro"          # intro | ready | play | paused | won | failed
var time_total := 0.0
var time_left := 0.0
var timer_on := false
var freeze_left := 0.0
var continues := 0
var combo := 0
var combo_best := 0
var combo_coins := 0
var last_exit_t := -100.0
var targeting := ""

var bg: BgLayer
var top: VBoxContainer
var title_l: Label
var tier_tag: UIBox
var timer_box: UIBox
var timer_l: Label
var timer_icon: TextureRect
var bar_fill: ColorRect
var bar_bg: UIBox
var bar_inner: Control
var star_marks: Array = []
var left_l: Label
var tip_box: UIBox
var booster_btns: Dictionary = {}
var bottom: HBoxContainer
var banner: Label
var _tick_last := -1
var _insets := Vector2.ZERO


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var p := Router.params
	daily = bool(p.get("daily", false))
	n = int(p.get("level", Save.unlocked()))
	if OS.is_debug_build() and OS.get_environment("CG_LEVEL") != "":
		n = int(OS.get_environment("CG_LEVEL"))
	if daily:
		lv = Levels.get_daily(Save.day_index())
	else:
		n = clampi(n, 1, maxi(1, Levels.count()))
		lv = Levels.get_level(n)
	if lv.is_empty():
		Router.toast("Level data missing", "info")
		Router.goto(MAIN, {"tab": "home"})
		return
	_insets = UIK.safe_insets(get_viewport())
	bg = UIK.screen_background(maxi(n, 1) if not daily else 500)
	add_child(bg)
	_build_hud()
	board = BoardView.new()
	add_child(board)
	move_child(board, 1)
	board.first_touch.connect(_on_first_touch)
	board.exited.connect(_on_exit)
	board.removed.connect(_on_removed)
	board.gesture_done.connect(_on_gesture)
	board.blocked.connect(_on_blocked)
	board.target_picked.connect(_on_target)
	resized.connect(_layout_board)
	top.resized.connect(_layout_board)
	hint = HintSolver.new(lv)
	await get_tree().process_frame
	_layout_board()
	_start_level(true)
	Audio.music("music_game")
	Save.stat_add("plays")


func _start_level(first: bool) -> void:
	board.setup(lv)
	board.input_enabled = true
	time_total = float(lv.get("time", 0))
	time_left = time_total
	timer_on = false
	freeze_left = 0.0
	continues = 0
	combo = 0
	combo_best = 0
	combo_coins = 0
	targeting = ""
	_layout_board()
	_update_timer_ui()
	_update_left()
	_refresh_boosters()
	Audio.set_tension(false)
	state = "intro"
	if first:
		Audio.sfx("level_start")
		if tier_tag:
			_flash_banner("Hard Level!" if int(lv.get("tier", 0)) == 1 else "Super Hard!", 0.7)
	await get_tree().create_timer(0.55).timeout
	await _show_intros()
	state = "ready"
	if OS.is_debug_build() and OS.get_environment("CG_AUTOPLAY") != "":
		_debug_autoplay(float(OS.get_environment("CG_AUTOPLAY")))
		return
	if n == 1 and not daily and not lv.get("sol", []).is_empty():
		var mv: Array = lv["sol"][0]
		if int(mv[1]) < 0:
			board.show_hand(int(mv[0]), int(mv[2]))


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	top = UIK.vbox(14)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = _insets.x + 26
	top.offset_left = 30
	top.offset_right = -30
	add_child(top)
	var row := UIK.hbox(16)
	top.add_child(row)
	var pause := UIK.icon_button("pause", "purple", 118)
	pause.pressed.connect(_pause)
	row.add_child(pause)
	var mid := UIK.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(mid)
	var title := "Daily Challenge" if daily else "Level %d" % n
	title_l = UIK.label(title, 66, Color.WHITE)
	mid.add_child(title_l)
	var sub := ""
	if not daily and n <= 10 and lv.has("name"):
		sub = str(lv["name"])
	elif not daily:
		sub = Skins.chapter_name(n)
	else:
		sub = "One special board a day"
	var tier := 0 if daily else int(lv.get("tier", 0))
	if tier > 0:
		tier_tag = UIK.box("orange" if tier == 1 else "red", 26, 8)
		tier_tag.pad = Vector4(22, 4, 22, 4)
		tier_tag.lip = 5
		tier_tag.shadow_px = 8
		tier_tag.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var tr := UIK.hbox(6, BoxContainer.ALIGNMENT_CENTER)
		tr.add_child(UIK.icon("fire", 40))
		tr.add_child(UIK.label("HARD" if tier == 1 else "SUPER HARD", 34))
		tier_tag.add_child(tr)
		mid.add_child(tier_tag)
	else:
		var sub_l := UIK.label(sub, 34, Color(1, 1, 1, 0.85), "body", HORIZONTAL_ALIGNMENT_CENTER, 6)
		mid.add_child(sub_l)
	var right := UIK.box("glass", 34, 10)
	right.pad = Vector4(18, 8, 22, 8)
	right.lip = 6
	right.custom_minimum_size = Vector2(150, 110)
	var rr := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
	var ci := CubieSprite.new()
	ci.color_idx = 5
	ci.custom_minimum_size = Vector2(58, 58)
	ci.alive = false
	rr.add_child(ci)
	left_l = UIK.label("0", 50)
	rr.add_child(left_l)
	right.add_child(rr)
	row.add_child(right)
	# timer pill + star bar
	var trow := UIK.hbox(0, BoxContainer.ALIGNMENT_CENTER)
	top.add_child(trow)
	timer_box = UIK.box("dark", 44, 10)
	timer_box.pad = Vector4(26, 10, 30, 10)
	timer_box.lip = 8
	var th := UIK.hbox(12, BoxContainer.ALIGNMENT_CENTER)
	timer_icon = UIK.icon("timer", 70)
	th.add_child(timer_icon)
	timer_l = UIK.label("0:00", 64)
	timer_l.custom_minimum_size.x = 150
	th.add_child(timer_l)
	timer_box.add_child(th)
	trow.add_child(timer_box)
	var brow := UIK.hbox(0, BoxContainer.ALIGNMENT_CENTER)
	top.add_child(brow)
	bar_bg = UIK.box("night", 22, 0)
	bar_bg.lip = 0
	bar_bg.shadow_px = 8
	bar_bg.custom_minimum_size = Vector2(700, 40)
	brow.add_child(bar_bg)
	bar_bg.pad = Vector4.ZERO
	bar_inner = Control.new()
	bar_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(bar_inner)
	bar_fill = ColorRect.new()
	bar_fill.color = Color("8ef56b")
	bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_inner.add_child(bar_fill)
	for i in 2:
		var s := UIK.icon("star", 66)
		bar_inner.add_child(s)
		star_marks.append(s)
	bar_inner.resized.connect(_place_star_marks)
	# tip bubble for the R&D tutorial levels
	var tip_txt: String = TIPS.get(str(lv.get("tip", "")), str(lv.get("tip", "")))
	# boosters
	bottom = UIK.hbox(26, BoxContainer.ALIGNMENT_CENTER)
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_bottom = -(_insets.y + 40)
	bottom.offset_top = bottom.offset_bottom - 190
	add_child(bottom)
	for b in AppConfig.BOOSTERS:
		var col := UIK.vbox(6, BoxContainer.ALIGNMENT_CENTER)
		var btn := UIK.icon_button(b, "card", 150)
		btn.icon_px = 104
		btn.pressed.connect(_on_booster.bind(b))
		col.add_child(btn)
		var cap := UIK.label(b.capitalize(), 32, Color.WHITE)
		col.add_child(cap)
		bottom.add_child(col)
		booster_btns[b] = {"btn": btn, "cap": cap}
	if not daily and n <= 10 and tip_txt != "":
		var tc := CenterContainer.new()
		tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		tc.offset_bottom = bottom.offset_top - 10
		tc.offset_top = tc.offset_bottom - 150
		add_child(tc)
		tip_box = UIK.box("card", 36, 18)
		tip_box.pad = Vector4(34, 16, 34, 16)
		tip_box.lip = 8
		var tl := UIK.body(tip_txt, 42, UIK.INK)
		tl.custom_minimum_size.x = 800
		tip_box.add_child(tl)
		tc.add_child(tip_box)
		UIK.pop_in(tip_box, 0.7)
	banner = UIK.label("", 120, Color("ffd23a"))
	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.visible = false
	add_child(banner)


func _place_star_marks() -> void:
	var w := bar_inner.size.x
	var h := bar_inner.size.y
	bar_fill.position = Vector2(7, 7)
	bar_fill.size = Vector2((w - 14) * _frac_left(), h - 14)
	for i in 2:
		var s: TextureRect = star_marks[i]
		s.size = Vector2(66, 66)
		var fx: float = 1.0 - float(STAR_AT[i])
		s.position = Vector2(w * fx - 33, (h - 66) * 0.5)
		s.pivot_offset = s.size * 0.5


func _layout_board() -> void:
	if board == null:
		return
	var top_h := top.position.y + top.get_combined_minimum_size().y + 60
	var bot_h := size.y - bottom.position.y + 40 + (150.0 if tip_box != null else 0.0)
	if bottom.position.y <= 0:
		bot_h = _insets.y + 270
	board.position = Vector2(20, top_h)
	board.size = Vector2(size.x - 40, maxf(400.0, size.y - top_h - bot_h))


func _frac_left() -> float:
	if time_total <= 0.0:
		return 1.0
	return clampf(time_left / time_total, 0.0, 1.0)


func _update_timer_ui() -> void:
	if time_total <= 0.0:
		timer_l.text = "∞"
		bar_bg.visible = false
		timer_box.visible = false
		return
	timer_l.text = UIK.fmt_time(time_left)
	var f := _frac_left()
	bar_fill.size.x = maxf(0.0, (bar_inner.size.x - 14) * f)
	var used := 1.0 - f
	var col := Color("8ef56b")
	if used > STAR_AT[1]:
		col = Color("ff3d55")
	elif used > STAR_AT[0]:
		col = Color("ffc53a")
	if freeze_left > 0.0:
		col = Color("7ad6ff")
	bar_fill.color = col
	for i in 2:
		var lost: bool = used > float(STAR_AT[i])
		var s: TextureRect = star_marks[i]
		var tgt := 0.35 if lost else 1.0
		if lost and s.modulate.a > 0.9 and state == "play":
			var tw := s.create_tween()
			tw.tween_property(s, "scale", Vector2(1.5, 1.5), 0.12)
			tw.tween_property(s, "scale", Vector2.ONE, 0.2)
			Audio.sfx("timer_warning", 1.3, -6.0)
		s.modulate.a = tgt
		s.pivot_offset = s.size * 0.5
	if freeze_left > 0.0:
		timer_box.style = "blue"
	elif time_left <= 10.0 and timer_on:
		timer_box.style = "red"
	else:
		timer_box.style = "dark"


func _update_left() -> void:
	left_l.text = str(board.model.alive_count())


func _refresh_boosters() -> void:
	for b in AppConfig.BOOSTERS:
		var e: Dictionary = booster_btns[b]
		var btn: GameButton = e["btn"]
		var cap: Label = e["cap"]
		var unlock_at: int = AppConfig.BOOSTER_UNLOCK[b]
		var locked := not daily and n < unlock_at
		btn.disabled = locked
		if locked:
			btn.set_badge(0)
			cap.text = "Lv %d" % unlock_at
		else:
			var c := Save.booster_count(b)
			btn.set_badge(c)
			cap.text = b.capitalize() if c > 0 else "%d" % AppConfig.BOOSTER_PRICE[b]
		btn.variant = "gold" if targeting == b else "card"


func _process(delta: float) -> void:
	if state != "play" or not timer_on or time_total <= 0.0:
		return
	if freeze_left > 0.0:
		freeze_left -= delta
		if freeze_left <= 0.0:
			Router.toast("Time is flowing again!", "timer")
		_update_timer_ui()
		return
	time_left -= delta
	var sec := int(ceil(time_left))
	if time_left <= 10.0 and sec != _tick_last and sec > 0:
		_tick_last = sec
		Audio.sfx("timer_tick", 1.0 + (10 - sec) * 0.03, -4.0)
		Haptics.tick()
		var tw := timer_box.create_tween()
		timer_box.pivot_offset = timer_box.size * 0.5
		tw.tween_property(timer_box, "scale", Vector2(1.12, 1.12), 0.08)
		tw.tween_property(timer_box, "scale", Vector2.ONE, 0.2)
		if sec == 10:
			Audio.set_tension(true)
	if time_left <= 0.0:
		time_left = 0.0
		_update_timer_ui()
		_fail("time")
		return
	_update_timer_ui()


# ---------------------------------------------------------------- board events

func _on_first_touch() -> void:
	if state == "ready":
		state = "play"
		timer_on = time_total > 0.0
	if tip_box and is_instance_valid(tip_box):
		var tw := tip_box.create_tween()
		tw.tween_interval(1.5)
		tw.tween_property(tip_box, "modulate:a", 0.0, 0.4)
		tw.tween_callback(tip_box.queue_free)
		tip_box = null


func _on_gesture(_k: int, _res: Dictionary) -> void:
	_check_bombs()


func _on_blocked(_k: int, reason: String) -> void:
	if reason == "ice":
		board.fx.float_text(get_local_mouse_position() - board.position - board.root.position, "Frozen!", Color("bff0ff"), 52)
	else:
		board.fx.float_text(get_local_mouse_position() - board.position - board.root.position, "Needs a key!", Color("ffd23a"), 52)


func _on_exit(k: int, pi: int, _ev: Dictionary) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now - last_exit_t <= COMBO_WINDOW:
		combo += 1
	else:
		combo = 1
	last_exit_t = now
	combo_best = maxi(combo_best, combo)
	Audio.sfx("portal_exit", 1.0 + 0.07 * mini(combo - 1, 8))
	Haptics.medium()
	Save.stat_add("exits")
	var pp := board.portal_px(pi)
	var bw := float(board.model.W) * board.cs
	pp.x = clampf(pp.x, board.cs * 1.6, bw - board.cs * 1.6)
	pp.y = clampf(pp.y, board.cs * 0.8, float(board.model.H) * board.cs)
	if combo >= 2:
		combo_coins += AppConfig.COMBO_COIN * (combo - 1)
		Audio.sfx("combo_%d" % clampi(combo - 1, 1, 5))
		var words := ["", "", "Nice!", "Great!", "Super!", "Amazing!", "Unstoppable!"]
		var w: String = words[mini(combo, words.size() - 1)]
		board.fx.float_text(pp + Vector2(0, -board.cs * 0.6), "Combo x%d" % combo, Color("ffd23a"), int(board.cs * 0.5))
		if w != "":
			_flash_banner(w, 0.6)
	else:
		board.fx.float_text(pp + Vector2(0, -board.cs * 0.5), "+1", Color.WHITE, int(board.cs * 0.42))
	_update_left()
	_after_removal()


func _on_removed(_k: int, _ev: Dictionary) -> void:
	_update_left()


func _after_removal() -> void:
	if board.model.is_won():
		_win()
		return
	_check_bombs()


func _check_bombs() -> void:
	if board.model.failed and state == "play" or board.model.failed and state == "ready":
		for k in board.nodes:
			if board.model.bomb(k) > 0 and board.model.bomb_left(k) <= 0:
				var nd: CubieNode = board.nodes[k]
				nd.flash(1.0, 0.5)
				board.fx.burst(nd.center_local(), Color("ff9a2e"), 40, "star", 900.0, board.cs * 0.6)
				board.fx.glow(nd.center_local(), Color("ffd23a"), board.cs * 5.0, 0.6)
				Audio.sfx("bomb_poof")
				Haptics.heavy()
		_shake(18.0)
		_fail("bomb")


func _shake(amt: float) -> void:
	var tw := board.create_tween()
	var home := board.position
	for i in 6:
		tw.tween_property(board, "position", home + Vector2(randf_range(-amt, amt), randf_range(-amt, amt)), 0.04)
	tw.tween_property(board, "position", home, 0.05)


func _flash_banner(text: String, t: float = 0.9) -> void:
	banner.text = text
	banner.visible = true
	banner.size = banner.get_combined_minimum_size()
	banner.position = Vector2((size.x - banner.size.x) * 0.5, board.position.y + board.size.y * 0.42)
	banner.pivot_offset = banner.size * 0.5
	banner.scale = Vector2(0.3, 0.3)
	banner.modulate.a = 1.0
	var tw := banner.create_tween()
	tw.tween_property(banner, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(t)
	tw.tween_property(banner, "modulate:a", 0.0, 0.25)
	tw.tween_callback(func(): banner.visible = false)


# ---------------------------------------------------------------- boosters

func _on_booster(b: String) -> void:
	if state != "play" and state != "ready":
		return
	if not daily and n < int(AppConfig.BOOSTER_UNLOCK[b]):
		Router.toast("Unlocks at level %d" % AppConfig.BOOSTER_UNLOCK[b], "lock")
		return
	if targeting != "":
		var was := targeting
		_cancel_target()
		if was == b:
			return
	if b == "freeze" and time_total <= 0.0:
		Router.toast("No timer on this level!", "timer")
		return
	if Save.booster_count(b) <= 0:
		_offer_buy(b)
		return
	match b:
		"hint":
			var h := hint.find(board.model)
			if h.is_empty():
				Router.toast("Tangled up! Try Restart from the pause menu.", "hint")
				return
			Save.use_booster(b)
			Audio.sfx("hint")
			board.show_hint(h)
		"freeze":
			Save.use_booster(b)
			freeze_left = AppConfig.FREEZE_SECONDS
			Audio.sfx("freeze")
			Haptics.medium()
			Audio.set_tension(false)
			_flash_banner("Freeze!", 0.5)
			_update_timer_ui()
			if state == "ready":
				_on_first_touch()
		"hammer", "magnet":
			targeting = b
			board.enter_target_mode(true)
			Router.toast("Tap a Cubie to %s" % ("smash it!" if b == "hammer" else "pull its colour out!"), b)
	_refresh_boosters()


func _cancel_target() -> void:
	targeting = ""
	board.enter_target_mode(false)
	_refresh_boosters()


func _on_target(k: int) -> void:
	var b := targeting
	_cancel_target()
	if not Save.use_booster(b):
		return
	if state == "ready":
		_on_first_touch()
	if b == "hammer":
		Audio.sfx("hammer")
		Haptics.heavy()
		_shake(10.0)
		board.smash(k)
	else:
		Audio.sfx("magnet")
		Haptics.medium()
		board.magnet(k)
	_refresh_boosters()
	_update_left()
	await get_tree().create_timer(0.7).timeout
	if state == "play":
		_after_removal()


func _offer_buy(b: String) -> void:
	var price: int = AppConfig.BOOSTER_PRICE[b]
	var p := POP.BuyBooster.new(b, price)
	Router.open_popup(p)
	p.bought.connect(func():
		_refresh_boosters()
		_on_booster(b))


# ---------------------------------------------------------------- intros

func _show_intros() -> void:
	if OS.is_debug_build() and OS.get_environment("CG_NOINTRO") != "":
		return
	var intro := str(lv.get("intro", ""))
	if intro != "" and AppConfig.MECHANIC_INFO.has(intro) and not Save.seen("intro_" + intro):
		Save.mark_seen("intro_" + intro)
		var p := POP.MechanicIntro.new(intro)
		Router.open_popup(p)
		await p.closed
	if not daily:
		for b in AppConfig.BOOSTERS:
			if n >= int(AppConfig.BOOSTER_UNLOCK[b]) and not Save.seen("booster_" + b):
				Save.mark_seen("booster_" + b)
				Save.add_booster(b, AppConfig.BOOSTER_FREE_ON_UNLOCK)
				var p2 := POP.BoosterUnlock.new(b)
				Router.open_popup(p2)
				await p2.closed
				_refresh_boosters()


# ---------------------------------------------------------------- win / fail

func _stars() -> int:
	if time_total <= 0.0:
		return 3
	if continues > 0:
		return 1
	var used := 1.0 - _frac_left()
	if used <= STAR_AT[0]:
		return 3
	if used <= STAR_AT[1]:
		return 2
	return 1


func _win() -> void:
	if state == "won":
		return
	state = "won"
	timer_on = false
	board.input_enabled = false
	board.clear_hint()
	Audio.set_tension(false)
	var stars := _stars()
	var time_used := time_total - time_left
	board.celebrate()
	Audio.sfx("win_fanfare")
	Haptics.success()
	_flash_banner(["Awesome!", "Brilliant!", "Fantastic!", "Sweet!", "Splendid!"].pick_random(), 0.8)
	Save.stat_max("best_combo", combo_best)
	var coins := 0
	var first := false
	var milestone := 0
	if daily:
		var already: bool = Save.d["daily"]["done"].has(Save.today())
		coins = (AppConfig.DAILY_CHALLENGE_REWARD if not already else AppConfig.REPLAY_REWARD) + combo_coins
		Save.d["daily"]["done"][Save.today()] = true
		if not already:
			Save.stat_add("daily_wins")
		Save.mark_dirty()
		Save.d["stats"]["wins"] = int(Save.d["stats"]["wins"]) + 1
	else:
		var res := Save.record_win(n, stars, time_used)
		first = res["first"]
		var tier := int(lv.get("tier", 0))
		if first:
			coins = AppConfig.WIN_BASE + AppConfig.WIN_PER_STAR * stars + int(AppConfig.TIER_BONUS[clampi(tier, 0, 2)])
			if n % AppConfig.MILESTONE_EVERY == 0 and not Save.d["milestones"].has(str(n)):
				Save.d["milestones"][str(n)] = true
				milestone = 100 + n / 5
		else:
			coins = AppConfig.REPLAY_REWARD + AppConfig.WIN_PER_STAR * int(res["new_stars"])
		coins += combo_coins
	Save.add_coins(coins + milestone)
	var new_ach: Array = []
	if ResourceLoader.exists("res://config/achievements.gd"):
		var A = load("res://config/achievements.gd")
		new_ach = A.check_all()
	await get_tree().create_timer(1.25).timeout
	var p := POP.WinPopup.new(self, stars, coins, milestone, time_used, combo_best)
	Router.open_popup(p)
	if not new_ach.is_empty():
		await get_tree().create_timer(1.6).timeout
		Router.toast("Achievement unlocked!", "trophy", "gold")


func _fail(reason: String) -> void:
	if state == "failed" or state == "won":
		return
	state = "failed"
	timer_on = false
	board.input_enabled = false
	board.clear_hint()
	if targeting != "":
		_cancel_target()
	Audio.set_tension(false)
	Audio.sfx("lose_sting")
	Haptics.heavy()
	for k in board.nodes:
		(board.nodes[k] as CubieNode).emote(2, 3.0)
	Save.stat_add("fails")
	await get_tree().create_timer(0.7).timeout
	Router.open_popup(POP.FailPopup.new(self, reason))


## Called by FailPopup.
func continue_play(reason: String) -> void:
	continues += 1
	if reason == "time":
		time_left += float(AppConfig.TUTORIAL_FREE_TIME if (n <= 10 and continues == 1 and not daily) else AppConfig.CONTINUE_SECONDS)
		time_total = maxf(time_total, time_left)
	else:
		board.model.bomb_bonus += 5
		board.model.failed = false
		board._refresh_info()
	state = "play"
	timer_on = time_total > 0.0
	board.input_enabled = true
	_update_timer_ui()
	Audio.sfx("unlock")
	_flash_banner("Keep going!", 0.5)


func continue_price() -> int:
	if n <= 10 and continues == 0 and not daily:
		return 0
	return int(AppConfig.CONTINUE_PRICE[mini(continues, AppConfig.CONTINUE_PRICE.size() - 1)])


func retry() -> void:
	Save.stat_add("plays")
	_start_level(false)


func go_next() -> void:
	if daily or n >= Levels.count() or not Save.is_unlocked(n + 1):
		go_home()
		return
	Router.goto(SELF, {"level": n + 1}, true)


func go_home() -> void:
	Audio.set_tension(false)
	Router.goto(MAIN, {"tab": "home" if daily else "journey"})


# ---------------------------------------------------------------- pause / back

func _pause() -> void:
	if state != "play" and state != "ready" and state != "intro":
		return
	if Router.has_popup():
		return
	var prev := state
	state = "paused"
	var p := POP.PausePopup.new(self)
	Router.open_popup(p)
	await p.closed
	if state == "paused":
		state = prev
		board.colorblind = bool(Save.setting("colorblind"))
		board.set_colorblind(board.colorblind)


func on_back() -> bool:
	if targeting != "":
		_cancel_target()
		return true
	_pause()
	return true


func _notification(what: int) -> void:
	var bg_event := what == NOTIFICATION_APPLICATION_PAUSED or (what == NOTIFICATION_APPLICATION_FOCUS_OUT and OS.has_feature("mobile"))
	if bg_event:
		if state == "play" and timer_on:
			_pause()


# ---------------------------------------------------------------- debug

## Plays the stored solution with real animations (debug builds, env CG_AUTOPLAY=<seconds per move>).
func _debug_autoplay(dt: float) -> void:
	_on_first_touch()
	for mv in lv.get("sol", []):
		if state != "play":
			return
		await get_tree().create_timer(dt).timeout
		var k := int(mv[0])
		var m := board.model
		if int(mv[1]) < 0:
			var e := m.find_exit(k, int(mv[2]))
			if e.is_empty():
				push_error("autoplay: exit failed")
				return
			if int(e["anchor"]) != m.pos[k]:
				m._place(k, int(e["anchor"]))
				(board.nodes[k] as CubieNode).target = board._anchor_px(m.pos[k])
				await get_tree().create_timer(0.18).timeout
			board._exit_cubie(k, int(mv[2]))
		else:
			var start := m.pos[k]
			var a := int(mv[2]) * m.W + int(mv[1])
			m._place(k, a)
			var res := m.end_gesture(k, start)
			(board.nodes[k] as CubieNode).target = board._anchor_px(a)
			if int(res["painted"]) >= 0:
				board._paint_anim(k, int(res["painted"]))
			board._refresh_info()
			_on_gesture(k, res)
