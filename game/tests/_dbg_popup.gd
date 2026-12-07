extends SceneTree
func _init() -> void:
	await process_frame
	var p := GamePopup.new("Level 12", true)
	root.get_node("/root/Router").open_popup(p)
	p.body.add_child(UIK.body("Stars, coins and a quick tip go here. This is the candy popup panel.", 44))
	p.body.add_child(UIK.button("Play", "green", Vector2(440, 140), "play"))
	for i in 5:
		await process_frame
	print("vp ", root.get_visible_rect().size, " popup ", p.size, " panel ", p.panel.size, " min ", p.panel.get_combined_minimum_size(), " body ", p.body.size, " bodymin ", p.body.get_combined_minimum_size())
	for c in p.body.get_children():
		print("  ", c, " min ", c.get_combined_minimum_size())
	quit()
