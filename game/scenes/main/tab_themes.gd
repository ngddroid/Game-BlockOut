## Themes tab: Cubie skins, tray skins and backgrounds with live previews. Buy with coins, equip, and
## tap a card for a large preview.
extends "res://scenes/main/widgets/tab_base.gd"

const Preview := preload("res://scenes/main/widgets/theme_preview.gd")
const KINDS := ["cubie", "tray", "bg"]
const KIND_LABEL := {"cubie": "Cubies", "tray": "Trays", "bg": "Backgrounds"}
const NAME_COLOR := Color("3b2391")

var kind := "cubie"
var _seg_buttons := {}
var _grid: GridContainer
var _cards := {}   # id -> {card, preview, action, check}


func _ready() -> void:
	setup_scroll(30)
	column.add_child(make_header("Themes", "Make every puzzle your style"))
	column.add_child(_segmented())
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 28)
	_grid.add_theme_constant_override("v_separation", 30)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_grid)
	_fill_grid()
	Save.coins_changed.connect(func(_v): _refresh())
	Save.inventory_changed.connect(_refresh)
	animate_in()


func on_shown() -> void:
	_refresh()
	animate_in()


func badge() -> int:
	return 0


# ---------------------------------------------------------------- segmented control

func _segmented() -> Control:
	var track := UIK.box("night", 48, 0)
	track.pad = Vector4(12, 12, 12, 12)
	track.lip = 6
	var row := UIK.hbox(10)
	track.add_child(row)
	for k in KINDS:
		var b := UIK.button(KIND_LABEL[k], "pink" if k == kind else "dark", Vector2(0, 112), "", 44)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.radius = 38
		b.sound = "ui_toggle"
		b.pressed.connect(_select_kind.bind(k))
		row.add_child(b)
		_seg_buttons[k] = b
	return track


func _select_kind(k: String) -> void:
	if k == kind:
		return
	kind = k
	for kk in _seg_buttons.keys():
		(_seg_buttons[kk] as GameButton).variant = "pink" if kk == kind else "dark"
	Haptics.tick()
	_fill_grid()
	var tw := create_tween()
	tw.tween_property(scroll, "scroll_vertical", 0, 0.25).set_trans(Tween.TRANS_QUAD)
	await get_tree().process_frame
	var i := 0
	for c in _grid.get_children():
		UIK.pop_in(c, 0.045 * i, 0.7)
		i += 1


# ---------------------------------------------------------------- grid

func _fill_grid() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	_cards.clear()
	var items := Skins.catalogue(kind)
	items.sort_custom(func(a, b): return int(a["price"]) < int(b["price"]))
	for it in items:
		_grid.add_child(_make_card(it))
	_refresh()


func _make_card(it: Dictionary) -> Control:
	var id: String = it["id"]
	var card := UIK.box("card", 40, 0)
	card.pad = Vector4(18, 18, 18, 20)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_PASS
	var v := UIK.vbox(12)
	card.add_child(v)
	var prev_holder := Control.new()
	prev_holder.custom_minimum_size = Vector2(0, 290)
	prev_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(prev_holder)
	var prev := Preview.new(it, false)
	prev.set_anchors_preset(Control.PRESET_FULL_RECT)
	prev_holder.add_child(prev)
	var check := UIK.box("green", 34, 0)
	check.pad = Vector4(8, 8, 8, 8)
	check.lip = 6
	check.shadow_px = 8
	check.add_child(UIK.icon("check", 56))
	check.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	check.position = Vector2(-10, -12)
	prev_holder.add_child(check)
	prev_holder.resized.connect(func(): check.position = Vector2(prev_holder.size.x - 72, -14))
	var nm := UIK.label(str(it["name"]), 46, NAME_COLOR, "title", HORIZONTAL_ALIGNMENT_CENTER, 0)
	nm.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	nm.clip_text = true
	v.add_child(nm)
	var action := CenterContainer.new()
	action.custom_minimum_size = Vector2(0, 112)
	action.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(action)
	card.gui_input.connect(_card_input.bind(id))
	_cards[id] = {"card": card, "preview": prev, "action": action, "check": check, "item": it, "state": ""}
	return card


func _state_of(id: String) -> String:
	if Save.equipped(Skins.kind_of(id)) == id:
		return "equipped"
	if Save.owns(id):
		return "owned"
	return "buy"


func _refresh() -> void:
	for id in _cards.keys():
		var c: Dictionary = _cards[id]
		if not is_instance_valid(c["card"]):
			continue
		var st := _state_of(id)
		var affordable := Save.coins() >= int(c["item"]["price"])
		var key := st + ("1" if affordable else "0")
		(c["check"] as Control).visible = st == "equipped"
		var card: UIBox = c["card"]
		if st == "equipped":
			card.set_colors(Color("fff3b0"), Color("ffd23a"), Color("c47f0a"))
		else:
			card.custom_colors = []
			card.style = "card"
		if c["state"] == key:
			continue
		c["state"] = key
		var holder: Control = c["action"]
		for ch in holder.get_children():
			holder.remove_child(ch)
			ch.queue_free()
		var w: Control
		match st:
			"equipped":
				w = make_pill("Equipped", "", "green", 42)
				w.pad = Vector4(30, 14, 30, 14)
			"owned":
				var b := UIK.button("Equip", "blue", Vector2(300, 108), "", 46)
				b.pressed.connect(_equip.bind(id))
				w = b
			_:
				var b := UIK.button(UIK.fmt(int(c["item"]["price"])), "gold", Vector2(300, 108), "coin", 46)
				b.icon_px = 58
				b.disabled = not affordable
				b.pressed.connect(_buy.bind(id))
				w = b
		holder.add_child(w)


# ---------------------------------------------------------------- interactions

var _tap_from := Vector2.ZERO
var _tap_down := false


func _card_input(ev: InputEvent, id: String) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		var c: Dictionary = _cards.get(id, {})
		if c.is_empty():
			return
		var holder: Control = c["action"]
		var on_action := false
		for ch in holder.get_children():
			if ch is Control and (ch as Control).get_global_rect().grow(24).has_point(ev.global_position):
				on_action = true
		if ev.pressed:
			_tap_down = not on_action
			_tap_from = ev.global_position
		elif _tap_down:
			_tap_down = false
			if ev.global_position.distance_to(_tap_from) < 28.0 and not on_action:
				_open_preview(id)
	elif ev is InputEventMouseMotion and _tap_down and ev.global_position.distance_to(_tap_from) > 28.0:
		_tap_down = false


func _open_preview(id: String) -> void:
	var c: Dictionary = _cards[id]
	var it: Dictionary = c["item"]
	Audio.sfx("ui_click")
	Haptics.tap()
	(c["preview"] as Control).call("bounce")
	var p := GamePopup.new(str(it["name"]), true)
	p.ribbon_style = "purple"
	Router.open_popup(p)
	var big := Preview.new(it, true)
	big.custom_minimum_size = Vector2(832, 560)
	p.body.add_child(big)
	p.body.add_child(UIK.body(str(it.get("desc", _kind_desc(it))), 42, Color(UIK.INK, 0.8)))
	var st := _state_of(id)
	var btn: GameButton
	match st:
		"equipped":
			p.body.add_child(make_pill("Equipped", "check", "green", 46))
		"owned":
			btn = UIK.button("Equip", "blue", Vector2(460, 136), "check", 52)
			btn.pressed.connect(func():
				p.close()
				_equip(id))
		_:
			var price := int(it["price"])
			btn = UIK.button(UIK.fmt(price), "gold", Vector2(460, 136), "coin", 54)
			btn.disabled = Save.coins() < price
			btn.pulse = not btn.disabled
			btn.pressed.connect(func():
				if Save.coins() < price:
					_buy(id)
					return
				p.close()
				_buy(id))
	if btn:
		p.body.add_child(btn)
	await get_tree().create_timer(0.45).timeout
	if is_instance_valid(big):
		big.bounce()


func _kind_desc(it: Dictionary) -> String:
	match str(it.get("kind", "")):
		"tray":
			return "A fresh look for your puzzle tray"
	return ""


func _equip(id: String) -> void:
	var k := Skins.kind_of(id)
	Save.equip(k, id)
	Audio.sfx("unlock")
	Haptics.success()
	var c: Dictionary = _cards.get(id, {})
	if not c.is_empty():
		var card: Control = c["card"]
		FX.sparkle(get_tree(), global_center(card), 12, [], 220.0)
		_squish(card)
		(c["preview"] as Control).call("bounce")
	Router.toast("%s equipped!" % str(Skins.item(id).get("name", "")), "check")


func _buy(id: String) -> void:
	var it: Dictionary = Skins.item(id)
	var price := int(it.get("price", 0))
	if Save.coins() < price:
		Router.toast("You need %s more coins" % UIK.fmt(price - Save.coins()), "coin")
		return
	var what: String = {"cubie": "Cubie skin", "tray": "tray", "bg": "background"}[Skins.kind_of(id)]
	Router.confirm("Unlock %s?" % str(it["name"]), "Get the %s %s for %s coins?" % [str(it["name"]), what, UIK.fmt(price)], "Buy", func():
		if not Save.spend(price):
			Router.toast("Not enough coins", "coin")
			return
		Save.give_item(id)
		Save.equip(Skins.kind_of(id), id)
		Audio.sfx("purchase")
		Haptics.success()
		var c: Dictionary = _cards.get(id, {})
		if not c.is_empty():
			var card: Control = c["card"]
			FX.coin_fly(get_tree(), FX.coin_target(get_tree()), global_center(card), 6, "coin", func():
				if not is_instance_valid(card):
					return
				Audio.sfx("reward")
				FX.sparkle(get_tree(), global_center(card), 18, [], 300.0)
				_squish(card)
				(c["preview"] as Control).call("bounce"), 76.0, false)
		Router.toast("%s unlocked!" % str(it["name"]), "palette"), "Not now", "green")


func _squish(c: Control) -> void:
	c.pivot_offset = c.size * 0.5
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2(1.07, 0.94), 0.08)
	tw.tween_property(c, "scale", Vector2(0.97, 1.04), 0.1)
	tw.tween_property(c, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
