## Rewarded-ad facade (autoload "Ads").
## Debug builds show a clearly-labelled TEST ad overlay and grant the reward; release builds have no ad
## network yet, so `available()` is false and callers hide every "watch ad" button.
## Swap `_show_test_ad` for a real SDK call later - callers only ever use show_rewarded().
extends Node

signal reward_granted(placement: String)

var _layer: CanvasLayer
var _showing := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = CanvasLayer.new()
	_layer.layer = 80
	add_child(_layer)


func available() -> bool:
	# CG_NO_ADS=1 previews the release behaviour (no ad buttons) in a debug run
	return OS.is_debug_build() and OS.get_environment("CG_NO_ADS") == ""


func showing() -> bool:
	return _showing


## on_done(granted: bool)
func show_rewarded(placement: String, on_done: Callable) -> void:
	if _showing:
		return
	if not available():
		Router.toast("Video rewards are coming soon!", "ad")
		on_done.call(false)
		return
	_show_test_ad(placement, on_done)


func _show_test_ad(placement: String, on_done: Callable) -> void:
	_showing = true
	Audio.duck(true)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(root)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.01, 0.06, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var card := UIK.box("dark", 50, 40)
	card.custom_minimum_size = Vector2(860, 0)
	center.add_child(card)
	var v := UIK.vbox(28, BoxContainer.ALIGNMENT_CENTER)
	card.add_child(v)
	v.add_child(UIK.label("TEST AD", 40, Color("ffd23a")))
	v.add_child(UIK.label("Debug build only", 34, Color(1, 1, 1, 0.7), "body"))
	var art := UIK.icon("ad", 260)
	v.add_child(art)
	var msg := UIK.label("Your reward is on the way…", 46)
	v.add_child(msg)
	var bar_bg := UIK.box("night", 24, 0)
	bar_bg.custom_minimum_size = Vector2(640, 48)
	bar_bg.lip = 0
	v.add_child(bar_bg)
	var fill := ColorRect.new()
	fill.color = Color("8ef56b")
	fill.position = Vector2(10, 10)
	fill.size = Vector2(0, 28)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.add_child(fill)
	fill.top_level = false
	var btn := UIK.button("Collect", "green", Vector2(440, 136), "check")
	btn.modulate.a = 0.0
	btn.disabled = true
	v.add_child(btn)
	UIK.pop_in(card)
	var spin := art.create_tween().set_loops()
	spin.tween_property(art, "scale", Vector2(1.08, 1.08), 0.4).set_trans(Tween.TRANS_SINE)
	spin.tween_property(art, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_SINE)
	art.pivot_offset = Vector2(130, 130)
	var tw := root.create_tween()
	tw.tween_method(func(x: float): fill.size.x = 620.0 * x, 0.0, 1.0, 2.6)
	await tw.finished
	if not is_instance_valid(root):
		return
	msg.text = "Reward ready!"
	btn.disabled = false
	btn.create_tween().tween_property(btn, "modulate:a", 1.0, 0.2)
	btn.pulse = true
	await btn.pressed
	Audio.sfx("reward")
	root.queue_free()
	_showing = false
	Audio.duck(false)
	reward_granted.emit(placement)
	on_done.call(true)
