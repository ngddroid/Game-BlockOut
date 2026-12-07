## Reward effects shared by the Shop / Themes / Rewards tabs: coin fly, sparkle bursts, light rays.
## Static helpers; use via `const FX := preload("res://scenes/main/widgets/fx.gd")`.
extends RefCounted

const LAYER_META := "_cg_fx_layer"


## Overlay layer above popups (50) and below toasts (70), shared by every effect.
static func layer(tree: SceneTree) -> CanvasLayer:
	var root := tree.root
	if root.has_meta(LAYER_META):
		var l = root.get_meta(LAYER_META)
		if is_instance_valid(l):
			return l
	var cl := CanvasLayer.new()
	cl.layer = 60
	cl.name = "TabFX"
	root.add_child(cl)
	root.set_meta(LAYER_META, cl)
	return cl


## Where coins should fly to: the shell's coin counter (a method on the scene, or any node in it with
## coin_center(), e.g. CoinPill), else the top-left area where the shell keeps its coin pill.
static func coin_target(tree: SceneTree) -> Vector2:
	var s := tree.current_scene
	if s:
		for m in ["coin_target", "coin_target_global", "coin_anchor", "coin_pos"]:
			if s.has_method(m):
				var v = s.call(m)
				if v is Vector2:
					return v
				if v is Control and is_instance_valid(v):
					return (v as Control).get_global_rect().get_center()
		var pill := _coin_pill(s)
		if pill:
			return pill.call("coin_center")
	return Vector2(260.0, UIK.safe_insets(tree.root).x + 84.0)


static func _coin_pill(s: Node) -> Node:
	var direct = s.get("_coins")
	if direct is Node and is_instance_valid(direct) and (direct as Node).has_method("coin_center"):
		return direct
	for n in s.find_children("*", "Control", true, false):
		if n.has_method("coin_center") and (n as Control).is_visible_in_tree():
			return n
	return null


static func _bump_counter(tree: SceneTree) -> void:
	var s := tree.current_scene
	if s:
		for m in ["bump_coins", "pulse_coins"]:
			if s.has_method(m):
				s.call(m)
				return
		var pill := _coin_pill(s)
		if pill and pill.has_method("bump"):
			pill.call("bump")


## Coins (or any icon) burst out of `from` and swoop into `to` one after another.
static func coin_fly(tree: SceneTree, from: Vector2, to: Vector2, count: int = 9, icon_name: String = "coin",
		done: Callable = Callable(), px: float = 88.0, to_counter: bool = true) -> void:
	var l := layer(tree)
	Audio.sfx("coin_fly")
	for i in count:
		var c := UIK.icon(icon_name, px)
		c.size = Vector2(px, px)
		c.pivot_offset = c.size * 0.5
		c.position = from - c.size * 0.5
		c.scale = Vector2.ZERO
		l.add_child(c)
		var burst := from + Vector2(randf_range(-190, 190), randf_range(-170, 80))
		var ctrl := (burst + to) * 0.5 + Vector2(randf_range(-260, 260), randf_range(80, 260))
		var delay := 0.035 * i
		var last := i == count - 1
		var tw := c.create_tween()
		tw.tween_interval(delay)
		tw.tween_property(c, "scale", Vector2.ONE * randf_range(0.9, 1.15), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(c, "position", burst - c.size * 0.5, 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(c, "rotation", randf_range(-0.6, 0.6), 0.26)
		tw.tween_interval(0.06 + 0.02 * i)
		tw.tween_method(func(t: float):
			var a := burst.lerp(ctrl, t)
			var b := ctrl.lerp(to, t)
			c.position = a.lerp(b, t) - c.size * 0.5
			c.scale = Vector2.ONE * lerpf(1.0, 0.62, t), 0.0, 1.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.tween_callback(func():
			Audio.sfx("coin_collect", 0.9 + 0.05 * i, -3.0)
			Haptics.tick()
			if to_counter:
				_bump_counter(tree)
			c.queue_free()
			if last and done.is_valid():
				done.call())


## Shiny star/sparkle burst at a global point.
static func sparkle(tree: SceneTree, at: Vector2, count: int = 14, colors: Array = [], radius: float = 260.0) -> void:
	var l := layer(tree)
	if colors.is_empty():
		colors = [Color("ffd23a"), Color("ffffff"), Color("ff8ad8"), Color("7ad6ff")]
	# soft flash ring
	var ring := Ring.new()
	ring.size = Vector2(radius, radius) * 2.0
	ring.position = at - ring.size * 0.5
	ring.color = Color(1, 0.95, 0.7, 0.9)
	l.add_child(ring)
	var rt := ring.create_tween()
	rt.tween_property(ring, "t", 1.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	rt.tween_callback(ring.queue_free)
	for i in count:
		var s := UIK.icon("star", randf_range(36, 64))
		s.size = s.custom_minimum_size
		s.pivot_offset = s.size * 0.5
		s.position = at - s.size * 0.5
		s.modulate = colors[i % colors.size()]
		s.scale = Vector2.ZERO
		l.add_child(s)
		var ang := TAU * float(i) / float(count) + randf_range(-0.2, 0.2)
		var dist := radius * randf_range(0.55, 1.05)
		var dest := at + Vector2(cos(ang), sin(ang)) * dist - s.size * 0.5
		var tw := s.create_tween().set_parallel(true)
		tw.tween_property(s, "scale", Vector2.ONE * randf_range(0.8, 1.3), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "position", dest, 0.62).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(s, "rotation", randf_range(-3.0, 3.0), 0.7)
		tw.tween_property(s, "modulate:a", 0.0, 0.3).set_delay(0.42)
		tw.chain().tween_callback(s.queue_free)


## Floating "+N" text that rises and fades from a global point.
static func float_text(tree: SceneTree, at: Vector2, text: String, color: Color = Color("ffd23a"), px: int = 64) -> void:
	var l := layer(tree)
	var lb := UIK.label(text, px, color)
	l.add_child(lb)
	lb.size = lb.get_combined_minimum_size()
	lb.pivot_offset = lb.size * 0.5
	lb.position = at - lb.size * 0.5
	lb.scale = Vector2(0.4, 0.4)
	var tw := lb.create_tween().set_parallel(true)
	tw.tween_property(lb, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "position:y", lb.position.y - 170.0, 1.0).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lb, "modulate:a", 0.0, 0.35).set_delay(0.7)
	tw.chain().tween_callback(lb.queue_free)


## Expanding soft ring used by sparkle().
class Ring extends Control:
	var color := Color.WHITE
	var t := 0.0:
		set(v):
			t = v
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var r := size.x * 0.5 * (0.2 + 0.8 * t)
		var c := color
		c.a = color.a * (1.0 - t)
		draw_arc(size * 0.5, r, 0, TAU, 64, c, 18.0 * (1.0 - t) + 2.0, true)
		var f := color
		f.a = 0.35 * (1.0 - t) * (1.0 - t)
		draw_circle(size * 0.5, r * 0.8, f)


## Slowly rotating candy light rays (behind chests, prizes, mascots).
class Rays extends Control:
	var color := Color(1.0, 0.92, 0.55, 0.55)
	var count := 14
	var speed := 0.25
	var _a := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _process(delta: float) -> void:
		_a += delta * speed
		queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5
		var w := PI / float(count) * 0.55
		for i in count:
			var a := _a + TAU * float(i) / float(count)
			var pts := PackedVector2Array([c, c + Vector2(cos(a - w), sin(a - w)) * r, c + Vector2(cos(a + w), sin(a + w)) * r])
			var edge := color
			edge.a = 0.0
			draw_polygon(pts, PackedColorArray([color, edge, edge]))
		var glow := color
		glow.a *= 0.7
		draw_circle(c, r * 0.3, glow)
		glow.a *= 0.5
		draw_circle(c, r * 0.45, glow)
