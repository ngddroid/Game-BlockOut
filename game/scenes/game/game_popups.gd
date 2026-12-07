## Popups used by the game screen (inner classes; preload this file as POP).
extends RefCounted

const BOOSTER_TEXT := {
	"hint": "Shows a smart next move.",
	"freeze": "Stops the clock for 15 seconds.",
	"hammer": "Smash any one Cubie away.",
	"magnet": "Pulls up to 3 Cubies of one colour out.",
}


class BuyBooster extends GamePopup:
	signal bought
	var b := ""
	var price := 0

	func _init(p_b: String, p_price: int) -> void:
		super._init(p_b.capitalize(), true)
		b = p_b
		price = p_price
		ribbon_style = "purple"

	func build() -> void:
		var ic := UIK.icon(b, 200)
		body.add_child(ic)
		body.add_child(UIK.body(BOOSTER_TEXT.get(b, ""), 44))
		body.add_child(UIK.body("You have %s coins" % UIK.fmt(Save.coins()), 36, Color("6b5a9e")))
		var btn := UIK.button("  %d" % price, "green", Vector2(420, 140), "coin", 56)
		btn.pressed.connect(func():
			if Save.spend(price):
				Save.add_booster(b, 1)
				Audio.sfx("purchase")
				Haptics.success()
				close()
				bought.emit()
			else:
				Router.toast("Not enough coins - win levels to earn more!", "coin"))
		body.add_child(btn)
		if Ads.available():
			var ad := UIK.button("Free (Ad)", "blue", Vector2(420, 124), "ad", 46)
			ad.pressed.connect(func():
				Ads.show_rewarded("booster_" + b, func(ok: bool):
					if ok:
						Save.add_booster(b, 1)
						close()
						bought.emit()))
			body.add_child(ad)


class MechanicIntro extends GamePopup:
	var m := ""

	func _init(p_m: String) -> void:
		var info: Dictionary = AppConfig.MECHANIC_INFO[p_m]
		super._init(str(info["title"]), false)
		m = p_m
		ribbon_style = "teal"

	func build() -> void:
		var info: Dictionary = AppConfig.MECHANIC_INFO[m]
		var stage := UIK.hbox(30, BoxContainer.ALIGNMENT_CENTER)
		stage.custom_minimum_size = Vector2(0, 240)
		var c := CubieSprite.new()
		c.custom_minimum_size = Vector2(220, 220)
		c.color_idx = [0, 5, 3, 6, 7, 1, 2][["wall", "rail", "ice", "lock", "paint", "shutter", "bomb"].find(m)] if m in ["wall", "rail", "ice", "lock", "paint", "shutter", "bomb"] else 0
		match m:
			"wall":
				c.set_param("stone", 1.0)
				c.face_mode = -1
			"rail":
				c.cells = [Vector2i(0, 0), Vector2i(1, 0)]
				c.set_param("rail", 1)
			"ice":
				c.set_param("ice", 1.0)
				c.face_mode = 4
			"lock":
				c.face_mode = 3
			"bomb":
				c.face_mode = 2
		stage.add_child(c)
		var ic := UIK.icon(str(info["icon"]), 170)
		stage.add_child(ic)
		body.add_child(stage)
		body.add_child(UIK.body(str(info["text"]), 46))
		var ok := UIK.button("Got it!", "green", Vector2(440, 140), "check")
		ok.pulse = true
		ok.pressed.connect(close)
		body.add_child(ok)
		var tw := c.create_tween().set_loops()
		tw.tween_callback(c.bounce)
		tw.tween_interval(1.4)


class BoosterUnlock extends GamePopup:
	var b := ""

	func _init(p_b: String) -> void:
		super._init("New Booster!", false)
		b = p_b
		ribbon_style = "gold"

	func build() -> void:
		var ic := UIK.icon(b, 240)
		body.add_child(ic)
		body.add_child(UIK.label(b.capitalize(), 72, Color("7a4dff")))
		body.add_child(UIK.body(BOOSTER_TEXT.get(b, ""), 44))
		body.add_child(UIK.body("Here are %d free to try!" % AppConfig.BOOSTER_FREE_ON_UNLOCK, 40, Color("3fa53a")))
		var ok := UIK.button("Awesome!", "green", Vector2(440, 140), "check")
		ok.pulse = true
		ok.pressed.connect(close)
		body.add_child(ok)
		Audio.sfx("unlock")
		ic.pivot_offset = Vector2(120, 120)
		var tw := ic.create_tween().set_loops()
		tw.tween_property(ic, "rotation", 0.12, 0.5).set_trans(Tween.TRANS_SINE)
		tw.tween_property(ic, "rotation", -0.12, 0.5).set_trans(Tween.TRANS_SINE)


class WinPopup extends GamePopup:
	var game
	var stars := 3
	var coins := 0
	var milestone := 0
	var time_used := 0.0
	var combo := 0
	var _coin_l: Label

	func _init(p_game, p_stars: int, p_coins: int, p_milestone: int, p_time: float, p_combo: int) -> void:
		super._init("Level Complete!" if not p_game.daily else "Daily Done!", false)
		game = p_game
		stars = p_stars
		coins = p_coins
		milestone = p_milestone
		time_used = p_time
		combo = p_combo
		ribbon_style = "green"

	func build() -> void:
		var srow := UIK.hbox(10, BoxContainer.ALIGNMENT_CENTER)
		srow.custom_minimum_size = Vector2(0, 230)
		var star_nodes := []
		for i in 3:
			var s := UIK.icon("star_empty", 190 if i == 1 else 160)
			srow.add_child(s)
			star_nodes.append(s)
		body.add_child(srow)
		var cheers := ["Good job!", "Great job!", "Perfect!"]
		body.add_child(UIK.label(cheers[clampi(stars - 1, 0, 2)], 60, Color("7a4dff")))
		var info := UIK.hbox(40, BoxContainer.ALIGNMENT_CENTER)
		if game.time_total > 0.0:
			var t := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
			t.add_child(UIK.icon("timer", 54))
			t.add_child(UIK.label(UIK.fmt_time(time_used), 44, Color("2f8bff")))
			info.add_child(t)
		if combo >= 2:
			var c := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
			c.add_child(UIK.icon("fire", 54))
			c.add_child(UIK.label("x%d" % combo, 44, Color("ff6a2e")))
			info.add_child(c)
		body.add_child(info)
		var coin_box := UIK.box("card", 34, 16)
		coin_box.pad = Vector4(40, 12, 40, 12)
		coin_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var cr: HBoxContainer = PopUtil.coin_row(0, 66)
		_coin_l = cr.get_child(1)
		coin_box.add_child(cr)
		body.add_child(coin_box)
		if milestone > 0:
			var mb := UIK.box("gold", 34, 14)
			mb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			var mr := UIK.hbox(12, BoxContainer.ALIGNMENT_CENTER)
			mr.add_child(UIK.icon("gift", 70))
			mr.add_child(UIK.label("Milestone bonus +%d" % milestone, 42))
			mb.add_child(mr)
			body.add_child(mb)
		var row := UIK.hbox(26, BoxContainer.ALIGNMENT_CENTER)
		var home := UIK.icon_button("home", "purple", 140)
		home.pressed.connect(func():
			close()
			game.go_home())
		row.add_child(home)
		var next_txt := "Next" if not game.daily and game.n < Levels.count() else "Done"
		var nx := UIK.button(next_txt, "green", Vector2(430, 140), "play", 60)
		nx.pulse = true
		nx.pressed.connect(func():
			close()
			game.go_next())
		row.add_child(nx)
		body.add_child(UIK.spacer(6))
		if Ads.available() and coins > 0:
			var dbl := UIK.button("x2 Coins", "blue", Vector2(380, 120), "ad", 46)
			dbl.pressed.connect(func():
				Ads.show_rewarded("double_coins", func(ok: bool):
					if ok:
						Save.add_coins(coins)
						PopUtil.count_up(_coin_l, coins * 2 + milestone, "+", 0.6)
						Audio.sfx("coin_collect")
						dbl.queue_free()))
			body.add_child(dbl)
		body.add_child(row)
		_animate_stars(star_nodes)

	func _animate_stars(star_nodes: Array) -> void:
		await get_tree().create_timer(0.45).timeout
		for i in stars:
			if not is_inside_tree():
				return
			var s: TextureRect = star_nodes[i]
			s.texture = UIK.icon_tex("star")
			s.pivot_offset = s.size * 0.5
			s.scale = Vector2(2.2, 2.2)
			s.modulate.a = 0.0
			var tw := s.create_tween().set_parallel(true)
			tw.tween_property(s, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(s, "modulate:a", 1.0, 0.15)
			Audio.sfx("star_%d" % (i + 1))
			Haptics.tap()
			await get_tree().create_timer(0.32).timeout
		PopUtil.count_up(_coin_l, coins + milestone)
		Audio.sfx("coin_collect")


class FailPopup extends GamePopup:
	var game
	var reason := "time"

	func _init(p_game, p_reason: String) -> void:
		super._init("Time's Up!" if p_reason == "time" else "Boom!", false)
		game = p_game
		reason = p_reason
		ribbon_style = "red"

	func build() -> void:
		var c := CubieSprite.new()
		c.custom_minimum_size = Vector2(200, 200)
		c.color_idx = 5
		c.face_mode = 2
		body.add_child(c)
		var txt := "So close! Want a little more time?" if reason == "time" else "A fizz bomb popped! Defuse it with 5 extra moves?"
		body.add_child(UIK.body(txt, 44))
		var price: int = game.continue_price()
		var label := ("+%ds" % (AppConfig.TUTORIAL_FREE_TIME if price == 0 else AppConfig.CONTINUE_SECONDS)) if reason == "time" else "+5 Moves"
		var buy_txt := label + ("  Free" if price == 0 else "  %d" % price)
		var buy := UIK.button(buy_txt, "green", Vector2(560, 140), "coin" if price > 0 else "timer", 50)
		buy.pulse = true
		buy.pressed.connect(func():
			if price == 0 or Save.spend(price):
				close()
				game.continue_play(reason)
			else:
				Router.toast("Not enough coins!", "coin"))
		body.add_child(buy)
		if Ads.available():
			var ad := UIK.button(label + " (Ad)", "blue", Vector2(560, 124), "ad", 46)
			ad.pressed.connect(func():
				Ads.show_rewarded("continue", func(ok: bool):
					if ok:
						close()
						game.continue_play(reason)))
			body.add_child(ad)
		var row := UIK.hbox(26, BoxContainer.ALIGNMENT_CENTER)
		var home := UIK.icon_button("home", "purple", 136)
		home.pressed.connect(func():
			close()
			game.go_home())
		row.add_child(home)
		var retry := UIK.button("Retry", "orange", Vector2(380, 136), "restart", 54)
		retry.pressed.connect(func():
			close()
			game.retry())
		row.add_child(retry)
		body.add_child(row)

	func on_back() -> bool:
		return true


class PausePopup extends GamePopup:
	var game

	func _init(p_game) -> void:
		super._init("Paused", true)
		game = p_game
		ribbon_style = "purple"

	func build() -> void:
		var row := UIK.hbox(30, BoxContainer.ALIGNMENT_CENTER)
		for key in ["music", "sfx", "haptics", "colorblind"]:
			row.add_child(_toggle(key))
		body.add_child(row)
		body.add_child(UIK.spacer(8))
		var resume := UIK.button("Resume", "green", Vector2(520, 140), "play", 56)
		resume.pressed.connect(close)
		body.add_child(resume)
		var restart := UIK.button("Restart", "orange", Vector2(520, 128), "restart", 50)
		restart.pressed.connect(func():
			close()
			game.retry())
		body.add_child(restart)
		var home := UIK.button("Home", "gray", Vector2(520, 128), "home", 50)
		home.pressed.connect(func():
			close()
			game.go_home())
		body.add_child(home)

	func _toggle(key: String) -> Control:
		var icons := {"music": ["music_on", "music_off"], "sfx": ["sound_on", "sound_off"],
			"haptics": ["vibrate", "vibrate"], "colorblind": ["eye", "eye"]}
		var v := UIK.vbox(4, BoxContainer.ALIGNMENT_CENTER)
		var on := bool(Save.setting(key))
		var b := UIK.icon_button(icons[key][0 if on else 1], "teal" if on else "gray", 124)
		b.sound = "ui_toggle"
		var names := {"music": "Music", "sfx": "Sound", "haptics": "Vibrate", "colorblind": "Symbols"}
		var l := UIK.label(names[key], 30, UIK.INK, "body")
		b.pressed.connect(func():
			var nv := not bool(Save.setting(key))
			Save.set_setting(key, nv)
			b.icon_name = icons[key][0 if nv else 1]
			b.variant = "teal" if nv else "gray")
		v.add_child(b)
		v.add_child(l)
		return v
