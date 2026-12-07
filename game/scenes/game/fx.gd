## Lightweight one-shot effects for the board (particles, rings, floating text, confetti).
class_name GameFX
extends Node2D

const TEX := {
	"star": preload("res://assets/textures/star_particle.png"),
	"sparkle": preload("res://assets/textures/sparkle.png"),
	"soft": preload("res://assets/textures/soft_circle.png"),
	"ring": preload("res://assets/textures/ring.png"),
	"confetti": preload("res://assets/textures/confetti.png"),
}


func burst(p: Vector2, color: Color, amount: int = 22, tex: String = "star", speed: float = 520.0,
		scale_px: float = 46.0, dir: Vector2 = Vector2.ZERO, spread: float = 180.0, life: float = 0.7) -> void:
	var e := CPUParticles2D.new()
	e.texture = TEX.get(tex, TEX["star"])
	e.position = p
	e.one_shot = true
	e.explosiveness = 0.92
	e.amount = amount
	e.lifetime = life
	e.local_coords = false
	if dir != Vector2.ZERO:
		e.direction = dir
		e.spread = spread
	else:
		e.spread = 180.0
	e.initial_velocity_min = speed * 0.45
	e.initial_velocity_max = speed
	e.gravity = Vector2(0, 900)
	e.damping_min = 120
	e.damping_max = 260
	var tw := e.texture.get_width() if e.texture else 64
	e.scale_amount_min = scale_px / tw * 0.5
	e.scale_amount_max = scale_px / tw * 1.1
	e.angular_velocity_min = -360
	e.angular_velocity_max = 360
	e.angle_min = 0
	e.angle_max = 360
	var g := Gradient.new()
	g.set_color(0, color.lightened(0.35))
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	e.color_ramp = g
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.2, 1.0))
	curve.add_point(Vector2(1, 0.2))
	e.scale_amount_curve = curve
	add_child(e)
	e.emitting = true
	get_tree().create_timer(life + 0.3).timeout.connect(e.queue_free)


func ring(p: Vector2, color: Color, size_px: float = 220.0, t: float = 0.45) -> void:
	var s := Sprite2D.new()
	s.texture = TEX["ring"]
	s.position = p
	s.modulate = color
	var base := size_px / float(s.texture.get_width())
	s.scale = Vector2.ONE * base * 0.2
	add_child(s)
	var tw := s.create_tween().set_parallel(true)
	tw.tween_property(s, "scale", Vector2.ONE * base, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, t)
	tw.chain().tween_callback(s.queue_free)


func glow(p: Vector2, color: Color, size_px: float = 300.0, t: float = 0.5) -> void:
	var s := Sprite2D.new()
	s.texture = TEX["soft"]
	s.position = p
	s.modulate = Color(color.r, color.g, color.b, 0.8)
	var base := size_px / float(s.texture.get_width())
	s.scale = Vector2.ONE * base * 0.4
	var m := CanvasItemMaterial.new()
	m.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	s.material = m
	add_child(s)
	var tw := s.create_tween().set_parallel(true)
	tw.tween_property(s, "scale", Vector2.ONE * base, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 0.0, t)
	tw.chain().tween_callback(s.queue_free)


func float_text(p: Vector2, text: String, color: Color = Color.WHITE, px: int = 64, rise: float = 140.0, t: float = 0.9) -> void:
	var l := Label.new()
	l.text = text
	l.label_settings = UIK.settings(px, color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(l)
	l.size = l.get_combined_minimum_size()
	l.position = p - l.size * 0.5
	l.pivot_offset = l.size * 0.5
	l.scale = Vector2(0.3, 0.3)
	l.z_index = 50
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(l, "position:y", l.position.y - rise, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.25)
	tw.tween_callback(l.queue_free)


func confetti(area: Rect2, amount: int = 90) -> void:
	for i in 3:
		var e := CPUParticles2D.new()
		e.texture = TEX["confetti"]
		e.position = Vector2(area.position.x + area.size.x * (0.2 + 0.3 * i), area.position.y)
		e.one_shot = true
		e.explosiveness = 0.85
		e.amount = amount / 3
		e.lifetime = 2.4
		e.local_coords = false
		e.direction = Vector2(0, -1)
		e.spread = 60.0
		e.initial_velocity_min = 700
		e.initial_velocity_max = 1300
		e.gravity = Vector2(0, 1400)
		e.damping_min = 200
		e.damping_max = 400
		var tw := e.texture.get_width()
		e.scale_amount_min = 26.0 / tw
		e.scale_amount_max = 48.0 / tw
		e.angular_velocity_min = -500
		e.angular_velocity_max = 500
		e.angle_max = 360
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
		g.colors = PackedColorArray([Color("ff4d5e"), Color("ffd23a"), Color("5fd44a"), Color("3d8bff"), Color("ff5cc0"), Color("9b5cff")])
		e.color_initial_ramp = g
		add_child(e)
		e.emitting = true
		get_tree().create_timer(2.8).timeout.connect(e.queue_free)
