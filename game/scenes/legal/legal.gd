## Legal screen: Terms of Use / Privacy Policy.
## Android with the CubieWebView plugin: the themed HTML opens in a native full-screen web view over a
## themed backdrop; when it closes we return to params["back"].
## Everywhere else: the same HTML is converted to BBCode and shown in candy cards inside the app.
extends Control

const DOCS := {
	"terms": ["Terms of Use", "res://assets/legal/terms.html"],
	"privacy": ["Privacy Policy", "res://assets/legal/privacy.html"],
}
const DEFAULT_BACK := "res://scenes/settings/settings.tscn"
const H_FONT := "res://assets/fonts/LilitaOne-Regular.ttf"
const CARD_MARK := "\u001e"     # converter output: start a new candy card
const PLAIN_MARK := "\u001f"    # converter output: start a plain (non-card) block

const BODY_PX := 38
const INK_TEXT := "2e2068"
const H_STYLE := {"h1": [64, "ff4fae"], "h2": [56, "6b3fe0"], "h3": [46, "2f8bff"]}
const ENTITIES := {
	"amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "copy": "©", "reg": "®",
	"trade": "™", "ldquo": "“", "rdquo": "”", "lsquo": "‘", "rsquo": "’", "mdash": "—", "ndash": "–",
	"hellip": "…", "bull": "•", "middot": "·", "rarr": "→", "larr": "←", "times": "×", "deg": "°",
	"laquo": "«", "raquo": "»", "euro": "€", "pound": "£", "eacute": "é", "egrave": "è", "uuml": "ü",
	"ouml": "ö", "auml": "ä", "szlig": "ß", "check": "✓",
}
## Elements whose whole content is dropped.
const SKIP_TAGS := ["head", "style", "script", "svg", "button", "header", "nav", "noscript", "template", "title", "form", "iframe"]
const VOID_TAGS := ["br", "hr", "img", "meta", "link", "input", "source", "wbr", "area", "col", "embed", "param", "track"]

var _doc := "terms"
var _back := DEFAULT_BACK
var _leaving := false
var _webview := false
var _closed_cb: Callable


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_doc = str(Router.params.get("doc", "terms"))
	if not DOCS.has(_doc):
		_doc = "terms"
	_back = str(Router.params.get("back", DEFAULT_BACK))
	if _back == "" or not ResourceLoader.exists(_back):
		_back = DEFAULT_BACK
	add_child(UIK.screen_background(1))
	if CubieWebViewBridge.is_available():
		_open_native()
	else:
		_build_fallback()


func _exit_tree() -> void:
	if _webview and _closed_cb.is_valid():
		CubieWebViewBridge.disconnect_closed(_closed_cb)


# ---------------------------------------------------------------- native web view (Android)

func _open_native() -> void:
	_build_backdrop()
	_closed_cb = _on_webview_closed
	CubieWebViewBridge.connect_closed(_closed_cb)
	_webview = true
	# give the backdrop one frame to appear so there is no black flash behind the overlay
	await get_tree().process_frame
	await get_tree().process_frame
	if not CubieWebViewBridge.open_file(DOCS[_doc][1]):
		CubieWebViewBridge.disconnect_closed(_closed_cb)
		_webview = false
		for c in get_children():
			c.queue_free()
		add_child(UIK.screen_background(1))
		_build_fallback()


## Themed screen behind the native overlay (seen while it opens and closes).
func _build_backdrop() -> void:
	var center := UIK.vbox(40, BoxContainer.ALIGNMENT_CENTER)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	center.add_child(UIK.label(DOCS[_doc][0], 92, UIK.GOLD))
	var spin_holder := Control.new()
	spin_holder.custom_minimum_size = Vector2(260, 260)
	spin_holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	spin_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(spin_holder)
	var ring := TextureRect.new()
	ring.texture = load("res://assets/textures/ring.png")
	ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ring.size = Vector2(260, 260)
	ring.pivot_offset = Vector2(130, 130)
	ring.modulate = Color(1.0, 0.85, 0.4, 0.5)
	spin_holder.add_child(ring)
	var cubie := CubieSprite.new()
	cubie.cells = [Vector2i(0, 0)]
	cubie.color_idx = 5
	cubie.face_mode = 1
	cubie.size = Vector2(170, 170)
	cubie.position = Vector2(45, 45)
	cubie.pivot_offset = Vector2(85, 85)
	spin_holder.add_child(cubie)
	var spin := cubie.create_tween().set_loops()
	spin.tween_property(cubie, "rotation", PI * 0.5, 0.32).from(0.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	spin.tween_interval(0.18)
	var pulse := ring.create_tween().set_loops()
	pulse.tween_property(ring, "scale", Vector2(1.12, 1.12), 0.5).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(ring, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	var hint := Label.new()
	hint.text = "Opening..."
	hint.label_settings = _ls(42, Color(1, 1, 1, 0.85), 500)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center.add_child(hint)


func _on_webview_closed(..._args: Array) -> void:
	# The plugin may emit from another thread: hop back onto the main loop before navigating.
	_go_back.call_deferred()


# ---------------------------------------------------------------- in-app fallback

func _build_fallback() -> void:
	var ins := UIK.safe_insets(get_viewport())
	var m := UIK.margin(32, int(ins.x) + 30, 32, 0)
	m.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(m)
	var col := UIK.vbox(24)
	m.add_child(col)

	var head := UIK.hbox(16)
	var back := UIK.icon_button("back", "pink", 120)
	back.sound = "ui_back"
	back.pressed.connect(_go_back)
	head.add_child(back)
	var title := UIK.label(DOCS[_doc][0], 84, Color.WHITE)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var ic := UIK.icon("document" if _doc == "terms" else "shield", 104)
	ic.custom_minimum_size = Vector2(120, 120)
	head.add_child(ic)
	col.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	col.add_child(scroll)
	var inner := UIK.margin(8, 16, 8, int(ins.y) + 70)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	var list := UIK.vbox(34)
	inner.add_child(list)

	var html := FileAccess.get_file_as_string(DOCS[_doc][1])
	var chunks := html_to_bbcode(html) if html != "" else []
	if chunks.is_empty():
		chunks = [CARD_MARK + "[font=%s][font_size=56][color=#6b3fe0]%s[/color][/font_size][/font]\nThis page could not be loaded. Please try again later." % [H_FONT, DOCS[_doc][0]]]
	var anim: Array[Control] = [head]
	for chunk in chunks:
		var is_card: bool = chunk.begins_with(CARD_MARK)
		var text: String = chunk.substr(1).strip_edges()
		if text == "":
			continue
		var rtl := _rich(text, is_card)
		if is_card:
			var card := UIK.box("card", 44, 0)
			card.pad = Vector4(44, 34, 44, 20)
			card.add_child(rtl)
			list.add_child(card)
			anim.append(card)
		else:
			list.add_child(rtl)
			anim.append(rtl)
	var ok := UIK.button("Got it!", "green", Vector2(560, 150), "check", 58)
	ok.pressed.connect(_go_back)
	list.add_child(ok)
	anim.append(ok)
	# Footer line (copyright) goes after the button if the doc ended with a plain block.
	if list.get_child_count() > 2 and not (list.get_child(list.get_child_count() - 2) is UIBox):
		list.move_child(ok, list.get_child_count() - 2)
	await get_tree().process_frame
	var i := 0
	for c in anim:
		if i > 6:
			break   # only the cards on screen need an entrance
		UIK.pop_in(c, 0.03 + i * 0.07, 0.85)
		i += 1


func _rich(bb: String, in_card: bool) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	r.selection_enabled = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var regular := _font(450)
	var bold := _font(650)
	r.add_theme_font_override("normal_font", regular)
	r.add_theme_font_override("bold_font", bold)
	r.add_theme_font_override("italics_font", _font(450, true))
	r.add_theme_font_override("bold_italics_font", _font(650, true))
	for k in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"]:
		r.add_theme_font_size_override(k, BODY_PX if in_card else 34)
	r.add_theme_color_override("default_color", Color(INK_TEXT) if in_card else Color(1, 1, 1, 0.85))
	r.add_theme_constant_override("line_separation", 6)
	r.add_theme_constant_override("paragraph_separation", 18)
	if not in_card:   # highlight marks as gold text on the dark background
		bb = "[center]%s[/center]" % bb.replace("[bgcolor=#ffe98acc]", "[color=#ffd23a]").replace("[/bgcolor]", "[/color]")
	r.text = bb
	return r


static func _font(weight: int, slant: bool = false) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = UIK.BODY_FONT
	fv.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	if slant:
		fv.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.2, 1), Vector2.ZERO)
	return fv


static func _ls(px: int, color: Color, weight: int) -> LabelSettings:
	var s := LabelSettings.new()
	s.font = _font(weight)
	s.font_size = px
	s.font_color = color
	return s


# ---------------------------------------------------------------- HTML -> BBCode

## Converts a (simple, well-formed) HTML document to RichTextLabel BBCode.
## Handles h1-h3, p, div, ul/ol/li, strong/b, em/i, a (text only), mark, time, br; drops head/style/script/svg/
## buttons/aria-hidden decoration and any unknown tags (keeping their text); decodes common entities.
## Returns chunks: each starts with CARD_MARK (a <section> / .card) or PLAIN_MARK (anything else).
static func html_to_bbcode(html: String) -> Array:
	var re_rm := RegEx.create_from_string("(?is)<!--.*?-->|<(script|style|head|template|noscript)\\b[^>]*>.*?</\\1\\s*>")
	html = re_rm.sub(html, "", true)
	var body_at := html.findn("<body")
	if body_at >= 0:
		html = html.substr(body_at)
	var re_tag := RegEx.create_from_string("<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:\"[^\"]*\"|'[^']*'|[^'\">])*)>")
	var re_ws := RegEx.create_from_string("\\s+")
	var out: Array[String] = [PLAIN_MARK]
	var lists: Array = []          # stack of {"ol": bool}
	var skip_tag := ""
	var skip_depth := 0
	var closers: Array = []       # stack of [tag, closing bbcode]
	var pos := 0
	for m in re_tag.search_all(html):
		# ---- text before this tag
		if skip_depth == 0:
			var raw := html.substr(pos, m.get_start() - pos)
			_emit_text(out, raw, re_ws)
		pos = m.get_end()
		var closing := m.get_string(1) == "/"
		var tag := m.get_string(2).to_lower()
		var attrs := m.get_string(3)
		var self_closing := attrs.strip_edges().ends_with("/")
		# ---- skipping a dropped subtree
		if skip_depth > 0:
			if tag == skip_tag and not self_closing and not VOID_TAGS.has(tag):
				skip_depth += -1 if closing else 1
			continue
		if not closing and not self_closing and not VOID_TAGS.has(tag):
			if SKIP_TAGS.has(tag) or attrs.contains("aria-hidden=\"true\""):
				skip_tag = tag
				skip_depth = 1
				continue
		var cls := _attr(attrs, "class")
		if closing:
			_close(out, closers, lists, tag)
			continue
		match tag:
			"br":
				out.append("\n")
			"hr":
				_block(out)
			"section", "article", "main", "div", "footer", "aside":
				if tag == "section" or (" %s " % cls).contains(" card "):
					out.append(CARD_MARK)
				elif tag == "footer" or (" %s " % cls).contains(" footer "):
					out.append(PLAIN_MARK)
				else:
					_block(out)
				closers.append([tag, ""])
			"p", "blockquote":
				_block(out)
				if cls.contains("eyebrow"):
					out.append("[color=#ff4fae][b]")
					closers.append([tag, "[/b][/color]\n"])
				else:
					closers.append([tag, "\n"])
			"h1", "h2", "h3", "h4", "h5", "h6":
				_block(out)
				var st: Array = H_STYLE.get(tag, H_STYLE["h3"])
				out.append("[font=%s][font_size=%d][color=#%s]" % [H_FONT, st[0], st[1]])
				closers.append([tag, "[/color][/font_size][/font]\n"])
			"ul", "ol":
				_block(out)
				var ol := tag == "ol"
				out.append("[ol type=1]" if ol else "[ul]")
				lists.append(ol)
				closers.append([tag, "[/ol]\n" if ol else "[/ul]\n"])
			"li":
				var last := out.back() as String
				if not (last.ends_with("\n") or last.ends_with("[ul]") or last.begins_with("[ol")):
					out.append("\n")
				closers.append([tag, ""])
			"strong", "b":
				out.append("[b]")
				closers.append([tag, "[/b]"])
			"em", "i", "cite", "dfn":
				out.append("[i]")
				closers.append([tag, "[/i]"])
			"u", "ins":
				out.append("[u]")
				closers.append([tag, "[/u]"])
			"a":
				out.append("[color=#2f8bff][u]")
				closers.append([tag, "[/u][/color]"])
			"mark":
				out.append("[bgcolor=#ffe98acc]")
				closers.append([tag, "[/bgcolor]"])
			"time":
				out.append("[b]")
				closers.append([tag, "[/b]  –  "])
			"span":
				if cls.contains("chip"):
					out.append("[color=#7a4dff][b]")
					closers.append([tag, "[/b][/color]"])
				else:
					closers.append([tag, ""])
			_:
				closers.append([tag, ""])
	if skip_depth == 0:
		_emit_text(out, html.substr(pos), re_ws)
	# split into chunks on the markers
	var joined := "".join(out)
	var chunks: Array = []
	var cur := ""
	for ch in joined:
		if ch == CARD_MARK or ch == PLAIN_MARK:
			if cur.length() > 1:
				chunks.append(cur)
			cur = ch
		else:
			cur += ch
	if cur.length() > 1:
		chunks.append(cur)
	# tidy: trim blank lines inside each chunk
	var re_nl := RegEx.create_from_string("\\n{2,}")
	for i in chunks.size():
		var c: String = chunks[i]
		chunks[i] = c.substr(0, 1) + re_nl.sub(c.substr(1), "\n", true).strip_edges()
	return chunks


static func _emit_text(out: Array[String], raw: String, re_ws: RegEx) -> void:
	if raw == "":
		return
	var t := re_ws.sub(raw, " ", true)
	var last := out.back() as String
	var at_start := last.ends_with("\n") or last == CARD_MARK or last == PLAIN_MARK or last.ends_with("[ul]") \
		or last.begins_with("[ol")
	if t.strip_edges() == "":
		if not at_start and last != " ":
			out.append(" ")   # whitespace between inline tags
		return
	t = _decode(t)
	if at_start or last == " ":
		t = t.lstrip(" ")
	# escape BBCode brackets in document text
	t = t.replace("[", "\u0001").replace("]", "\u0002").replace("\u0001", "[lb]").replace("\u0002", "[rb]")
	out.append(t)


static func _decode(s: String) -> String:
	if not s.contains("&"):
		return s
	var re := RegEx.create_from_string("&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z][a-zA-Z0-9]*);")
	var res := ""
	var pos := 0
	for m in re.search_all(s):
		res += s.substr(pos, m.get_start() - pos)
		var e := m.get_string(1)
		var rep := m.get_string(0)
		if e.begins_with("#x") or e.begins_with("#X"):
			rep = String.chr(e.substr(2).hex_to_int())
		elif e.begins_with("#"):
			rep = String.chr(e.substr(1).to_int())
		elif ENTITIES.has(e):
			rep = ENTITIES[e]
		elif ENTITIES.has(e.to_lower()):
			rep = ENTITIES[e.to_lower()]
		# glyphs the game font lacks
		if rep == "→" and not UIK.BODY_FONT.has_char(0x2192):
			rep = "›"
		elif rep == "←" and not UIK.BODY_FONT.has_char(0x2190):
			rep = "‹"
		elif rep == "✓" and not UIK.BODY_FONT.has_char(0x2713):
			rep = "•"
		res += rep
		pos = m.get_end()
	return res + s.substr(pos)


static func _attr(attrs: String, attr_name: String) -> String:
	var re := RegEx.create_from_string("(?i)\\b" + attr_name + "\\s*=\\s*(\"([^\"]*)\"|'([^']*)'|([^\\s>]+))")
	var m := re.search(attrs)
	if m == null:
		return ""
	for g in [2, 3, 4]:
		if m.get_string(g) != "":
			return m.get_string(g)
	return ""


static func _block(out: Array[String]) -> void:
	var last := out.back() as String
	if last == CARD_MARK or last == PLAIN_MARK or last.ends_with("\n"):
		return
	if last == " ":
		out.pop_back()
		_block(out)
		return
	out.append("\n")


static func _close(out: Array[String], closers: Array, lists: Array, tag: String) -> void:
	# pop to the matching open tag (tolerates unclosed inline tags)
	for k in range(closers.size() - 1, -1, -1):
		if closers[k][0] == tag:
			while closers.size() > k:
				var c: Array = closers.pop_back()
				if c[0] == "ul" or c[0] == "ol":
					lists.pop_back()
				if c[1] == "":
					continue
				if out.back() == " " and (c[1] as String).begins_with("[/"):
					out.pop_back()
					out.append(c[1])
					out.append(" ")
				else:
					out.append(c[1])
			return


# ---------------------------------------------------------------- navigation

func _go_back() -> void:
	if _leaving:
		return
	_leaving = true
	Router.goto(_back)


func on_back() -> bool:
	if _webview and CubieWebViewBridge.is_open():
		CubieWebViewBridge.close()   # plugin emits webview_closed -> we navigate then
		return true
	_go_back()
	return true
