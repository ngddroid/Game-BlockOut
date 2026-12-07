## Celebration popup for rewards. Two modes:
##  - chest: the closed chest shakes, bursts open (chest_open icon) and reveals the rewards;
##  - prize: the prize icon pops in over spinning light rays (Lucky Spin win).
## Rewards must already be granted by the caller; this popup is the show. `collected` fires on Collect.
extends GamePopup

signal collected(from_global: Vector2)

const FX := preload("res://scenes/main/widgets/fx.gd")

var coins := 0
var booster := ""
var booster_n := 0
var chest := true
var subtitle := ""

var _stage: Control
var _rays: Control
var _art: TextureRect
var _rewards: HBoxContainer
var _btn: GameButton
var _opened := false


func _init(p_title: String = "Star Chest", p_coins: int = 0, p_booster: String = "", p_booster_n: int = 0,
		p_chest: bool = true, p_subtitle: String = "") -> void:
	super(p_title, false)
	coins = p_coins
	booster = p_booster
	booster_n = p_booster_n
	chest = p_chest
	subtitle = p_subtitle
	ribbon_style = "gold" if chest else "pink"


func build() -> void:
	if subtitle != "":
		body.add_child(UIK.body(subtitle, 40, Color(UIK.INK, 0.75)))
	_stage = Control.new()
	_stage.custom_minimum_size = Vector2(0, 470)
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(_stage)
	_rays = FX.Rays.new()
	_rays.color = Color(1.0, 0.72, 0.18, 0.6)
	_rays.count = 16
	_stage.add_child(_rays)
	var icon_name := "chest" if chest else ("coin" if booster == "" else booster)
	_art = UIK.icon(icon_name, 360 if chest else 300)
	_art.size = _art.custom_minimum_size
	_stage.add_child(_art)
	_stage.resized.connect(_layout)
	_rewards = UIK.hbox(40, BoxContainer.ALIGNMENT_CENTER)
	_rewards.custom_minimum_size = Vector2(0, 120)
	body.add_child(_rewards)
	_btn = UIK.button("Collect", "green", Vector2(500, 140), "check", 56)
	_btn.modulate.a = 0.0
	_btn.pressed.connect(_collect)
	body.add_child(_btn)
	_play.call_deferred()


func _layout() -> void:
	var s := _stage.size
	_rays.size = Vector2(s.y, s.y) * 1.25
	_rays.position = (s - _rays.size) * 0.5
	_art.position = (s - _art.size) * 0.5
	_art.pivot_offset = Vector2(_art.size.x * 0.5, _art.size.y * 0.8)


func _reward_chip(icon_name: String, text: String) -> Control:
	var b := UIK.box("night", 40, 0)
	b.pad = Vector4(22, 10, 30, 10)
	b.lip = 6
	var h := UIK.hbox(10, BoxContainer.ALIGNMENT_CENTER)
	h.add_child(UIK.icon(icon_name, 84))
	h.add_child(UIK.label(text, 56, Color("ffd23a") if icon_name == "coin" else Color.WHITE))
	b.add_child(h)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


func _play() -> void:
	await get_tree().create_timer(0.3).timeout
	if not is_inside_tree():
		return
	if chest:
		_rays.modulate.a = 0.0
		# shake harder and harder
		Audio.sfx("cubie_bump", 0.8)
		var tw := create_tween()
		for i in 9:
			var k := 0.04 + 0.016 * i
			tw.tween_property(_art, "rotation", k, 0.06)
			tw.tween_property(_art, "rotation", -k, 0.06)
			if i % 3 == 2:
				tw.tween_callback(func():
					Audio.sfx("cubie_bump", 0.9 + i * 0.05, -4.0)
					Haptics.tick())
		tw.tween_property(_art, "rotation", 0.0, 0.05)
		tw.parallel().tween_property(_art, "scale", Vector2(1.18, 0.82), 0.12)
		await tw.finished
		if not is_inside_tree():
			return
		_art.texture = UIK.icon_tex("chest_open")
		Audio.sfx("chest_open")
		Haptics.heavy()
		var pop := create_tween()
		pop.tween_property(_art, "scale", Vector2(0.9, 1.15), 0.1)
		pop.tween_property(_art, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		create_tween().tween_property(_rays, "modulate:a", 1.0, 0.3)
		FX.sparkle(get_tree(), _art.get_global_rect().get_center() + Vector2(0, -60), 18, [], 360.0)
	else:
		_art.scale = Vector2(0.2, 0.2)
		_art.pivot_offset = _art.size * 0.5
		Audio.sfx("spin_win")
		Haptics.success()
		var tw := create_tween()
		tw.tween_property(_art, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		FX.sparkle(get_tree(), _stage.get_global_rect().get_center(), 16, [], 340.0)
		var bob := _art.create_tween().set_loops()
		bob.tween_property(_art, "rotation", 0.07, 0.9).set_trans(Tween.TRANS_SINE)
		bob.tween_property(_art, "rotation", -0.07, 0.9).set_trans(Tween.TRANS_SINE)
	await get_tree().create_timer(0.25).timeout
	if not is_inside_tree():
		return
	var chips: Array[Control] = []
	if coins > 0:
		chips.append(_reward_chip("coin", "+" + UIK.fmt(coins)))
	if booster != "" and booster_n > 0:
		chips.append(_reward_chip(booster, "x%d" % booster_n))
	for i in chips.size():
		_rewards.add_child(chips[i])
	await get_tree().process_frame
	for i in chips.size():
		UIK.pop_in(chips[i], 0.12 * i, 0.3)
		get_tree().create_timer(0.12 * i).timeout.connect(func(): Audio.sfx("reward" if i == 0 else "coin_collect"))
	_opened = true
	var bt := create_tween()
	bt.tween_interval(0.35)
	bt.tween_property(_btn, "modulate:a", 1.0, 0.2)
	bt.tween_callback(func(): _btn.pulse = true)


func _collect() -> void:
	if not _opened:
		return
	var from := _rewards.get_global_rect().get_center()
	collected.emit(from)
	close()
