## Live preview of a cosmetic (cubie skin, tray skin or background) clipped to a rounded frame.
## `big` adds extra detail for the full preview popup.
extends Panel

const TrayPreview := preload("res://scenes/main/widgets/tray_preview.gd")

var item: Dictionary = {}
var big := false
var radius := 30

var _cubies: Array = []
var _tray: Control


func _init(p_item: Dictionary = {}, p_big: bool = false) -> void:
	item = p_item
	big = p_big
	radius = 44 if big else 30
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("1f1650")
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	add_theme_stylebox_override("panel", sb)


func _ready() -> void:
	match str(item.get("kind", "cubie")):
		"cubie":
			_build_cubies()
		"tray":
			_build_tray()
		_:
			_build_bg()
	# ink rim drawn above the content (clipped to the same rounded shape)
	var rim := Panel.new()
	rim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rim.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0)
	sb.border_color = Color(UIK.INK, 0.85)
	sb.set_border_width_all(5)
	sb.set_corner_radius_all(radius)
	sb.anti_aliasing = true
	sb.draw_center = false
	rim.add_theme_stylebox_override("panel", sb)
	add_child(rim)


func _stage_bg(world_idx: int, dim: float) -> ColorRect:
	var bg := UIK.background(1, Skins.WORLDS[world_idx])
	(bg.material as ShaderMaterial).set_shader_parameter("cube_amt", 0.35)
	bg.modulate = Color(dim, dim, dim)
	add_child(bg)
	return bg


func _build_cubies() -> void:
	_stage_bg(0, 0.55)
	var rows_box := VBoxContainer.new()
	rows_box.alignment = BoxContainer.ALIGNMENT_CENTER
	rows_box.add_theme_constant_override("separation", 0)
	rows_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rows_box)
	var rows := [[
		{"cells": [Vector2i(0, 0), Vector2i(0, 1)], "color": 0, "face": 1},
		{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)], "color": 5, "face": 0},
		{"cells": [Vector2i(0, 0)], "color": 2, "face": 5},
	]]
	if big:
		rows = [[
			{"cells": [Vector2i(0, 0), Vector2i(0, 1)], "color": 0, "face": 1},
			{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)], "color": 5, "face": 0},
			{"cells": [Vector2i(0, 0)], "color": 7, "face": 3},
		], [
			{"cells": [Vector2i(0, 0)], "color": 2, "face": 5},
			{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], "color": 3, "face": 0},
			{"cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], "color": 6, "face": 4},
		]]
	var row_units: Array[float] = []
	var row_heights: Array[float] = []
	for r in rows:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 6)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rows_box.add_child(row)
		var units := 0.0
		var hmax := 0.0
		for sh in r:
			var s := CubieSprite.new()
			s.skin_id = str(item.get("id", ""))
			s.cells = sh["cells"]
			s.color_idx = int(sh["color"])
			s.face_mode = int(sh["face"])
			s.size_flags_vertical = Control.SIZE_SHRINK_END
			row.add_child(s)
			_cubies.append(s)
			var bw := 1
			var bh := 1
			for v in sh["cells"]:
				bw = maxi(bw, (v as Vector2i).x + 1)
				bh = maxi(bh, (v as Vector2i).y + 1)
			units += bw + 0.64
			hmax = maxf(hmax, bh + 0.64)
		row_units.append(units)
		row_heights.append(hmax)
	var fit := func():
		var tot_h := 0.0
		var max_u := 0.0
		for i in row_units.size():
			tot_h += row_heights[i]
			max_u = maxf(max_u, row_units[i])
		var cs := minf((size.y * 0.86) / tot_h, (size.x - 50.0) / max_u)
		for s in _cubies:
			var bw := 1
			var bh := 1
			for v in (s as CubieSprite).cells:
				bw = maxi(bw, (v as Vector2i).x + 1)
				bh = maxi(bh, (v as Vector2i).y + 1)
			(s as Control).custom_minimum_size = Vector2(bw + 0.64, bh + 0.64) * cs
	resized.connect(fit)
	fit.call()


func _build_tray() -> void:
	_stage_bg(5, 0.5)
	var t := TrayPreview.new()
	t.skin = item
	t.set_anchors_preset(Control.PRESET_FULL_RECT)
	t.offset_left = 14
	t.offset_right = -14
	t.offset_top = 10
	t.offset_bottom = -10
	if big:
		t.grid_w = 5
		t.grid_h = 4
		t.holes = [Vector2i(4, 0), Vector2i(0, 3)]
		t.cubies = [
			{"at": Vector2i(0, 0), "cells": [Vector2i(0, 0), Vector2i(1, 0)], "color": 0},
			{"at": Vector2i(3, 0), "cells": [Vector2i(0, 0), Vector2i(0, 1)], "color": 5},
			{"at": Vector2i(1, 1), "cells": [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)], "color": 3, "face": 1},
			{"at": Vector2i(4, 2), "cells": [Vector2i(0, 0), Vector2i(0, 1)], "color": 7},
			{"at": Vector2i(2, 3), "cells": [Vector2i(0, 0)], "color": 2, "face": 5},
		]
	add_child(t)
	_tray = t


func _build_bg() -> void:
	var wi := int(item.get("world", -1))
	if wi >= 0:
		_stage_bg(wi, 1.0)
	else:
		# "World Tour": a split of several chapter worlds
		var split := HBoxContainer.new()
		split.add_theme_constant_override("separation", 0)
		split.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(split)
		var worlds := [0, 1, 2, 3, 5] if big else [0, 1, 2, 3]
		for i in worlds.size():
			var bg := UIK.background(1, Skins.WORLDS[worlds[i]])
			bg.set_anchors_preset(Control.PRESET_TOP_LEFT)
			bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			split.add_child(bg)
			if i < worlds.size() - 1:
				var sep := ColorRect.new()
				sep.color = Color(UIK.INK, 0.7)
				sep.custom_minimum_size = Vector2(4, 0)
				sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
				split.add_child(sep)
	if big:
		var t := TrayPreview.new()
		t.skin = Skins.tray_skin()
		t.set_anchors_preset(Control.PRESET_FULL_RECT)
		t.offset_left = 120
		t.offset_right = -120
		t.offset_top = 90
		t.offset_bottom = -90
		add_child(t)
		_tray = t
	else:
		var s := CubieSprite.new()
		s.color_idx = 7
		s.face_mode = 0
		add_child(s)
		_cubies.append(s)
		var place := func():
			var px := size.y * 0.42
			s.size = Vector2(px, px)
			s.position = (size - s.size) * 0.5 + Vector2(0, size.y * 0.08)
		resized.connect(place)
		place.call()
		var bob := s.create_tween().set_loops()
		bob.tween_property(s, "rotation", 0.08, 1.2).set_trans(Tween.TRANS_SINE)
		bob.tween_property(s, "rotation", -0.08, 1.2).set_trans(Tween.TRANS_SINE)


func bounce() -> void:
	for i in _cubies.size():
		var s: CubieSprite = _cubies[i]
		get_tree().create_timer(0.06 * i).timeout.connect(func():
			if is_instance_valid(s):
				s.bounce(0.9))
	if _tray and _tray.has_method("bounce_all"):
		_tray.bounce_all()
