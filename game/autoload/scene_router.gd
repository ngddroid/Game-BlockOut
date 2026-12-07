## Scene navigation with iris transitions, popup stack, toasts and Android Back handling (autoload "Router").
## Screens may implement `on_back() -> bool` (true = handled). Popups are stacked on their own layer.
extends Node

signal scene_changed(path: String)

const IRIS_CODE := """
shader_type canvas_item;
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
uniform float r = 1.6;
uniform float aspect = 0.5625;
uniform vec4 col : source_color = vec4(0.10, 0.07, 0.25, 1.0);
uniform vec4 rim : source_color = vec4(1.0, 0.82, 0.3, 1.0);
void fragment() {
	vec2 d = (UV - vec2(0.5, 0.46)) * vec2(aspect, 1.0);
	float l = length(d);
	float a = sstep(r, r + 0.012, l);
	float ring = sstep(0.02, 0.0, abs(l - r - 0.006)) * step(0.001, r);
	vec3 c = mix(col.rgb, rim.rgb, ring);
	COLOR = vec4(c, max(a, ring * 0.9));
}
"""

var params: Dictionary = {}
var current_path := ""
var busy := false

var _popup_layer: CanvasLayer
var _toast_layer: CanvasLayer
var _fade_layer: CanvasLayer
var _iris: ColorRect
var _iris_mat: ShaderMaterial
var _popups: Array[Control] = []
var _toast_y := 0.0


func _ready() -> void:
	_perf_setup()
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)

	_popup_layer = CanvasLayer.new()
	_popup_layer.layer = 50
	add_child(_popup_layer)
	_toast_layer = CanvasLayer.new()
	_toast_layer.layer = 70
	add_child(_toast_layer)
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 90
	add_child(_fade_layer)
	_iris = ColorRect.new()
	_iris.set_anchors_preset(Control.PRESET_FULL_RECT)
	_iris.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = IRIS_CODE
	_iris_mat = ShaderMaterial.new()
	_iris_mat.shader = sh
	_iris.material = _iris_mat
	_fade_layer.add_child(_iris)
	_set_iris(1.6)
	_iris.resized.connect(func(): _iris_mat.set_shader_parameter("aspect", _iris.size.x / maxf(1.0, _iris.size.y)))


func _set_iris(v: float) -> void:
	_iris_mat.set_shader_parameter("r", v)
	_iris.visible = v < 1.5
	_iris.mouse_filter = Control.MOUSE_FILTER_STOP if v < 1.5 else Control.MOUSE_FILTER_IGNORE


## Change screen with an iris wipe. `p` is readable by the next screen as Router.params.
func goto(path: String, p: Dictionary = {}, fast: bool = false) -> void:
	if busy:
		return
	busy = true
	params = p
	close_all_popups(true)
	Audio.sfx("swipe", 1.0, -4.0)
	var t := 0.22 if fast else 0.34
	var tw := create_tween()
	tw.tween_method(_set_iris, 1.0, 0.0, t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	await tw.finished
	get_tree().change_scene_to_file(path)
	current_path = path
	# the outgoing scene kept running under the iris and may have opened a popup (e.g. a win) - drop it
	close_all_popups(true)
	await get_tree().process_frame
	await get_tree().process_frame
	scene_changed.emit(path)
	var tw2 := create_tween()
	tw2.tween_method(_set_iris, 0.0, 1.0, t + 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	await tw2.finished
	_set_iris(1.6)
	busy = false


# ---------------------------------------------------------------- popups

func open_popup(p: Control) -> Control:
	_popup_layer.add_child(p)
	_popups.append(p)
	p.tree_exited.connect(func(): _popups.erase(p))
	return p


func has_popup() -> bool:
	return not _popups.is_empty()


func top_popup() -> Control:
	return _popups.back() if not _popups.is_empty() else null


func close_all_popups(instant: bool = false) -> void:
	for p in _popups.duplicate():
		if instant or not p.has_method("close"):
			p.queue_free()
		else:
			p.close()
	if instant:
		_popups.clear()


## Simple yes/no dialog.
func confirm(title: String, text: String, yes_text: String, on_yes: Callable, no_text: String = "Cancel",
		yes_variant: String = "green") -> GamePopup:
	var p := GamePopup.new(title, true)
	open_popup(p)
	p.body.add_child(UIK.body(text, 44))
	var row := UIK.hbox(30, BoxContainer.ALIGNMENT_CENTER)
	var no := UIK.button(no_text, "gray", Vector2(340, 130), "", 48)
	no.sound = "ui_back"
	no.pressed.connect(p.close)
	var yes := UIK.button(yes_text, yes_variant, Vector2(340, 130), "", 48)
	yes.pressed.connect(func():
		p.close()
		on_yes.call())
	row.add_child(no)
	row.add_child(yes)
	p.body.add_child(UIK.spacer(10))
	p.body.add_child(row)
	return p


# ---------------------------------------------------------------- toasts

func toast(text: String, icon_name: String = "", style: String = "dark") -> void:
	var b := UIK.box(style, 44, 22)
	b.pad = Vector4(36, 18, 40, 18)
	b.lip = 8
	var row := UIK.hbox(16, BoxContainer.ALIGNMENT_CENTER)
	if icon_name != "":
		row.add_child(UIK.icon(icon_name, 64))
	var l := UIK.label(text, 42)
	row.add_child(l)
	b.add_child(row)
	_toast_layer.add_child(b)
	var vw := b.get_viewport_rect().size
	var tw_px := UIK.TITLE_FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 42).x
	if tw_px > vw.x - 300:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = vw.x - 300 - (80 if icon_name != "" else 0)
	await get_tree().process_frame
	b.size = b.get_combined_minimum_size()
	var top := UIK.safe_insets(b.get_viewport()).x + 200.0
	b.position = Vector2((vw.x - b.size.x) * 0.5, top - 260)
	b.modulate.a = 0.0
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(b, "position:y", top, 0.38).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "modulate:a", 1.0, 0.2)
	tw.chain().tween_interval(1.9)
	tw.chain().tween_property(b, "modulate:a", 0.0, 0.3)
	tw.chain().tween_callback(b.queue_free)


# ---------------------------------------------------------------- back

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST:
		Save.save_now()
		get_tree().quit()


func _input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed and not ev.echo and ev.keycode == KEY_ESCAPE:
		back()
		get_viewport().set_input_as_handled()


func back() -> void:
	if busy:
		return
	if Ads.showing():
		return
	var top := top_popup()
	if top:
		if top.has_method("on_back"):
			top.on_back()
		else:
			top.queue_free()
		return
	var scene := get_tree().current_scene
	if scene and scene.has_method("on_back") and scene.on_back():
		return
	confirm("Leave?", "Your progress is saved.\nSee you soon!", "Quit", func():
		Save.save_now()
		get_tree().quit(), "Stay", "red")


# ---------------------------------------------------------------- debug perf log (logcat tag "godot")
# Mobile debug builds only: every 2 s prints fps, worst frame, script time per frame (all _process
# callbacks, measured between a first and a last processing node) and the renderer's CPU/GPU time.

var _perf_t := 0.0
var _perf_min := 999.0
var _perf_frames := 0
var _perf_script_us := 0
var _perf_begin := 0
var _perf_on := false


class PerfEnd extends Node:
	var owner_router: Node
	func _process(_d: float) -> void:
		owner_router._perf_script_us += Time.get_ticks_usec() - owner_router._perf_begin


func _perf_setup() -> void:
	_perf_on = OS.is_debug_build() and OS.has_feature("mobile")
	if not _perf_on:
		set_process(false)
		return
	process_priority = -100000
	var e := PerfEnd.new()
	e.owner_router = self
	e.process_priority = 100000
	add_child(e)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _process(delta: float) -> void:
	if not _perf_on:
		set_process(false)
		return
	_perf_begin = Time.get_ticks_usec()
	_perf_t += delta
	_perf_frames += 1
	_perf_min = minf(_perf_min, 1.0 / maxf(delta, 0.0001))
	if _perf_t >= 2.0:
		_perf_apply_hide()
		var rid := get_viewport().get_viewport_rid()
		print("CGPERF fps=%d min=%d script_ms=%.2f rcpu_ms=%.2f rgpu_ms=%.2f nodes=%d scene=%s" % [
			Engine.get_frames_per_second(), int(_perf_min), _perf_script_us / 1000.0 / maxf(1.0, _perf_frames),
			RenderingServer.viewport_get_measured_render_time_cpu(rid) + RenderingServer.get_frame_setup_time_cpu(),
			RenderingServer.viewport_get_measured_render_time_gpu(rid),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT), current_path.get_file()])
		_perf_t = 0.0
		_perf_min = 999.0
		_perf_frames = 0
		_perf_script_us = 0


# Debug bisect helper: `adb shell run-as <pkg> sh -c 'echo ui_box.gd > files/perf_hide.txt'` hides every
# canvas item whose script/class/shader file name contains a listed word (one per line); empty file = show all.
var _perf_hidden: Array = []


func _perf_apply_hide() -> void:
	var words: PackedStringArray = []
	if FileAccess.file_exists("user://perf_hide.txt"):
		for l in FileAccess.get_file_as_string("user://perf_hide.txt").split("\n"):
			if l.strip_edges() != "":
				words.append(l.strip_edges())
	for n in _perf_hidden:
		if is_instance_valid(n):
			n.visible = true
	_perf_hidden.clear()
	if words.is_empty() or get_tree().current_scene == null:
		return
	_perf_hide_walk(get_tree().current_scene, words)
	print("CGPERF hiding ", words, " -> ", _perf_hidden.size(), " items")


func _perf_hide_walk(n: Node, words: PackedStringArray) -> void:
	if n is CanvasItem and (n as CanvasItem).visible:
		var tag: String = n.get_class() + " " + String(n.name)
		if n.get_script():
			tag += " " + (n.get_script() as Script).resource_path.get_file()
		var m = (n as CanvasItem).material
		if m is ShaderMaterial and (m as ShaderMaterial).shader:
			tag += " " + (m as ShaderMaterial).shader.resource_path.get_file()
		for w in words:
			if tag.contains(w):
				(n as CanvasItem).visible = false
				_perf_hidden.append(n)
				return
	for c in n.get_children():
		_perf_hide_walk(c, words)
