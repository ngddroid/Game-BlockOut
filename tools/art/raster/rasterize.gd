extends SceneTree
## Cubie Gates art rasterizer (Godot 4.7, headless, no project needed).
##
## Re-run from BlockOut/tools/art/raster:
##   <Godot> --headless --script rasterize.gd
## Optional user args after "--" pick what to build (default: all):
##   icons   UI icon contact sheets (tools/art/contact_sheet.png + preview/)
##   app     app icon PNGs in game/assets/icon/ + preview/app_icon_preview.png
##   fx      particle / FX PNGs in game/assets/textures/
## Example: <Godot> --headless --script rasterize.gd -- app fx
## Dev helper: -- zoom coin star ...   renders those UI icons at 256 px to preview/zoom.png
##
## Sources:  game/assets/svg/*.svg (UI icons, 256 viewBox)
##           tools/art/icon_*.svg (app icon), tools/art/fx/*.svg (FX, 128 viewBox)

const UI_ICONS: Array[String] = [
	"coin", "star", "star_empty", "gear", "home", "shop", "palette", "map",
	"gift", "trophy", "lock", "unlock", "play", "pause", "restart", "back",
	"close", "check", "plus", "hint", "freeze", "hammer", "magnet", "chest",
	"chest_open", "calendar", "spin", "sound_on", "sound_off", "music_on", "music_off", "vibrate",
	"eye", "info", "shield", "document", "ad", "timer", "crown", "fire",
	"key", "ice", "bomb", "paint", "profile", "achievement", "cubie",
]
const FX: Array[String] = ["soft_circle", "sparkle", "star_particle", "confetti", "ring", "swirl"]

const SHEET_BG := Color("#2A1660")
const SHEET_BG_LIGHT := Color("#EDE7FF")

var base_dir := "" # BlockOut/
var art := ""      # BlockOut/tools/art
var svg_dir := ""  # BlockOut/game/assets/svg
var icon_dir := "" # BlockOut/game/assets/icon
var tex_dir := ""  # BlockOut/game/assets/textures
var preview_dir := ""
var failures := 0


func _init() -> void:
	var script_path := ProjectSettings.globalize_path(get_script().resource_path)
	art = script_path.get_base_dir().get_base_dir()
	base_dir = art.get_base_dir().get_base_dir()
	svg_dir = base_dir.path_join("game/assets/svg")
	icon_dir = base_dir.path_join("game/assets/icon")
	tex_dir = base_dir.path_join("game/assets/textures")
	preview_dir = art.path_join("preview")
	for d in [icon_dir, tex_dir, preview_dir]:
		DirAccess.make_dir_recursive_absolute(d)

	var want := OS.get_cmdline_user_args()
	if want.size() > 0 and want[0] == "zoom":
		# Dev helper: -- zoom coin star ...  renders those UI icons at 256 px to preview/zoom.png
		build_zoom(want.slice(1))
		quit(0)
		return
	var all := want.is_empty()
	print("art dir: ", art)
	if all or want.has("icons"):
		build_icon_sheets()
	if all or want.has("app"):
		build_app_icon()
	if all or want.has("fx"):
		build_fx()
	print("done, failures: ", failures)
	quit(1 if failures > 0 else 0)


# ---------------------------------------------------------------- helpers

func render(svg_path: String, scale: float) -> Image:
	var text := FileAccess.get_file_as_string(svg_path)
	var img := Image.new()
	if text.is_empty():
		push_error("missing or empty svg: " + svg_path)
		failures += 1
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
		return img
	var err := img.load_svg_from_string(text, scale)
	if err != OK:
		push_error("svg load failed (%d): %s" % [err, svg_path])
		failures += 1
		img = Image.create(8, 8, false, Image.FORMAT_RGBA8)
		return img
	if img.get_format() != Image.FORMAT_RGBA8:
		img.convert(Image.FORMAT_RGBA8)
	return img


func save(img: Image, path: String) -> void:
	var err := img.save_png(path)
	if err != OK:
		push_error("save failed: " + path)
		failures += 1
	else:
		print("  wrote ", path.replace(base_dir + "/", ""), "  ", img.get_size())


func canvas(w: int, h: int, bg: Color) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(bg)
	return img


## Paste src onto dst with alpha blending.
func paste(dst: Image, src: Image, at: Vector2i) -> void:
	dst.blend_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), at)


## Multiply alpha by an anti-aliased mask. shape: "circle" or "squircle" (rounded square, radius as a fraction of size).
func apply_mask(img: Image, shape: String, radius_frac := 0.22) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var cx := (w - 1) * 0.5
	var cy := (h - 1) * 0.5
	var half := w * 0.5
	var rr := w * radius_frac
	for y in h:
		for x in w:
			var d := 0.0
			if shape == "circle":
				d = Vector2(x - cx, y - cy).length() - half
			else:
				var qx := absf(x - cx) - (half - rr)
				var qy := absf(y - cy) - (half - rr)
				d = Vector2(maxf(qx, 0.0), maxf(qy, 0.0)).length() + minf(maxf(qx, qy), 0.0) - rr
			var k := clampf(0.5 - d, 0.0, 1.0)
			if k < 1.0:
				var c := img.get_pixel(x, y)
				c.a *= k
				img.set_pixel(x, y, c)


func scaled(img: Image, px: int) -> Image:
	var copy := img.duplicate() as Image
	copy.resize(px, px, Image.INTERPOLATE_LANCZOS)
	return copy


## Replace colour with `tint`, keep alpha (how Android themes the monochrome layer).
func tinted(img: Image, tint: Color) -> Image:
	var out := img.duplicate() as Image
	for y in out.get_height():
		for x in out.get_width():
			var a := out.get_pixel(x, y).a
			out.set_pixel(x, y, Color(tint.r, tint.g, tint.b, a))
	return out


# ---------------------------------------------------------------- UI icons

func build_icon_sheets() -> void:
	print("UI icon sheets")
	var cols := 8
	var rows := int(ceil(UI_ICONS.size() / float(cols)))
	# Main contact sheet: 128 px icons on dark purple.
	var cell := 152
	var pad := 24
	var sheet := canvas(cols * cell + pad * 2, rows * cell + pad * 2, SHEET_BG)
	# Small sheet: 64 / 40 / 28 px on dark and light rows, to check legibility.
	var sizes := [64, 40, 28]
	var small_cell := 76
	var band_h := small_cell * sizes.size()
	var small := canvas(cols * small_cell * 2 + pad * 3, rows * band_h + pad * 2, SHEET_BG)
	var light_x := pad * 2 + cols * small_cell
	small.fill_rect(Rect2i(light_x - pad / 2, 0, small.get_width() - light_x + pad / 2, small.get_height()), SHEET_BG_LIGHT)

	for i in UI_ICONS.size():
		var name: String = UI_ICONS[i]
		var path := svg_dir.path_join(name + ".svg")
		var col := i % cols
		var row := i / cols
		var big := render(path, 128.0 / 256.0)
		paste(sheet, big, Vector2i(pad + col * cell + (cell - 128) / 2, pad + row * cell + (cell - 128) / 2))
		for s in sizes.size():
			var px: int = sizes[s]
			var ic := render(path, px / 256.0)
			var y := pad + row * band_h + s * small_cell + (small_cell - px) / 2
			paste(small, ic, Vector2i(pad + col * small_cell + (small_cell - px) / 2, y))
			paste(small, ic, Vector2i(light_x + col * small_cell + (small_cell - px) / 2, y))
	save(sheet, art.path_join("contact_sheet.png"))
	save(small, preview_dir.path_join("contact_sheet_small.png"))


func build_zoom(names: PackedStringArray) -> void:
	var cols := mini(names.size(), 4)
	var rows := int(ceil(names.size() / float(cols)))
	var img := canvas(cols * 272 + 16, rows * 272 + 16, Color("#8C7FC4"))
	for i in names.size():
		var ic := render(svg_dir.path_join(names[i] + ".svg"), 1.0)
		paste(img, ic, Vector2i(16 + (i % cols) * 272, 16 + (i / cols) * 272))
	save(img, preview_dir.path_join("zoom.png"))


# ---------------------------------------------------------------- app icon

func build_app_icon() -> void:
	print("App icon")
	var full_svg := art.path_join("icon_full.svg")
	var fg_svg := art.path_join("icon_foreground.svg")
	var bg_svg := art.path_join("icon_background.svg")
	var mono_svg := art.path_join("icon_monochrome.svg")

	var full := render(full_svg, 1.0)
	save(full, icon_dir.path_join("icon_512.png"))
	var full192 := render(full_svg, 192.0 / 512.0)
	save(full192, icon_dir.path_join("icon_192.png"))
	var fg := render(fg_svg, 1.0)
	save(fg, icon_dir.path_join("adaptive_fg_432.png"))
	var bg := render(bg_svg, 1.0)
	save(bg, icon_dir.path_join("adaptive_bg_432.png"))
	var mono := render(mono_svg, 1.0)
	save(mono, icon_dir.path_join("monochrome_432.png"))

	# Preview: Play-style rounded icon, adaptive circle + squircle masks, themed mono, small sizes.
	var comp := bg.duplicate() as Image
	paste(comp, fg, Vector2i.ZERO)
	var visible := comp.get_region(Rect2i(72, 72, 288, 288))  # launchers show the central 72 of 108 dp
	var circ := visible.duplicate() as Image
	apply_mask(circ, "circle")
	var squ := visible.duplicate() as Image
	apply_mask(squ, "squircle", 0.3)
	var play := full.duplicate() as Image
	apply_mask(play, "squircle", 0.2)
	var mono_vis := mono.get_region(Rect2i(72, 72, 288, 288))
	var themed := canvas(288, 288, Color("#D7E2FF"))
	paste(themed, tinted(mono_vis, Color("#1F3A7A")), Vector2i.ZERO)
	apply_mask(themed, "circle")

	var pv := canvas(1480, 760, Color("#5B6170"))
	# light backdrop on top, dark launcher-like backdrop below
	pv.fill_rect(Rect2i(0, 360, 1480, 400), Color("#20242E"))
	paste(pv, scaled(play, 320), Vector2i(20, 20))
	paste(pv, circ, Vector2i(360, 36))
	paste(pv, squ, Vector2i(668, 36))
	paste(pv, themed, Vector2i(976, 36))
	# raw layers for inspection
	paste(pv, scaled(fg, 160), Vector2i(1290, 16))
	paste(pv, scaled(bg, 160), Vector2i(1290, 190))
	# small launcher sizes: circle mask row, Play-rounded row
	var xs := 20
	for px in [144, 96, 72, 48, 36]:
		paste(pv, scaled(circ, px), Vector2i(xs, 380))
		paste(pv, scaled(play, px), Vector2i(xs, 560))
		xs += px + 28
	paste(pv, scaled(themed, 96), Vector2i(xs + 20, 380))
	paste(pv, scaled(themed, 48), Vector2i(xs + 140, 380))
	paste(pv, scaled(squ, 96), Vector2i(xs + 20, 560))
	var mono_dark := canvas(288, 288, Color(0, 0, 0, 0))
	paste(mono_dark, mono_vis, Vector2i.ZERO)
	paste(pv, scaled(mono_dark, 160), Vector2i(xs + 220, 380))
	save(pv, preview_dir.path_join("app_icon_preview.png"))


# ---------------------------------------------------------------- FX

func build_fx() -> void:
	print("FX textures")
	var strip := canvas(FX.size() * 144 + 16, 160, Color("#2A1660"))
	for i in FX.size():
		var name: String = FX[i]
		var img := render(art.path_join("fx/" + name + ".svg"), 1.0)
		save(img, tex_dir.path_join(name + ".png"))
		paste(strip, img, Vector2i(16 + i * 144, 16))
		# sanity: semi-transparent pixels must stay white-ish (not premultiplied dark)
		var c := img.get_pixel(64, 64)
		print("    centre pixel ", name, ": ", c)
	save(strip, preview_dir.path_join("fx_strip.png"))
