extends Control

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(UIK.background(1))
	var v := UIK.vbox(36, BoxContainer.ALIGNMENT_CENTER)
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(v)
	v.add_child(UIK.label("Cubie Gates", 120, Color("ffd23a")))
	var row := UIK.hbox(30, BoxContainer.ALIGNMENT_CENTER)
	for i in 5:
		var c := CubieSprite.new()
		c.color_idx = i * 2
		c.cells = [[Vector2i(0, 0)], [Vector2i(0, 0), Vector2i(1, 0)], [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)], [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)], [Vector2i(0, 0), Vector2i(0, 1)]][i]
		c.custom_minimum_size = Vector2(150, 150)
		row.add_child(c)
	v.add_child(row)
	for s in ["green", "blue", "orange", "pink"]:
		var b := UIK.button(s.capitalize(), s, Vector2(520, 140), "play" if s == "green" else "")
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(b)
	var ib := UIK.hbox(24, BoxContainer.ALIGNMENT_CENTER)
	for n in ["gear", "shop", "home", "map", "gift"]:
		ib.add_child(UIK.icon_button(n, "purple", 120))
	v.add_child(ib)
	await get_tree().create_timer(0.3).timeout
	var p := GamePopup.new("Level 12", true)
	Router.open_popup(p)
	p.body.add_child(UIK.body("Stars, coins and a quick tip go here. This is the candy popup panel.", 44))
	p.body.add_child(UIK.button("Play", "green", Vector2(440, 140), "play"))
	Router.toast("Hello toast!", "coin")
	await get_tree().create_timer(0.5).timeout
	print("vp ", get_viewport_rect().size, " popup ", p.size, " panel ", p.panel.size, " min ", p.panel.get_combined_minimum_size(), " body ", p.body.size, " bodymin ", p.body.get_combined_minimum_size())
	for c in p.body.get_children():
		print("  ", c, " min ", c.get_combined_minimum_size())
