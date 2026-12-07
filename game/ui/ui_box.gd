## Candy panel/container drawn with ui_box.gdshader. Lays out its children like a MarginContainer.
class_name UIBox
extends Container

var style := "panel":
	set(v):
		style = v
		_apply()
var radius := 40.0:
	set(v):
		radius = v
		_apply()
var pad := Vector4(28, 28, 28, 28)  # left, top, right, bottom
var lip := 12.0:
	set(v):
		lip = v
		_apply()
var border := 5.0
var gloss := 0.6
var shadow_px := 18.0
var shadow_alpha := 0.38
var press := 0.0:
	set(v):
		press = v
		if _mat:
			_mat.set_shader_parameter("press", v)
var custom_colors: Array = []  # optional [top, bottom, lip]

var _mat: ShaderMaterial


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = UIK.BOX_SHADER
	material = _mat


func _ready() -> void:
	resized.connect(_on_resized)
	_apply()
	_on_resized()


func set_colors(top: Color, bottom: Color, lip_c: Color) -> void:
	custom_colors = [top, bottom, lip_c]
	_apply()


func set_shader(param: String, v: Variant) -> void:
	_mat.set_shader_parameter(param, v)


func _apply() -> void:
	if _mat == null:
		return
	var c: Array = custom_colors if custom_colors.size() == 3 else UIK.STYLES.get(style, UIK.STYLES["panel"])
	_mat.set_shader_parameter("top_color", c[0])
	_mat.set_shader_parameter("bottom_color", c[1])
	_mat.set_shader_parameter("lip_color", c[2])
	_mat.set_shader_parameter("border_color", UIK.INK)
	_mat.set_shader_parameter("radius", radius)
	_mat.set_shader_parameter("border", border)
	_mat.set_shader_parameter("lip", lip)
	_mat.set_shader_parameter("gloss", gloss)
	_mat.set_shader_parameter("shadow", shadow_px)
	_mat.set_shader_parameter("shadow_alpha", shadow_alpha)
	queue_sort()
	queue_redraw()


func _on_resized() -> void:
	_mat.set_shader_parameter("size", size + Vector2(shadow_px, shadow_px) * 2.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(-Vector2(shadow_px, shadow_px), size + Vector2(shadow_px, shadow_px) * 2.0), Color.WHITE)


func _get_minimum_size() -> Vector2:
	var m := Vector2.ZERO
	for c in get_children():
		if c is Control and c.visible and not (c as Control).top_level:
			m = m.max((c as Control).get_combined_minimum_size())
	return m + Vector2(pad.x + pad.z, pad.y + pad.w + lip)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		var r := Rect2(Vector2(pad.x, pad.y), size - Vector2(pad.x + pad.z, pad.y + pad.w + lip))
		for c in get_children():
			if c is Control and not (c as Control).top_level:
				fit_child_in_rect(c, r)
