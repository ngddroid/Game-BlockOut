## Shared scaffolding for the Shop / Themes / Rewards tabs: a scrolling column that keeps clear of the
## shell's top and bottom bars, header/section builders and staggered entrance animations.
extends Control

const FX := preload("res://scenes/main/widgets/fx.gd")
const CREAM := Color("fff8ec")
const SIDE := 40

var scroll: ScrollContainer
var pad_box: MarginContainer
var column: VBoxContainer
var _anim_running := false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func setup_scroll(sep: int = 34) -> void:
	scroll = ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.follow_focus = false
	add_child(scroll)
	pad_box = UIK.margin(SIDE, 240, SIDE, 280)
	pad_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(pad_box)
	column = UIK.vbox(sep)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pad_box.add_child(column)
	resized.connect(update_pads)
	update_pads.call_deferred()


## (top, bottom) space in this tab that is covered by the shell's bars.
func bar_pads() -> Vector2:
	if not is_inside_tree():
		return Vector2(230, 260)
	var safe := UIK.safe_insets(get_viewport())
	var top := 230.0 + safe.x
	var bot := 260.0 + safe.y
	var s := get_tree().current_scene
	if s and s != self:
		if s.has_method("top_bar_height"):
			top = float(s.call("top_bar_height"))
		if s.has_method("bottom_bar_height"):
			bot = float(s.call("bottom_bar_height"))
	var vp_h := get_viewport_rect().size.y
	var gr := get_global_rect()
	return Vector2(maxf(0.0, top - gr.position.y), maxf(0.0, gr.end.y - (vp_h - bot)))


func update_pads() -> void:
	if pad_box == null:
		return
	var p := bar_pads()
	pad_box.add_theme_constant_override("margin_top", int(p.x) + 18)
	pad_box.add_theme_constant_override("margin_bottom", int(p.y) + 40)


func shell() -> Node:
	return get_tree().current_scene if is_inside_tree() else null


func switch_tab(tab: String) -> void:
	var s := shell()
	if s and s.has_method("switch_tab"):
		s.call("switch_tab", tab)
	else:
		Router.goto("res://scenes/main/main.tscn", {"tab": tab})


## Big gold page title with a friendly subtitle.
func make_header(title: String, subtitle: String) -> Control:
	var v := UIK.vbox(2, BoxContainer.ALIGNMENT_CENTER)
	var t := UIK.label(title, 104, Color("ffd23a"))
	v.add_child(t)
	var s := UIK.label(subtitle, 38, CREAM, "body")
	s.modulate.a = 0.92
	v.add_child(s)
	return v


## Section label: icon + title + soft divider line.
func make_section(title: String, icon_name: String = "") -> Control:
	var h := UIK.hbox(16)
	h.custom_minimum_size.y = 76
	if icon_name != "":
		h.add_child(UIK.icon(icon_name, 64))
	h.add_child(UIK.label(title, 56, Color.WHITE, "title", HORIZONTAL_ALIGNMENT_LEFT))
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.22)
	line.custom_minimum_size = Vector2(0, 5)
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(line)
	return h


## Small rounded pill with an icon and text (prices, counts, timers).
func make_pill(text: String, icon_name: String = "", style: String = "night", px: int = 38) -> UIBox:
	var b := UIK.box(style, 30, 0)
	b.pad = Vector4(18 if icon_name != "" else 24, 8, 24, 8)
	b.lip = 5
	b.shadow_px = 6
	var h := UIK.hbox(8, BoxContainer.ALIGNMENT_CENTER)
	if icon_name != "":
		h.add_child(UIK.icon(icon_name, px + 10))
	var l := UIK.label(text, px)
	l.name = "Text"
	h.add_child(l)
	b.add_child(h)
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## Staggered springy entrance for the column's children (re-played when the tab is shown).
func animate_in() -> void:
	if column == null or _anim_running:
		return
	_anim_running = true
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var i := 0
	for c in column.get_children():
		if c is Control and (c as Control).visible:
			UIK.pop_in(c, 0.05 * mini(i, 9), 0.82)
			i += 1
	await get_tree().create_timer(0.6).timeout
	_anim_running = false


func global_center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func vp_center() -> Vector2:
	return get_viewport_rect().size * 0.5


## Shell calls this when the already-selected tab button is tapped again: glide back to the top.
func on_reselect() -> void:
	if scroll and scroll.scroll_vertical > 0:
		var tw := create_tween()
		tw.tween_property(scroll, "scroll_vertical", 0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
