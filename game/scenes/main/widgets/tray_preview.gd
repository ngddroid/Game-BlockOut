## Mini live tray rendered with tray.gdshader (small floor grid image) with a few Cubies sitting on it.
extends Control

const TRAY := preload("res://assets/shaders/tray.gdshader")

var skin: Dictionary = {}
var grid_w := 4
var grid_h := 3
var holes: Array = [Vector2i(3, 0)]
var tray_pad := 0.55
## Each entry: {"at": Vector2i, "cells": Array[Vector2i], "color": int}
var cubies: Array = [
	{"at": Vector2i(0, 0), "cells": [Vector2i(0, 0), Vector2i(1, 0)], "color": 0},
	{"at": Vector2i(2, 1), "cells": [Vector2i(0, 0), Vector2i(0, 1)], "color": 5},
	{"at": Vector2i(0, 2), "cells": [Vector2i(0, 0)], "color": 3},
]
var cubie_skin := ""

var _rect: ColorRect
var _mat: ShaderMaterial
var _sprites: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _ready() -> void:
	var img := Image.create(grid_w, grid_h, false, Image.FORMAT_RGB8)
	for y in grid_h:
		for x in grid_w:
			img.set_pixel(x, y, Color.BLACK if holes.has(Vector2i(x, y)) else Color.WHITE)
	_mat = ShaderMaterial.new()
	_mat.shader = TRAY
	_mat.set_shader_parameter("grid", ImageTexture.create_from_image(img))
	_mat.set_shader_parameter("cells", Vector2(grid_w, grid_h))
	_mat.set_shader_parameter("pad", tray_pad)
	Skins.apply_tray(_mat, skin)
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)
	for c in cubies:
		var s := CubieSprite.new()
		s.skin_id = cubie_skin
		s.cells = c["cells"]
		s.color_idx = int(c["color"])
		s.face_mode = int(c.get("face", 0))
		add_child(s)
		_sprites.append(s)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	if _rect == null:
		return
	var total := Vector2(grid_w + tray_pad * 2.0, grid_h + tray_pad * 2.0)
	var cs := minf(size.x / total.x, size.y / total.y)
	var r := Rect2((size - total * cs) * 0.5, total * cs)
	_rect.position = r.position
	_rect.size = r.size
	for i in _sprites.size():
		var s: CubieSprite = _sprites[i]
		var c: Dictionary = cubies[i]
		var bw := 1
		var bh := 1
		for v in c["cells"]:
			bw = maxi(bw, (v as Vector2i).x + 1)
			bh = maxi(bh, (v as Vector2i).y + 1)
		var sp := s.pad
		s.size = Vector2(bw + sp * 2.0, bh + sp * 2.0) * cs
		s.position = r.position + (Vector2(tray_pad, tray_pad) + Vector2(c["at"]) - Vector2(sp, sp)) * cs


func bounce_all() -> void:
	for i in _sprites.size():
		var s: CubieSprite = _sprites[i]
		get_tree().create_timer(0.07 * i).timeout.connect(func():
			if is_instance_valid(s):
				s.bounce(0.8))
