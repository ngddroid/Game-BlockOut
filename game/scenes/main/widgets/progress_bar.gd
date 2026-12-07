## Candy progress bar: ink-outlined night track with a glossy fill and an optional centred caption.
extends Control

var fill_color := Color("ffc53a"):
	set(v):
		fill_color = v
		queue_redraw()
var track_color := Color("231953")
var value := 0.0:
	set(v):
		value = clampf(v, 0.0, 1.0)
		queue_redraw()
var caption := "":
	set(v):
		caption = v
		if _label:
			_label.text = v
var caption_px := 36

var _label: Label


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(200, 52)


func _ready() -> void:
	_label = UIK.label(caption, caption_px, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_CENTER, 6)
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_label.offset_top = -2
	add_child(_label)
	resized.connect(queue_redraw)


## Animate the fill to a new value.
func animate_to(v: float, t: float = 0.6, delay: float = 0.0) -> void:
	var tw := create_tween()
	tw.tween_property(self, "value", clampf(v, 0.0, 1.0), t).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _draw() -> void:
	var h := size.y
	var r := int(h * 0.5)
	var track := StyleBoxFlat.new()
	track.bg_color = track_color
	track.set_corner_radius_all(r)
	track.border_color = UIK.INK
	track.set_border_width_all(4)
	track.anti_aliasing = true
	draw_style_box(track, Rect2(Vector2.ZERO, size))
	# inner shadow line
	var sh := StyleBoxFlat.new()
	sh.bg_color = Color(0, 0, 0, 0.25)
	sh.set_corner_radius_all(r)
	draw_style_box(sh, Rect2(Vector2(6, 6), Vector2(size.x - 12, h * 0.35)))
	if value <= 0.001:
		return
	var inset := 7.0
	var fw := maxf(h - inset * 2.0, (size.x - inset * 2.0) * value)
	var fr := Rect2(Vector2(inset, inset), Vector2(fw, h - inset * 2.0))
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color.darkened(0.12)
	fill.set_corner_radius_all(int(fr.size.y * 0.5))
	fill.anti_aliasing = true
	draw_style_box(fill, fr)
	var top := StyleBoxFlat.new()
	top.bg_color = fill_color.lightened(0.1)
	top.set_corner_radius_all(int(fr.size.y * 0.5))
	draw_style_box(top, Rect2(fr.position, Vector2(fr.size.x, fr.size.y * 0.62)))
	var gloss := StyleBoxFlat.new()
	gloss.bg_color = Color(1, 1, 1, 0.45)
	gloss.set_corner_radius_all(int(fr.size.y * 0.2))
	if fr.size.x > 30:
		draw_style_box(gloss, Rect2(fr.position + Vector2(fr.size.y * 0.35, fr.size.y * 0.16), Vector2(fr.size.x - fr.size.y * 0.7, fr.size.y * 0.18)))
