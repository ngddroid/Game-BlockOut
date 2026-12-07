## Chunky candy button: press squash, sound, haptic, optional icon, badge and idle pulse.
## Uses mouse events (Android touches are emulated as mouse) and cancels on drag so lists can scroll.
class_name GameButton
extends Control

signal pressed

var text := "":
	set(v):
		text = v
		if _label:
			_label.text = v
			_label.visible = v != ""
var icon_name := "":
	set(v):
		icon_name = v
		if _icon:
			_icon.texture = UIK.icon_tex(v)
			_icon.visible = v != ""
var variant := "green":
	set(v):
		variant = v
		if _box:
			_box.style = v
var font_px := 52
var icon_px := 72.0
var radius := 40.0
var lip := 12.0
var sound := "ui_click"
var disabled := false:
	set(v):
		disabled = v
		if _box:
			_box.set_shader("disabled", 1.0 if v else 0.0)
var pulse := false:
	set(v):
		pulse = v
		_set_pulse(v)
var text_color := Color.WHITE

var _box: UIBox
var _content: HBoxContainer
var _label: Label
var _icon: TextureRect
var _badge: Control
var _badge_label: Label
var _down := false
var _press_pos := Vector2.ZERO
var _pulse_tw: Tween
var _shine_tw: Tween


func _init() -> void:
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	focus_mode = Control.FOCUS_NONE
	_box = UIBox.new()
	_box.style = variant
	_box.radius = radius
	_box.lip = lip
	_box.pad = Vector4.ZERO
	_box.shadow_px = 14.0
	_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_box)
	_content = HBoxContainer.new()
	_content.alignment = BoxContainer.ALIGNMENT_CENTER
	_content.add_theme_constant_override("separation", 14)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.set_anchors_preset(Control.PRESET_FULL_RECT)
	_content.offset_bottom = -lip
	add_child(_content)
	_icon = UIK.icon(icon_name, icon_px)
	_icon.visible = icon_name != ""
	_content.add_child(_icon)
	_label = UIK.label(text, font_px, text_color)
	_label.visible = text != ""
	_content.add_child(_label)
	if disabled:
		_box.set_shader("disabled", 1.0)
	resized.connect(func(): pivot_offset = size * 0.5)
	pivot_offset = size * 0.5
	if pulse:
		_set_pulse(true)


func set_text_color(c: Color) -> void:
	text_color = c
	if _label:
		_label.label_settings = UIK.settings(font_px, c)


func set_badge(count: int) -> void:
	if _badge == null:
		_badge = UIK.box("red", 30, 6)
		_badge.lip = 4
		_badge.shadow_px = 6
		_badge.top_level = false
		_badge.custom_minimum_size = Vector2(56, 56)
		_badge_label = UIK.label("", 30)
		_badge.add_child(_badge_label)
		add_child(_badge)
		_badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_badge.position = Vector2(size.x - 40, -16)
		resized.connect(func(): _badge.position = Vector2(size.x - 40, -16))
	_badge.visible = count > 0
	_badge_label.text = "!" if count >= 99 else str(count)


func shine() -> void:
	if _shine_tw:
		_shine_tw.kill()
	_shine_tw = create_tween()
	_shine_tw.tween_method(func(v): _box.set_shader("shine", v), 0.0, 1.0, 0.7)
	_shine_tw.tween_callback(func(): _box.set_shader("shine", -1.0))


func _set_pulse(on: bool) -> void:
	if _pulse_tw:
		_pulse_tw.kill()
		_pulse_tw = null
	if not is_inside_tree():
		return
	scale = Vector2.ONE
	if on:
		_pulse_tw = create_tween().set_loops()
		_pulse_tw.tween_property(self, "scale", Vector2(1.05, 1.05), 0.55).set_trans(Tween.TRANS_SINE)
		_pulse_tw.tween_property(self, "scale", Vector2.ONE, 0.55).set_trans(Tween.TRANS_SINE)
		_pulse_tw.tween_callback(shine)
		_pulse_tw.tween_interval(0.6)


func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_down = true
			_press_pos = ev.global_position
			_squash(true)
		elif _down:
			_down = false
			_squash(false)
			if Rect2(Vector2.ZERO, size).grow(24).has_point(ev.position):
				_fire()
	elif ev is InputEventMouseMotion and _down:
		if ev.global_position.distance_to(_press_pos) > 28.0:
			_down = false
			_squash(false)


func _fire() -> void:
	if disabled:
		Audio.sfx("error", 1.0, -6.0)
		Haptics.tick()
		var tw := create_tween()
		tw.tween_property(self, "rotation", 0.04, 0.05)
		tw.tween_property(self, "rotation", -0.04, 0.08)
		tw.tween_property(self, "rotation", 0.0, 0.05)
		pressed.emit()
		return
	if sound != "":
		Audio.sfx(sound)
	Haptics.tap()
	pressed.emit()


func _squash(down: bool) -> void:
	if _pulse_tw and down:
		_pulse_tw.kill()
		_pulse_tw = null
	var tw := create_tween().set_parallel(true)
	if down:
		tw.tween_property(self, "scale", Vector2(0.94, 0.94), 0.07)
		tw.tween_property(_box, "press", 1.0, 0.07)
		tw.tween_property(_content, "position:y", lip * 0.8, 0.07)
	else:
		tw.tween_property(self, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(_box, "press", 0.0, 0.12)
		tw.tween_property(_content, "position:y", 0.0, 0.12)
		if pulse:
			tw.chain().tween_callback(func(): _set_pulse(true))
