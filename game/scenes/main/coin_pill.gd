## Reusable coin counter: big coin icon + a count that animates up/down on Save.coins_changed,
## a floating "+N / -N" delta and an optional small green "+" button (signal plus_pressed).
## Usage: var pill := CoinPill.new(true); pill.plus_pressed.connect(...); parent.add_child(pill)
class_name CoinPill
extends Control

signal plus_pressed

var show_plus := true
var font_px := 50
var pill_h := 92.0

var _value := 0.0
var _box: UIBox
var _coin: TextureRect
var _label: Label
var _plus: GameButton
var _tw: Tween
var _coin_tw: Tween
var _text_w := 0.0
var _label_px := 50


func _init(p_show_plus: bool = true) -> void:
	show_plus = p_show_plus
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	_value = float(Save.coins())
	_label_px = font_px
	var coin_px := pill_h + 18.0
	_text_w = UIK.TITLE_FONT.get_string_size("888,888", HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x + 8.0
	var plus_w := (pill_h - 14.0) if show_plus else 0.0
	var w := coin_px + 6.0 + _text_w + 12.0 + plus_w + (10.0 if show_plus else 18.0)
	custom_minimum_size = Vector2(w, coin_px)

	_box = UIK.box("night", pill_h * 0.5, 0)
	_box.lip = 6
	_box.shadow_px = 10
	_box.gloss = 0.35
	_box.position = Vector2(coin_px * 0.45, (coin_px - pill_h) * 0.5)
	_box.size = Vector2(w - coin_px * 0.45, pill_h)
	add_child(_box)

	_label = UIK.label(UIK.fmt(int(_value)), font_px)
	_label.position = Vector2(coin_px + 2.0, (coin_px - pill_h) * 0.5)
	_label.size = Vector2(_text_w + 12.0, pill_h - 6.0)
	_label.pivot_offset = _label.size * 0.5
	add_child(_label)
	_fit_label()

	_coin = UIK.icon("coin", coin_px)
	_coin.size = Vector2(coin_px, coin_px)
	_coin.pivot_offset = _coin.size * 0.5
	add_child(_coin)

	if show_plus:
		_plus = GameButton.new()
		_plus.text = "+"
		_plus.variant = "green"
		_plus.font_px = 58
		_plus.radius = plus_w * 0.36
		_plus.lip = 8
		_plus.custom_minimum_size = Vector2(plus_w, plus_w)
		add_child(_plus)
		_plus.position = Vector2(w - plus_w - 8.0, (coin_px - plus_w) * 0.5 - 2.0)
		_plus.size = Vector2(plus_w, plus_w)
		_plus.pressed.connect(func(): plus_pressed.emit())
	Save.coins_changed.connect(_on_coins)


## Global centre of the coin icon (target for flying-coin effects).
func coin_center() -> Vector2:
	return _coin.global_position + _coin.size * 0.5 if _coin else global_position


## Jump straight to the saved value without animating.
func snap() -> void:
	if _tw:
		_tw.kill()
	_set_shown(float(Save.coins()))


## Little happy squash of the coin icon.
func bump() -> void:
	if _coin == null:
		return
	if _coin_tw:
		_coin_tw.kill()
	_coin.scale = Vector2(1.3, 1.3)
	_coin_tw = create_tween()
	_coin_tw.tween_property(_coin, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _on_coins(v: int) -> void:
	var from := _value
	var diff := float(v) - from
	if absf(diff) < 0.5:
		return
	if _tw:
		_tw.kill()
	var dur := clampf(0.35 + absf(diff) / 700.0, 0.35, 1.1)
	_tw = create_tween()
	_tw.tween_method(_set_shown, from, float(v), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_float_delta(int(round(diff)))
	if diff > 0.0:
		bump()
		_label.scale = Vector2(1.15, 1.15)
		_tw.parallel().tween_property(_label, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_label.modulate = Color(1.0, 0.55, 0.6)
		_tw.parallel().tween_property(_label, "modulate", Color.WHITE, 0.6)
		var sh := create_tween()
		for k in 4:
			sh.tween_property(_label, "position:x", _label.position.x + (8.0 if k % 2 == 0 else -8.0), 0.04)
		sh.tween_property(_label, "position:x", _label.position.x, 0.04)


func _set_shown(x: float) -> void:
	_value = x
	if _label:
		_label.text = UIK.fmt(int(round(x)))
		_fit_label()


func _fit_label() -> void:
	var px := font_px
	while px > 28 and UIK.TITLE_FONT.get_string_size(_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > _text_w:
		px -= 4
	if px != _label_px:
		_label_px = px
		_label.label_settings = UIK.settings(px)


func _float_delta(d: int) -> void:
	if d == 0 or not is_inside_tree():
		return
	var l := UIK.label(("+" if d > 0 else "-") + UIK.fmt(absi(d)), 44, Color("8ef56b") if d > 0 else Color("ff8f8f"))
	add_child(l)
	l.size = Vector2(_text_w + 40.0, 60)
	l.position = Vector2(_label.position.x - 14.0, size.y - 6.0)
	l.modulate.a = 0.0
	var tw := l.create_tween().set_parallel(true)
	tw.tween_property(l, "modulate:a", 1.0, 0.15)
	tw.tween_property(l, "position:y", size.y + 34.0, 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_property(l, "modulate:a", 0.0, 0.35)
	tw.chain().tween_callback(l.queue_free)
