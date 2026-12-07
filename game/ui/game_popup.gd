## Modal popup: dimmed backdrop, candy panel, ribbon title, optional close button.
## Add content to `body` (VBoxContainer). Show with Router.open_popup(popup).
class_name GamePopup
extends Control

signal closed

var title := ""
var ribbon_style := "pink"
var closable := true
var panel_width := 920.0
var body: VBoxContainer
var panel: UIBox
var dim: ColorRect
var _closing := false


func _init(p_title: String = "", p_closable: bool = true) -> void:
	title = p_title
	closable = p_closable
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	dim = ColorRect.new()
	dim.color = Color(0.04, 0.01, 0.12, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = UIK.box("panel", 56, 44)
	panel.pad = Vector4(44, 92 if title != "" else 48, 44, 40)
	panel.custom_minimum_size = Vector2(panel_width, 0)
	center.add_child(panel)
	body = UIK.vbox(26, BoxContainer.ALIGNMENT_CENTER)
	panel.add_child(body)
	if title != "":
		var rib := UIK.box(ribbon_style, 40, 10)
		rib.top_level = true
		rib.pad = Vector4(56, 14, 56, 14)
		rib.add_child(UIK.label(title, 64))
		panel.add_child(rib)
		panel.resized.connect(func(): _place_ribbon(rib))
		rib.resized.connect(func(): _place_ribbon(rib))
	if closable:
		var x := UIK.icon_button("close", "red", 104)
		x.sound = "ui_back"
		x.top_level = true
		x.pressed.connect(close)
		panel.add_child(x)
		panel.resized.connect(func(): x.global_position = panel.global_position + Vector2(panel.size.x - 78, -34))
	build()
	_open_anim()


## Override in subclasses to fill `body`.
func build() -> void:
	pass


func _place_ribbon(rib: Control) -> void:
	rib.size = rib.get_combined_minimum_size()
	rib.global_position = panel.global_position + Vector2((panel.size.x - rib.size.x) * 0.5, -rib.size.y * 0.55)


func _open_anim() -> void:
	Audio.sfx("popup_open")
	dim.modulate.a = 0.0
	panel.modulate.a = 0.0
	await get_tree().process_frame
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2(0.7, 0.7)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(dim, "modulate:a", 1.0, 0.2)
	tw.tween_property(panel, "modulate:a", 1.0, 0.14)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.42).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	for c in panel.get_children():
		if c is Control and (c as Control).top_level:
			(c as Control).modulate.a = 0.0
			tw.tween_property(c, "modulate:a", 1.0, 0.2).set_delay(0.18)


func _on_dim_input(ev: InputEvent) -> void:
	if closable and ev is InputEventMouseButton and not ev.pressed:
		close()


## Router calls this on Android Back. Return true if handled.
func on_back() -> bool:
	if closable:
		close()
	return true


func close() -> void:
	if _closing:
		return
	_closing = true
	Audio.sfx("popup_close")
	var tw := create_tween().set_parallel(true)
	tw.tween_property(dim, "modulate:a", 0.0, 0.18)
	tw.tween_property(panel, "scale", Vector2(0.85, 0.85), 0.16).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(panel, "modulate:a", 0.0, 0.16)
	for c in panel.get_children():
		if c is Control and (c as Control).top_level:
			tw.tween_property(c, "modulate:a", 0.0, 0.1)
	await tw.finished
	closed.emit()
	queue_free()
