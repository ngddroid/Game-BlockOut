## UI kit helpers (fonts, colours, label/icon factories). Static only.
class_name UIK
extends RefCounted

const INK := Color("1b1240")
const CREAM := Color("fff8ec")
const GOLD := Color("ffd23a")

const TITLE_FONT := preload("res://assets/fonts/LilitaOne-Regular.ttf")
const BODY_FONT := preload("res://assets/fonts/Fredoka.ttf")
const BOX_SHADER := preload("res://assets/shaders/ui_box.gdshader")
const BG_SHADER := preload("res://assets/shaders/background.gdshader")

## name: [top, bottom, lip]
const STYLES := {
	"green": [Color("8ef56b"), Color("3fc43a"), Color("23862a")],
	"blue": [Color("7ad6ff"), Color("2f8bff"), Color("1c4fc4")],
	"orange": [Color("ffd36b"), Color("ff9a2e"), Color("c45a12")],
	"pink": [Color("ffa3dd"), Color("ff4fae"), Color("b8287a")],
	"purple": [Color("bb94ff"), Color("7a4dff"), Color("4a26b8")],
	"red": [Color("ff8f8f"), Color("ff3d55"), Color("b81c33")],
	"gray": [Color("d2cfe3"), Color("9894b3"), Color("5c587a")],
	"gold": [Color("fff09a"), Color("ffc53a"), Color("c47f0a")],
	"teal": [Color("8af5e4"), Color("1fc7b0"), Color("0e8475")],
	"panel": [Color("fffaff"), Color("efe7fd"), Color("c4b6ea")],
	"card": [Color("ffffff"), Color("f4effe"), Color("d4c8f2")],
	"dark": [Color("44338c"), Color("2e2068"), Color("1a1142")],
	"night": [Color("2b1f63"), Color("231953"), Color("150d36")],
	"glass": [Color(0.24, 0.16, 0.52, 0.92), Color(0.17, 0.11, 0.40, 0.92), Color(0.10, 0.06, 0.25, 0.95)],
}

static var _icons: Dictionary = {}
static var _ls: Dictionary = {}


static func icon_tex(icon_name: String) -> Texture2D:
	if _icons.has(icon_name):
		return _icons[icon_name]
	var path := "res://assets/svg/%s.svg" % icon_name
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_icons[icon_name] = t
	return t


static func icon(icon_name: String, px: float = 64.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = icon_tex(icon_name)
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.custom_minimum_size = Vector2(px, px)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Label settings cache. kind: "title" (Lilita + ink outline + shadow), "body" (Fredoka), "plain"
static func settings(px: int, color: Color = Color.WHITE, kind: String = "title", outline: int = -1) -> LabelSettings:
	var key := "%s|%d|%s|%d" % [kind, px, color.to_html(), outline]
	if _ls.has(key):
		return _ls[key]
	var s := LabelSettings.new()
	s.font = TITLE_FONT if kind == "title" else BODY_FONT
	s.font_size = px
	s.font_color = color
	if kind == "title":
		s.outline_size = outline if outline >= 0 else maxi(4, int(px * 0.16))
		s.outline_color = INK
		s.shadow_size = 0
		s.shadow_color = Color(0.05, 0.0, 0.15, 0.55)
		s.shadow_offset = Vector2(0, maxf(2.0, px * 0.07))
	elif outline > 0:
		s.outline_size = outline
		s.outline_color = INK
	_ls[key] = s
	return s


static func label(text: String, px: int = 48, color: Color = Color.WHITE, kind: String = "title",
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, outline: int = -1) -> Label:
	var l := Label.new()
	l.text = text
	l.label_settings = settings(px, color, kind, outline)
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func body(text: String, px: int = 40, color: Color = INK, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := label(text, px, color, "body", align)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


static func box(style: String = "panel", radius: float = 40.0, pad: float = 28.0) -> UIBox:
	var b := UIBox.new()
	b.style = style
	b.radius = radius
	b.pad = Vector4(pad, pad, pad, pad)
	return b


static func button(text: String, variant: String = "green", min_size: Vector2 = Vector2(420, 136),
		icon_name: String = "", font_px: int = 52) -> GameButton:
	var b := GameButton.new()
	b.text = text
	b.variant = variant
	b.icon_name = icon_name
	b.font_px = font_px
	b.custom_minimum_size = min_size
	return b


static func icon_button(icon_name: String, variant: String = "purple", px: float = 116.0) -> GameButton:
	var b := GameButton.new()
	b.icon_name = icon_name
	b.variant = variant
	b.radius = px * 0.32
	b.custom_minimum_size = Vector2(px, px)
	b.icon_px = px * 0.62
	return b


static func vbox(sep: int = 20, align: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_BEGIN) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	v.alignment = align
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return v


static func hbox(sep: int = 20, align: BoxContainer.AlignmentMode = BoxContainer.ALIGNMENT_BEGIN) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	h.alignment = align
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return h


static func margin(l: int, t: int, r: int, b: int) -> MarginContainer:
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", l)
	m.add_theme_constant_override("margin_top", t)
	m.add_theme_constant_override("margin_right", r)
	m.add_theme_constant_override("margin_bottom", b)
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return m


static func spacer(h: float = 0.0, w: float = 0.0, expand: bool = false) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if expand:
		c.size_flags_vertical = Control.SIZE_EXPAND_FILL
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


## Full-rect animated world background (ColorRect + background shader).
## Full-screen background for whole screens: half-resolution render (see BgLayer). Use `.mat` for the material.
static func screen_background(level: int = 1, world: Dictionary = {}) -> BgLayer:
	return BgLayer.new(level, world)


## Background drawn at full resolution (small previews/cards).
static func background(level: int = 1, world: Dictionary = {}) -> ColorRect:
	var r := ColorRect.new()
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var m := ShaderMaterial.new()
	m.shader = BG_SHADER
	r.material = m
	Skins.apply_background(m, level, world)
	r.resized.connect(func(): m.set_shader_parameter("aspect", r.size.x / maxf(1.0, r.size.y)))
	return r


static func fmt(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


static func fmt_time(sec: float) -> String:
	var s := maxi(0, int(ceil(sec)))
	return "%d:%02d" % [s / 60, s % 60]


## Safe-area insets in canvas units (top, bottom) for notches / gesture bars.
static func safe_insets(vp: Viewport) -> Vector2:
	if not OS.has_feature("mobile"):
		return Vector2.ZERO   # desktop "safe area" is just the dock/menu bar
	var safe := DisplayServer.get_display_safe_area()
	var screen := DisplayServer.screen_get_size()
	if screen.y <= 0 or safe.size.y <= 0:
		return Vector2(0, 0)
	var scale := vp.get_visible_rect().size.y / float(screen.y)
	var top := float(safe.position.y) * scale
	var bottom := float(screen.y - safe.end.y) * scale
	return Vector2(clampf(top, 0, 160), clampf(bottom, 0, 160))


## Pop-in animation for any control (scale from 0.6 with a springy overshoot).
static func pop_in(c: Control, delay: float = 0.0, from: float = 0.6) -> void:
	c.pivot_offset = c.size * 0.5
	c.scale = Vector2(from, from)
	c.modulate.a = 0.0
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "scale", Vector2.ONE, 0.42).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(c, "modulate:a", 1.0, 0.18).set_delay(delay)
