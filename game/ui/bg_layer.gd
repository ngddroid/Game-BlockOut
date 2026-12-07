## Full-screen animated world background rendered at reduced resolution.
## The background shader is soft (gradient, bokeh, faint outlines), so rendering it into a
## half-size SubViewport and stretching it looks the same while costing ~1/4 of the GPU fill.
## `mat` is the background ShaderMaterial (set colours on it exactly as on UIK.background()).
class_name BgLayer
extends TextureRect

var mat: ShaderMaterial
var res_scale := 0.5

var _vp: SubViewport
var _rect: ColorRect


func _init(level: int = 1, world: Dictionary = {}, scale: float = 0.5) -> void:
	res_scale = scale
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR

	_vp = SubViewport.new()
	_vp.disable_3d = true
	_vp.transparent_bg = false
	_vp.gui_disable_input = true
	_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_vp.size = Vector2i(540, 960)
	add_child(_vp)

	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mat = ShaderMaterial.new()
	mat.shader = UIK.BG_SHADER
	_rect.material = mat
	Skins.apply_background(mat, level, world)
	_vp.add_child(_rect)
	texture = _vp.get_texture()
	resized.connect(_fit)


var _flip := false


func _ready() -> void:
	_fit()


## Redraw the (slowly drifting) background every other frame: 30 Hz is indistinguishable here
## and halves its GPU cost again.
func _process(_d: float) -> void:
	_flip = not _flip
	if _flip:
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _fit() -> void:
	if size.x < 2.0 or size.y < 2.0:
		return
	var s := Vector2i(maxi(16, int(size.x * res_scale)), maxi(16, int(size.y * res_scale)))
	if _vp.size != s:
		_vp.size = s
	_rect.position = Vector2.ZERO
	_rect.size = Vector2(s)
	mat.set_shader_parameter("aspect", size.x / maxf(1.0, size.y))
