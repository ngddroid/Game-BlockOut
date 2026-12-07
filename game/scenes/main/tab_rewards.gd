## Rewards tab: 7-day login calendar, Lucky Spin (one free spin a day), Star Chest and Achievements.
## badge() = claimable things (login + free spin + full chest + finished achievements).
extends "res://scenes/main/widgets/tab_base.gd"

const Wheel := preload("res://scenes/main/widgets/spin_wheel.gd")
const RewardPopup := preload("res://scenes/main/widgets/reward_popup.gd")
const Bar := preload("res://scenes/main/widgets/progress_bar.gd")

const AD_SPINS_MAX := 3
const NAME_COLOR := Color("3b2391")
const GOLD := Color("ffd23a")

var _login_tiles: Array = []
var _login_btn: GameButton
var _login_info: Label
var _streak_label: Label
var _wheel: Control
var _spin_btn: GameButton
var _spin_info: Label
var _ad_spin_btn: GameButton
var _chest_art: TextureRect
var _chest_rays: Control
var _chest_bar: Control
var _chest_btn: GameButton
var _chest_info: Label
var _chest_wobble: Tween
var _ach_box: VBoxContainer
var _ach_rows := {}
var _ach_count: Label
var _tick := 0.0
var _day := ""
var _fresh := true


func _ready() -> void:
	setup_scroll(34)
	_day = Save.today()
	_sync_login()
	_grant_pending_spin()
	column.add_child(make_header("Rewards", "Fresh goodies every day!"))
	column.add_child(_login_card())
	column.add_child(_spin_card())
	column.add_child(_chest_card())
	column.add_child(_ach_section())
	_refresh_all()
	Save.progress_changed.connect(_refresh_chest)
	animate_in()


func on_shown() -> void:
	_sync_login()
	_refresh_all()
	if not _fresh:
		_rebuild_achievements()
	_fresh = false
	animate_in()


func badge() -> int:
	var n := 0
	_sync_login()
	if not bool(Save.d["daily"].get("claimed_today", false)):
		n += 1
	if _free_spin_ready():
		n += 1
	if int(Save.d.get("chest_progress", 0)) >= AppConfig.STAR_CHEST_EVERY:
		n += 1
	return n + Achievements.unclaimed_count()


func _process(delta: float) -> void:
	_tick += delta
	if _tick < 1.0:
		return
	_tick = 0.0
	if Save.today() != _day:
		_day = Save.today()
		_sync_login()
		_refresh_all()
		return
	var left := _countdown()
	if is_instance_valid(_login_info) and _login_info.visible:
		_login_info.text = "Next reward in %s" % left
	if is_instance_valid(_spin_info) and _spin_info.visible and not _free_spin_ready():
		_spin_info.text = "Next free spin in %s" % left


func _refresh_all() -> void:
	_refresh_login()
	_refresh_spin()
	_refresh_chest()


# ---------------------------------------------------------------- helpers

func _daily() -> Dictionary:
	return Save.d["daily"]


func _date_offset(days: int) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var t := int(Time.get_unix_time_from_system()) + bias * 60 + days * 86400
	var dd := Time.get_date_dict_from_unix_time(t)
	return "%04d-%02d-%02d" % [dd["year"], dd["month"], dd["day"]]


func _countdown() -> String:
	var t := Time.get_time_dict_from_system()
	var left := maxi(0, 86400 - (int(t["hour"]) * 3600 + int(t["minute"]) * 60 + int(t["second"])))
	return "%02d:%02d:%02d" % [left / 3600, (left / 60) % 60, left % 60]


func _glass_card() -> UIBox:
	var card := UIK.box("glass", 48, 0)
	card.pad = Vector4(26, 24, 26, 30)
	return card


func _card_title(title: String, icon_name: String) -> HBoxContainer:
	var h := UIK.hbox(14)
	h.add_child(UIK.icon(icon_name, 72))
	var l := UIK.label(title, 58, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(l)
	return h


func _random_booster() -> String:
	var pool := []
	for b in AppConfig.BOOSTERS:
		if Save.unlocked() >= int(AppConfig.BOOSTER_UNLOCK[b]):
			pool.append(b)
	if pool.is_empty():
		pool = ["hint"]
	return pool[randi() % pool.size()]


func _booster_name(b: String) -> String:
	return {"hint": "Hint", "freeze": "Time Freeze", "hammer": "Pop Hammer", "magnet": "Color Magnet"}.get(b, b.capitalize())


func _pop(c: Control, s: float = 1.15) -> void:
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(s, s), 0.1).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(c, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


# ---------------------------------------------------------------- daily login

## Consecutive-day logic: a missed day resets the calendar to day 1; a finished week starts a new one.
func _sync_login() -> void:
	var dd := _daily()
	var today := Save.today()
	var last := str(dd.get("last_login", ""))
	if last == today:
		if not bool(dd.get("claimed_today", false)):
			dd["claimed_today"] = true
			Save.mark_dirty()
		return
	var changed := bool(dd.get("claimed_today", false))
	dd["claimed_today"] = false
	if last != _date_offset(-1):
		if int(dd.get("login_day", 0)) != 0 or int(dd.get("streak", 0)) != 0:
			changed = true
		dd["login_day"] = 0
		dd["streak"] = 0
	elif int(dd.get("login_day", 0)) >= 7:
		dd["login_day"] = 0
		changed = true
	if changed:
		Save.mark_dirty()


func _login_card() -> Control:
	var card := _glass_card()
	var v := UIK.vbox(22)
	card.add_child(v)
	var head := _card_title("Daily Login", "calendar")
	var streak := make_pill("", "fire", "orange", 38)
	_streak_label = streak.find_child("Text", true, false)
	head.add_child(streak)
	v.add_child(head)
	var row1 := UIK.hbox(14)
	var row2 := UIK.hbox(14)
	v.add_child(row1)
	v.add_child(row2)
	_login_tiles.clear()
	for i in 7:
		var t := _login_tile(i)
		(row1 if i < 4 else row2).add_child(t["box"])
		_login_tiles.append(t)
	var foot := UIK.vbox(8, BoxContainer.ALIGNMENT_CENTER)
	foot.custom_minimum_size = Vector2(0, 140)
	_login_btn = UIK.button("Claim", "green", Vector2(520, 136), "coin", 54)
	_login_btn.pulse = true
	_login_btn.pressed.connect(_claim_login)
	foot.add_child(_login_btn)
	_login_info = UIK.label("", 40, Color("e8e0ff"), "body")
	foot.add_child(_login_info)
	v.add_child(foot)
	return card


func _login_tile(i: int) -> Dictionary:
	var big := i == 6
	var box := UIK.box("card", 32, 0)
	box.pad = Vector4(8, 12, 8, 12)
	box.lip = 9
	box.custom_minimum_size = Vector2(0, 248)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = 2.06 if big else 1.0
	var content: Container
	var day := UIK.label("Day %d" % (i + 1), 38, Color.WHITE)
	var amt := UIK.label("+%d" % int(AppConfig.LOGIN_REWARDS[i]), 46, Color.WHITE)
	var ic: TextureRect
	if big:
		content = UIK.hbox(10, BoxContainer.ALIGNMENT_CENTER)
		ic = UIK.icon("chest", 176)
		content.add_child(ic)
		var tv := UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
		tv.add_child(day)
		tv.add_child(amt)
		var bonus := UIK.label("+ booster", 32, Color.WHITE)
		tv.add_child(bonus)
		content.add_child(tv)
	else:
		content = UIK.vbox(0, BoxContainer.ALIGNMENT_CENTER)
		content.add_child(day)
		ic = UIK.icon("coin", 88 + i * 4)
		content.add_child(ic)
		content.add_child(amt)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(content)
	var overlay := CenterContainer.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chk := UIK.icon("check", 120 if not big else 140)
	overlay.add_child(chk)
	box.add_child(overlay)
	return {"box": box, "content": content, "day": day, "amt": amt, "icon": ic, "check": overlay, "pulse": null}


func _refresh_login() -> void:
	if _login_tiles.is_empty():
		return
	var dd := _daily()
	var claimed := bool(dd.get("claimed_today", false))
	var ld := int(dd.get("login_day", 0))
	var streak := int(dd.get("streak", 0))
	_streak_label.text = "Start a streak!" if streak <= 0 else ("1 day streak" if streak == 1 else "%d day streak" % streak)
	for i in 7:
		var t: Dictionary = _login_tiles[i]
		var st := "future"
		if i < ld:
			st = "claimed"
		elif not claimed and i == ld:
			st = "today"
		elif claimed and i == ld:
			st = "next"
		var box: UIBox = t["box"]
		var day: Label = t["day"]
		var amt: Label = t["amt"]
		if t["pulse"]:
			(t["pulse"] as Tween).kill()
			t["pulse"] = null
			box.scale = Vector2.ONE
		match st:
			"claimed":
				box.style = "dark"
				(t["content"] as Control).modulate = Color(1, 1, 1, 0.35)
				day.text = "Day %d" % (i + 1)
			"today":
				box.style = "gold"
				(t["content"] as Control).modulate = Color.WHITE
				day.text = "Today!"
				box.pivot_offset = box.size * 0.5
				var tw := box.create_tween().set_loops()
				tw.tween_property(box, "scale", Vector2(1.05, 1.05), 0.55).set_trans(Tween.TRANS_SINE)
				tw.tween_property(box, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_SINE)
				t["pulse"] = tw
			"next":
				box.style = "blue"
				(t["content"] as Control).modulate = Color.WHITE
				day.text = "Tomorrow"
			_:
				box.style = "purple" if i == 6 else "night"
				(t["content"] as Control).modulate = Color.WHITE
				day.text = "Day %d" % (i + 1)
		day.label_settings = UIK.settings(38 if st != "next" else 34, Color.WHITE)
		amt.label_settings = UIK.settings(46, GOLD if st == "future" or st == "next" else Color.WHITE)
		(t["check"] as Control).visible = st == "claimed"
	_login_btn.visible = not claimed
	_login_info.visible = claimed
	if not claimed:
		_login_btn.text = "Claim +%d" % int(AppConfig.LOGIN_REWARDS[clampi(ld, 0, 6)])
	else:
		_login_info.text = "Next reward in %s" % _countdown()


func _claim_login() -> void:
	_sync_login()
	var dd := _daily()
	if bool(dd.get("claimed_today", false)):
		return
	var idx := clampi(int(dd.get("login_day", 0)), 0, 6)
	var amount := int(AppConfig.LOGIN_REWARDS[idx])
	dd["login_day"] = idx + 1
	dd["last_login"] = Save.today()
	dd["claimed_today"] = true
	dd["streak"] = int(dd.get("streak", 0)) + 1
	Save.add_coins(amount)
	var tile: Control = _login_tiles[idx]["box"]
	if idx == 6:
		var b := _random_booster()
		Save.add_booster(b, 1)
		Save.mark_dirty()
		var p := RewardPopup.new("Day 7 Chest", amount, b, 1, true, "A whole week in a row!")
		p.collected.connect(func(from: Vector2): FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), 12))
		Router.open_popup(p)
	else:
		Save.mark_dirty()
		Audio.sfx("reward")
		Haptics.success()
		var from := global_center(tile)
		_pop(tile, 1.2)
		FX.sparkle(get_tree(), from, 12, [], 200.0)
		FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), 8)
		Router.toast("+%d coins!" % amount, "coin")
	_refresh_login()


# ---------------------------------------------------------------- lucky spin

func _free_spin_ready() -> bool:
	return str(Save.d["daily"].get("last_spin", "")) != Save.today()


func _ad_spins_left() -> int:
	var dd := _daily()
	if str(dd.get("ad_spin_day", "")) != Save.today():
		return AD_SPINS_MAX
	return maxi(0, AD_SPINS_MAX - int(dd.get("ad_spins", 0)))


func _spin_card() -> Control:
	var card := _glass_card()
	var v := UIK.vbox(10)
	card.add_child(v)
	var head := _card_title("Lucky Spin", "spin")
	head.add_child(make_pill("1 free a day", "", "pink", 34))
	v.add_child(head)
	_wheel = Wheel.new()
	_wheel.custom_minimum_size = Vector2(0, 800)
	_wheel.tapped.connect(func():
		if _free_spin_ready():
			_do_spin(true)
		elif not _wheel.spinning:
			Audio.sfx("ui_click")
			Router.toast("Next free spin in %s" % _countdown(), "timer"))
	_wheel.finished.connect(_on_spin_finished)
	v.add_child(_wheel)
	var foot := UIK.vbox(14, BoxContainer.ALIGNMENT_CENTER)
	foot.custom_minimum_size = Vector2(0, 140)
	_spin_btn = UIK.button("Spin!", "green", Vector2(520, 140), "spin", 58)
	_spin_btn.pulse = true
	_spin_btn.pressed.connect(func(): _do_spin(true))
	foot.add_child(_spin_btn)
	_spin_info = UIK.label("", 40, Color("e8e0ff"), "body")
	foot.add_child(_spin_info)
	if Ads.available():
		_ad_spin_btn = UIK.button("Extra Spin", "blue", Vector2(520, 128), "ad", 48)
		_ad_spin_btn.pressed.connect(_ad_spin)
		foot.add_child(_ad_spin_btn)
	v.add_child(foot)
	return card


func _refresh_spin() -> void:
	if not is_instance_valid(_spin_btn):
		return
	var busy: bool = _wheel.spinning
	var free := _free_spin_ready()
	_spin_btn.visible = free
	_spin_btn.disabled = busy
	_spin_info.visible = not free
	_spin_info.text = "Next free spin in %s" % _countdown()
	if _ad_spin_btn:
		var left := _ad_spins_left()
		_ad_spin_btn.visible = not free
		_ad_spin_btn.disabled = busy or left <= 0
		_ad_spin_btn.text = "Extra Spin (%d)" % left if left > 0 else "No more today"


func _ad_spin() -> void:
	if _wheel.spinning or _ad_spins_left() <= 0:
		return
	Ads.show_rewarded("lucky_spin", func(granted: bool):
		if not granted:
			return
		var dd := _daily()
		if str(dd.get("ad_spin_day", "")) != Save.today():
			dd["ad_spin_day"] = Save.today()
			dd["ad_spins"] = 0
		dd["ad_spins"] = int(dd.get("ad_spins", 0)) + 1
		Save.mark_dirty()
		_do_spin(false))


func _do_spin(free: bool) -> void:
	if _wheel.spinning:
		return
	var dd := _daily()
	if free:
		if not _free_spin_ready():
			return
		dd["last_spin"] = Save.today()
	var idx: int = _wheel.pick()
	# remember the prize so it is never lost if the app closes mid-spin
	dd["pending_spin"] = idx
	Save.stat_add("spins", 1)
	Save.mark_dirty()
	Audio.sfx("swipe")
	Haptics.medium()
	_wheel.spin_to(idx)
	_refresh_spin()
	# keep the wheel in view while it spins
	var wr := _wheel.get_global_rect()
	var view := get_viewport_rect()
	if wr.position.y < 0 or wr.end.y > view.size.y:
		var tw := create_tween()
		tw.tween_property(scroll, "scroll_vertical", int(scroll.scroll_vertical + wr.position.y - view.size.y * 0.22), 0.35).set_trans(Tween.TRANS_QUAD)


func _grant_spin(idx: int) -> Dictionary:
	var prize: Dictionary = AppConfig.SPIN_PRIZES[clampi(idx, 0, AppConfig.SPIN_PRIZES.size() - 1)]
	var t := str(prize["type"])
	var n := int(prize["amount"])
	if t == "coins":
		Save.add_coins(n)
	else:
		Save.add_booster(t, n)
	_daily().erase("pending_spin")
	Save.mark_dirty()
	return prize


func _grant_pending_spin() -> void:
	var dd := _daily()
	if dd.has("pending_spin"):
		var prize := _grant_spin(int(dd["pending_spin"]))
		var t := str(prize["type"])
		Router.toast("Lucky Spin: +%d %s" % [int(prize["amount"]), "coins" if t == "coins" else _booster_name(t)], "spin")


func _on_spin_finished(idx: int) -> void:
	var prize := _grant_spin(idx)
	var t := str(prize["type"])
	var n := int(prize["amount"])
	var p: GamePopup
	if t == "coins":
		p = RewardPopup.new("You Won!", n, "", 0, false, "Lucky you!")
		p.collected.connect(func(from: Vector2): FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), clampi(n / 20, 5, 14)))
	else:
		p = RewardPopup.new("You Won!", 0, t, n, false, "A free %s!" % _booster_name(t))
		p.collected.connect(func(from: Vector2): Router.toast("+%d %s" % [n, _booster_name(t)], t))
	p.closed.connect(_refresh_spin)
	Router.open_popup(p)
	_refresh_spin()


# ---------------------------------------------------------------- star chest

func _chest_card() -> Control:
	var card := _glass_card()
	var row := UIK.hbox(20)
	card.add_child(row)
	var art := Control.new()
	art.custom_minimum_size = Vector2(290, 290)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chest_rays = FX.Rays.new()
	_chest_rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	_chest_rays.color = Color(1.0, 0.86, 0.35, 0.55)
	art.add_child(_chest_rays)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chest_art = UIK.icon("chest", 240)
	cc.add_child(_chest_art)
	art.add_child(cc)
	row.add_child(art)
	var v := UIK.vbox(14, BoxContainer.ALIGNMENT_CENTER)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UIK.label("Star Chest", 58, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	_chest_info = UIK.body("", 36, Color("e8e0ff"), HORIZONTAL_ALIGNMENT_LEFT)
	v.add_child(_chest_info)
	var bar_row := UIK.hbox(8)
	_chest_bar = Bar.new()
	_chest_bar.custom_minimum_size = Vector2(0, 60)
	_chest_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chest_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar_row.add_child(_chest_bar)
	bar_row.add_child(UIK.icon("star", 70))
	v.add_child(bar_row)
	_chest_btn = UIK.button("Open!", "gold", Vector2(380, 128), "chest_open", 52)
	_chest_btn.pressed.connect(_open_chest)
	v.add_child(_chest_btn)
	row.add_child(v)
	return card


func _refresh_chest() -> void:
	if not is_instance_valid(_chest_bar):
		return
	var need := AppConfig.STAR_CHEST_EVERY
	var prog := int(Save.d.get("chest_progress", 0))
	var full := prog >= need
	_chest_bar.set("caption", "%d / %d" % [mini(prog, need), need])
	_chest_bar.call("animate_to", float(prog) / float(need), 0.7, 0.2)
	_chest_bar.set("fill_color", Color("8ef56b") if full else Color("ffc53a"))
	_chest_btn.visible = full
	_chest_btn.pulse = full
	_chest_rays.visible = full
	_chest_info.text = "Your chest is full! Open it now." if full else "Win levels and collect %d more stars to open it." % (need - prog)
	_chest_art.texture = UIK.icon_tex("chest")
	if _chest_wobble:
		_chest_wobble.kill()
		_chest_wobble = null
		_chest_art.rotation = 0.0
	if full:
		_chest_art.pivot_offset = Vector2(120, 200)
		_chest_wobble = _chest_art.create_tween().set_loops()
		_chest_wobble.tween_property(_chest_art, "rotation", 0.08, 0.09)
		_chest_wobble.tween_property(_chest_art, "rotation", -0.08, 0.09)
		_chest_wobble.tween_property(_chest_art, "rotation", 0.05, 0.08)
		_chest_wobble.tween_property(_chest_art, "rotation", 0.0, 0.08)
		_chest_wobble.tween_interval(1.4)


func _open_chest() -> void:
	var need := AppConfig.STAR_CHEST_EVERY
	var prog := int(Save.d.get("chest_progress", 0))
	if prog < need:
		Router.toast("Collect %d more stars!" % (need - prog), "star")
		return
	Save.d["chest_progress"] = prog - need
	Save.d["chests_opened"] = int(Save.d.get("chests_opened", 0)) + 1
	var coins := int(round(randi_range(150, 400) / 10.0)) * 10
	var b := _random_booster()
	Save.add_coins(coins)
	Save.add_booster(b, 1)
	Save.mark_dirty()
	var p := RewardPopup.new("Star Chest", coins, b, 1, true)
	p.collected.connect(func(from: Vector2): FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), 12))
	p.closed.connect(func():
		_refresh_chest()
		_rebuild_achievements())
	Router.open_popup(p)
	_refresh_chest()


# ---------------------------------------------------------------- achievements

func _ach_section() -> Control:
	var v := UIK.vbox(24)
	var head := make_section("Achievements", "trophy")
	_ach_count = UIK.label("", 40, GOLD, "title", HORIZONTAL_ALIGNMENT_RIGHT)
	head.add_child(_ach_count)
	v.add_child(head)
	_ach_box = UIK.vbox(22)
	v.add_child(_ach_box)
	_rebuild_achievements()
	return v


func _rebuild_achievements() -> void:
	if _ach_box == null:
		return
	Achievements.check_all()
	for c in _ach_box.get_children():
		_ach_box.remove_child(c)
		c.queue_free()
	_ach_rows.clear()
	var list: Array = Achievements.LIST.duplicate()
	var rank := func(a: Dictionary) -> float:
		var st := Achievements.state(a["id"])
		if st == 1:
			return 10.0
		if st == 2:
			return -10.0
		var pr := Achievements.progress(a["id"])
		return float(pr.x) / float(maxi(1, pr.y))
	list.sort_custom(func(a, b): return rank.call(a) > rank.call(b))
	var done := 0
	for a in list:
		if Achievements.state(a["id"]) == 2:
			done += 1
		_ach_box.add_child(_ach_row(a))
	_ach_count.text = "%d / %d" % [done, Achievements.LIST.size()]


func _ach_caption(a: Dictionary, pr: Vector2i) -> String:
	if str(a["stat"]) == "playtime":
		return "%d / %d min" % [pr.x / 60, pr.y / 60]
	return "%s / %s" % [UIK.fmt(pr.x), UIK.fmt(pr.y)]


func _ach_row(a: Dictionary) -> Control:
	var id: String = a["id"]
	var st := Achievements.state(id)
	var pr := Achievements.progress(id)
	var card := UIK.box("card", 40, 0)
	card.pad = Vector4(22, 20, 24, 22)
	var row := UIK.hbox(22)
	card.add_child(row)
	var tile := UIK.box({0: "purple", 1: "gold", 2: "green"}[st], 30, 0)
	tile.pad = Vector4.ZERO
	tile.lip = 8
	tile.custom_minimum_size = Vector2(132, 132)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var tc := CenterContainer.new()
	tc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tc.add_child(UIK.icon(str(a["icon"]), 88))
	tile.add_child(tc)
	row.add_child(tile)
	var v := UIK.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(UIK.label(str(a["title"]), 46, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_LEFT, 0))
	v.add_child(UIK.body(str(a["desc"]), 34, Color(UIK.INK, 0.7), HORIZONTAL_ALIGNMENT_LEFT))
	var bar := Bar.new()
	bar.custom_minimum_size = Vector2(0, 50)
	bar.caption_px = 32
	bar.caption = _ach_caption(a, pr)
	bar.value = float(pr.x) / float(maxi(1, pr.y))
	bar.fill_color = Color("8ef56b") if st > 0 else Color("7ad6ff")
	v.add_child(bar)
	row.add_child(v)
	var right := UIK.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	right.custom_minimum_size = Vector2(212, 0)
	match st:
		1:
			var btn := UIK.button(UIK.fmt(int(a["reward"])), "green", Vector2(212, 116), "coin", 46)
			btn.icon_px = 56
			btn.pulse = true
			btn.pressed.connect(_claim_ach.bind(id, btn))
			right.add_child(UIK.label("Claim!", 34, Color("2c9a2a"), "title", HORIZONTAL_ALIGNMENT_CENTER, 0))
			right.add_child(btn)
		2:
			var ok := UIK.box("green", 40, 0)
			ok.pad = Vector4(14, 14, 14, 14)
			ok.lip = 6
			ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			ok.add_child(UIK.icon("check", 68))
			right.add_child(ok)
			right.add_child(UIK.label("Done", 34, Color("2c9a2a"), "title", HORIZONTAL_ALIGNMENT_CENTER, 0))
			card.modulate = Color(0.94, 0.94, 0.97)
		_:
			var pill := make_pill(UIK.fmt(int(a["reward"])), "coin", "night", 40)
			right.add_child(pill)
	row.add_child(right)
	_ach_rows[id] = card
	return card


func _claim_ach(id: String, btn: Control) -> void:
	var from := global_center(btn)
	var coins := Achievements.claim(id)
	if coins <= 0:
		return
	Audio.sfx("reward")
	Haptics.success()
	FX.sparkle(get_tree(), from, 12, [], 200.0)
	FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), clampi(coins / 25, 6, 14))
	Router.toast("+%s coins!" % UIK.fmt(coins), "trophy")
	var card: Control = _ach_rows.get(id)
	if is_instance_valid(card):
		var idx := card.get_index()
		var a := Achievements.get_def(id)
		var fresh := _ach_row(a)
		_ach_box.add_child(fresh)
		_ach_box.move_child(fresh, idx)
		card.queue_free()
		await get_tree().process_frame
		UIK.pop_in(fresh, 0.0, 0.85)
	var done := 0
	for a in Achievements.LIST:
		if Achievements.state(a["id"]) == 2:
			done += 1
	_ach_count.text = "%d / %d" % [done, Achievements.LIST.size()]
