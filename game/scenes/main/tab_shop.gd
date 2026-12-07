## Shop tab (coins only): single boosters, a discounted Booster Bundle and, where video rewards exist,
## a capped "Free Coins" offer. Locked boosters show the level they unlock at.
extends "res://scenes/main/widgets/tab_base.gd"

const NoCoins := preload("res://scenes/main/widgets/no_coins_popup.gd")

const INFO := {
	"hint": {"name": "Hint", "desc": "Shows the next smart move", "style": "gold"},
	"freeze": {"name": "Time Freeze", "desc": "Stops the timer for %d seconds", "style": "blue"},
	"hammer": {"name": "Pop Hammer", "desc": "Sends any one Cubie out", "style": "orange"},
	"magnet": {"name": "Color Magnet", "desc": "Pulls out every Cubie of one colour", "style": "pink"},
}
const BUNDLE_EACH := 2
const BUNDLE_OFF := 0.25
const AD_DAILY_MAX := 5
const NAME_COLOR := Color("3b2391")

var _rows := {}
var _bundle_btn: GameButton
var _bundle_tiles: Array[Control] = []
var _free_btn: GameButton
var _free_left: Label
var _built_unlocked := -1


func _ready() -> void:
	setup_scroll(30)
	_build()
	Save.coins_changed.connect(func(_v): _refresh())
	Save.inventory_changed.connect(_refresh)
	Save.progress_changed.connect(func():
		if _booster_lock_state() != _built_unlocked:
			_build())
	animate_in()


func on_shown() -> void:
	if _booster_lock_state() != _built_unlocked:
		_build()
	_refresh()
	animate_in()


func badge() -> int:
	return 0


# ---------------------------------------------------------------- build

func _booster_lock_state() -> int:
	var n := 0
	for b in AppConfig.BOOSTERS:
		if Save.unlocked() >= int(AppConfig.BOOSTER_UNLOCK[b]):
			n += 1
	return n


func _build() -> void:
	for c in column.get_children():
		column.remove_child(c)
		c.queue_free()
	_rows.clear()
	_bundle_tiles.clear()
	_free_btn = null
	_built_unlocked = _booster_lock_state()
	column.add_child(make_header("Shop", "Power up with boosters!"))
	column.add_child(_bundle_card())
	column.add_child(make_section("Boosters", "hint"))
	for b in AppConfig.BOOSTERS:
		column.add_child(_booster_card(b))
	if Ads.available():
		column.add_child(make_section("Free Coins", "coin"))
		column.add_child(_free_card())
	column.add_child(_earn_card())
	_refresh()


func _desc(b: String) -> String:
	var d: String = INFO[b]["desc"]
	return d % int(AppConfig.FREEZE_SECONDS) if b == "freeze" else d


func _icon_tile(icon_name: String, style: String, px: float, icon_px: float) -> UIBox:
	var tile := UIK.box(style, px * 0.24, 0)
	tile.pad = Vector4.ZERO
	tile.lip = 9
	tile.custom_minimum_size = Vector2(px, px)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ic := UIK.icon(icon_name, icon_px)
	ic.name = "Icon"
	cc.add_child(ic)
	tile.add_child(cc)
	return tile


## Little count pill pinned to the bottom-right of a tile. Returns the label.
func _corner_badge(tile: Control, text: String, style: String = "dark", px: int = 36) -> UIBox:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(layer)
	var pill := make_pill(text, "", style, px)
	pill.pad = Vector4(16, 4, 16, 4)
	layer.add_child(pill)
	var place := func():
		pill.size = pill.get_combined_minimum_size()
		pill.position = layer.size - pill.size + Vector2(18, 22)
	layer.resized.connect(place)
	pill.resized.connect(place)
	return pill


func _booster_card(b: String) -> Control:
	var info: Dictionary = INFO[b]
	var unlock_at := int(AppConfig.BOOSTER_UNLOCK[b])
	var locked := Save.unlocked() < unlock_at
	var card := UIK.box("card", 44, 0)
	card.pad = Vector4(26, 24, 28, 24)
	var row := UIK.hbox(28)
	card.add_child(row)
	var tile := _icon_tile(b, "gray" if locked else info["style"], 168, 120)
	row.add_child(tile)
	if locked:
		(tile.find_child("Icon", true, false) as Control).modulate = Color(1, 1, 1, 0.55)
	var count_pill := _corner_badge(tile, "x0", "dark", 36)
	var text := UIK.vbox(6, BoxContainer.ALIGNMENT_CENTER)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nm := UIK.label(info["name"], 54, NAME_COLOR if not locked else Color("7d7896"), "title", HORIZONTAL_ALIGNMENT_LEFT, 0)
	text.add_child(nm)
	var ds := UIK.body(_desc(b), 35, Color(UIK.INK, 0.72), HORIZONTAL_ALIGNMENT_LEFT)
	text.add_child(ds)
	row.add_child(text)
	var btn: GameButton = null
	if locked:
		var lockv := UIK.vbox(4, BoxContainer.ALIGNMENT_CENTER)
		lockv.custom_minimum_size = Vector2(236, 0)
		var lp := make_pill("Lv %d" % unlock_at, "lock", "gray", 42)
		lockv.add_child(lp)
		lockv.add_child(UIK.label("to unlock", 32, Color("7d7896"), "body"))
		row.add_child(lockv)
		ds.text = "Unlocks at level %d" % unlock_at
		card.modulate = Color(0.93, 0.92, 0.97)
	else:
		btn = UIK.button(UIK.fmt(int(AppConfig.BOOSTER_PRICE[b])), "gold", Vector2(236, 124), "coin", 50)
		btn.icon_px = 62
		btn.pressed.connect(_buy_booster.bind(b))
		row.add_child(btn)
	_rows[b] = {"card": card, "tile": tile, "count": count_pill, "button": btn, "locked": locked}
	return card


func _bundle_price() -> int:
	var full := 0
	for b in AppConfig.BOOSTERS:
		full += int(AppConfig.BOOSTER_PRICE[b]) * BUNDLE_EACH
	return int(round(full * (1.0 - BUNDLE_OFF) / 25.0)) * 25


func _bundle_full() -> int:
	var full := 0
	for b in AppConfig.BOOSTERS:
		full += int(AppConfig.BOOSTER_PRICE[b]) * BUNDLE_EACH
	return full


func _bundle_card() -> Control:
	var card := UIK.box("purple", 50, 0)
	card.pad = Vector4(30, 26, 30, 30)
	card.set_colors(Color("a77dff"), Color("6a3df0"), Color("3f1fa8"))
	var v := UIK.vbox(18)
	card.add_child(v)
	var top := UIK.hbox(14)
	var tv := UIK.vbox(0)
	tv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tv.add_child(UIK.label("Booster Bundle", 62, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	tv.add_child(UIK.label("%d of every booster - best value!" % BUNDLE_EACH, 36, Color("fff09a"), "title", HORIZONTAL_ALIGNMENT_LEFT, 6))
	top.add_child(tv)
	var off := make_pill("-%d%%" % int(BUNDLE_OFF * 100), "", "red", 50)
	off.pad = Vector4(22, 10, 22, 10)
	off.rotation = 0.08
	off.resized.connect(func(): off.pivot_offset = off.size * 0.5)
	top.add_child(off)
	v.add_child(top)
	var tiles := UIK.hbox(26, BoxContainer.ALIGNMENT_CENTER)
	for b in AppConfig.BOOSTERS:
		var t := _icon_tile(b, "card", 168, 112)
		_corner_badge(t, "x%d" % BUNDLE_EACH, "red", 36)
		tiles.add_child(t)
		_bundle_tiles.append(t)
	v.add_child(UIK.spacer(4))
	v.add_child(tiles)
	v.add_child(UIK.spacer(6))
	var buy_row := UIK.hbox(30, BoxContainer.ALIGNMENT_CENTER)
	var old := UIK.label(UIK.fmt(_bundle_full()), 46, Color("e2d4ff"), "title", HORIZONTAL_ALIGNMENT_CENTER, 0)
	var strike := ColorRect.new()
	strike.color = Color("ff3d55")
	strike.mouse_filter = Control.MOUSE_FILTER_IGNORE
	old.add_child(strike)
	old.resized.connect(func():
		strike.size = Vector2(old.size.x + 16, 7)
		strike.position = Vector2(-8, old.size.y * 0.5 - 4)
		strike.pivot_offset = strike.size * 0.5
		strike.rotation = -0.12)
	var old_row := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
	old_row.add_child(UIK.icon("coin", 50))
	old_row.add_child(old)
	buy_row.add_child(old_row)
	_bundle_btn = UIK.button(UIK.fmt(_bundle_price()), "green", Vector2(400, 132), "coin", 56)
	_bundle_btn.icon_px = 68
	_bundle_btn.pulse = true
	_bundle_btn.pressed.connect(_buy_bundle)
	buy_row.add_child(_bundle_btn)
	v.add_child(buy_row)
	return card


func _free_card() -> Control:
	var card := UIK.box("teal", 44, 0)
	card.pad = Vector4(26, 24, 28, 24)
	var row := UIK.hbox(24)
	card.add_child(row)
	var art := Control.new()
	art.custom_minimum_size = Vector2(160, 160)
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rays := FX.Rays.new()
	rays.color = Color(1, 1, 0.8, 0.5)
	rays.set_anchors_preset(Control.PRESET_FULL_RECT)
	art.add_child(rays)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var coin := UIK.icon("coin", 120)
	cc.add_child(coin)
	art.add_child(cc)
	var bob := coin.create_tween().set_loops()
	bob.tween_property(coin, "rotation", 0.12, 0.7).set_trans(Tween.TRANS_SINE)
	bob.tween_property(coin, "rotation", -0.12, 0.7).set_trans(Tween.TRANS_SINE)
	coin.resized.connect(func(): coin.pivot_offset = coin.size * 0.5)
	row.add_child(art)
	var text := UIK.vbox(4, BoxContainer.ALIGNMENT_CENTER)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UIK.label("+%d Coins" % AppConfig.AD_REWARD_COINS, 54, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	text.add_child(UIK.body("Watch a short video", 35, Color("083f38"), HORIZONTAL_ALIGNMENT_LEFT))
	_free_left = UIK.label("", 36, Color("fff09a"), "title", HORIZONTAL_ALIGNMENT_LEFT, 6)
	text.add_child(_free_left)
	row.add_child(text)
	_free_btn = UIK.button("Watch", "blue", Vector2(236, 124), "ad", 48)
	_free_btn.pressed.connect(_watch_ad)
	row.add_child(_free_btn)
	return card


func _earn_card() -> Control:
	var card := UIK.box("glass", 44, 0)
	card.pad = Vector4(26, 24, 28, 26)
	var row := UIK.hbox(22)
	card.add_child(row)
	var g := UIK.icon("gift", 120)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	var text := UIK.vbox(4, BoxContainer.ALIGNMENT_CENTER)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.add_child(UIK.label("Need more coins?", 48, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	text.add_child(UIK.body("Daily login, Lucky Spin and Star Chests are waiting!", 34, Color(1, 1, 1, 0.85), HORIZONTAL_ALIGNMENT_LEFT))
	row.add_child(text)
	var go := UIK.button("Go", "pink", Vector2(190, 120), "", 50)
	go.pressed.connect(func(): switch_tab("rewards"))
	row.add_child(go)
	return card


# ---------------------------------------------------------------- state

func _ad_used_today() -> int:
	var dd: Dictionary = Save.d["daily"]
	if str(dd.get("ad_coins_day", "")) != Save.today():
		return 0
	return int(dd.get("ad_coins", 0))


func _refresh() -> void:
	var coins := Save.coins()
	for b in _rows.keys():
		var r: Dictionary = _rows[b]
		if not is_instance_valid(r["card"]):
			continue
		var n := Save.booster_count(b)
		var pill: UIBox = r["count"]
		(pill.find_child("Text", true, false) as Label).text = "x%d" % n
		pill.visible = n > 0
		if r["button"]:
			(r["button"] as GameButton).disabled = coins < int(AppConfig.BOOSTER_PRICE[b])
	if is_instance_valid(_bundle_btn):
		_bundle_btn.disabled = coins < _bundle_price()
		_bundle_btn.pulse = coins >= _bundle_price()
	if is_instance_valid(_free_btn):
		var left := AD_DAILY_MAX - _ad_used_today()
		_free_left.text = "%d of %d left today" % [left, AD_DAILY_MAX] if left > 0 else "Back tomorrow!"
		_free_btn.disabled = left <= 0


# ---------------------------------------------------------------- actions

func _no_coins(price: int) -> void:
	Router.open_popup(NoCoins.new(price - Save.coins(), func(): switch_tab("rewards"),
		_watch_ad if Ads.available() and AD_DAILY_MAX - _ad_used_today() > 0 else Callable()))


func _buy_booster(b: String) -> void:
	var price := int(AppConfig.BOOSTER_PRICE[b])
	if not Save.spend(price):
		_no_coins(price)
		return
	Save.add_booster(b, 1)
	Audio.sfx("purchase")
	Haptics.success()
	var r: Dictionary = _rows[b]
	var tile: Control = r["tile"]
	var btn: Control = r["button"]
	FX.coin_fly(get_tree(), FX.coin_target(get_tree()), global_center(btn), 5, "coin", func():
		if not is_instance_valid(tile):
			return
		_tile_pop(tile)
		FX.sparkle(get_tree(), global_center(tile), 12)
		FX.float_text(get_tree(), global_center(tile) + Vector2(0, -60), "+1", Color("8ef56b")), 76.0, false)
	Router.toast("+1 %s" % INFO[b]["name"], b)


func _buy_bundle() -> void:
	var price := _bundle_price()
	if Save.coins() < price:
		_no_coins(price)
		return
	Router.confirm("Booster Bundle", "Get %d of every booster for %s coins?" % [BUNDLE_EACH, UIK.fmt(price)], "Buy", func():
		if not Save.spend(price):
			_no_coins(price)
			return
		for b in AppConfig.BOOSTERS:
			Save.add_booster(b, BUNDLE_EACH)
		Audio.sfx("purchase")
		Haptics.success()
		FX.coin_fly(get_tree(), FX.coin_target(get_tree()), global_center(_bundle_btn), 8, "coin", func():
			for i in _bundle_tiles.size():
				var t := _bundle_tiles[i]
				if is_instance_valid(t):
					get_tree().create_timer(0.08 * i).timeout.connect(func():
						_tile_pop(t)
						FX.sparkle(get_tree(), global_center(t), 8, [], 170.0))
			Audio.sfx("reward"), 76.0, false)
		Router.toast("Bundle unlocked! +%d each" % BUNDLE_EACH, "gift"), "Not now", "green")


func _watch_ad() -> void:
	if _ad_used_today() >= AD_DAILY_MAX:
		Router.toast("Come back tomorrow for more!", "timer")
		return
	Ads.show_rewarded("shop_coins", func(granted: bool):
		if not granted:
			return
		var dd: Dictionary = Save.d["daily"]
		dd["ad_coins"] = _ad_used_today() + 1
		dd["ad_coins_day"] = Save.today()
		Save.add_coins(AppConfig.AD_REWARD_COINS)
		Save.mark_dirty()
		var from := global_center(_free_btn) if is_instance_valid(_free_btn) and _free_btn.is_visible_in_tree() else vp_center()
		FX.coin_fly(get_tree(), from, FX.coin_target(get_tree()), 9)
		Router.toast("+%d coins!" % AppConfig.AD_REWARD_COINS, "coin")
		_refresh())


func _tile_pop(t: Control) -> void:
	t.pivot_offset = t.size * 0.5
	var tw := t.create_tween()
	tw.tween_property(t, "scale", Vector2(1.18, 0.86), 0.08)
	tw.tween_property(t, "scale", Vector2(0.92, 1.1), 0.1)
	tw.tween_property(t, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
