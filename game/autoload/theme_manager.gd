## Cosmetics (autoload "Skins"): Cubie colour palette, Cubie skins, tray skins and world backgrounds.
## Everything visual that the Store / Themes screens sell lives here, so the rest of the game only asks
## "how should colour 3 look right now?" and never hard-codes a style.
extends Node

signal changed

## Base gameplay colours (index = colour id in level data). Each: [base, light, dark, symbol]
const COLORS := [
	[Color("ff4d5e"), Color("ff8a95"), Color("c41f35"), "heart"],     # 0 cherry
	[Color("ff9a2e"), Color("ffc06b"), Color("d4620b"), "drop"],      # 1 tangerine
	[Color("ffd23a"), Color("fff08a"), Color("d99a00"), "star"],      # 2 lemon
	[Color("5fd44a"), Color("a2f07a"), Color("2c9a2a"), "leaf"],      # 3 lime
	[Color("22d3b8"), Color("7af2df"), Color("0c9483"), "wave"],      # 4 mint
	[Color("3d8bff"), Color("86b9ff"), Color("1c55c9"), "circle"],    # 5 sky
	[Color("9b5cff"), Color("c39cff"), Color("6430cc"), "diamond"],   # 6 grape
	[Color("ff5cc0"), Color("ff9edb"), Color("c22a8a"), "flower"],    # 7 bubblegum
	[Color("e8edf7"), Color("ffffff"), Color("9aa6c4"), "moon"],      # 8 cloud
	[Color("8a5a3c"), Color("c08a63"), Color("5a3520"), "square"],    # 9 cocoa
]

const COLOR_NAMES := ["Cherry", "Tangerine", "Lemon", "Lime", "Mint", "Sky", "Grape", "Bubblegum", "Cloud", "Cocoa"]

## Cubie skins: shader parameter sets + palette treatment.
const CUBIE_SKINS := {
	"cubie_jelly": {"name": "Jelly", "price": 0, "corner": 0.24, "fillet": 0.12, "bevel": 0.22, "outline_w": 0.055,
		"tone": "normal", "face": true, "desc": "Wobbly classic Cubies"},
	"cubie_candy": {"name": "Candy", "price": 900, "corner": 0.40, "fillet": 0.20, "bevel": 0.30, "outline_w": 0.05,
		"tone": "vivid", "face": true, "desc": "Extra round and shiny"},
	"cubie_pastel": {"name": "Marshmallow", "price": 1500, "corner": 0.44, "fillet": 0.24, "bevel": 0.34, "outline_w": 0.045,
		"tone": "pastel", "face": true, "desc": "Soft pastel puffs"},
	"cubie_block": {"name": "Pixel Pop", "price": 1200, "corner": 0.08, "fillet": 0.04, "bevel": 0.14, "outline_w": 0.07,
		"tone": "vivid", "face": true, "desc": "Crisp retro blocks"},
	"cubie_neon": {"name": "Neon Night", "price": 2500, "corner": 0.22, "fillet": 0.12, "bevel": 0.18, "outline_w": 0.09,
		"tone": "neon", "face": true, "desc": "Glowing edges in the dark"},
	"cubie_gem": {"name": "Gemstone", "price": 3500, "corner": 0.16, "fillet": 0.08, "bevel": 0.42, "outline_w": 0.05,
		"tone": "deep", "face": false, "desc": "Faceted jewels, no faces"},
}

## Tray skins: colours + procedural pattern id understood by tray.gdshader.
const TRAY_SKINS := {
	"tray_royal": {"name": "Royal", "price": 0, "pattern": 0, "amt": 0.0,
		"frame": [Color("9e73ff"), Color("6b45dc"), Color("3d228c")], "floor": [Color("2b1c61"), Color("33226e")], "groove": Color("1a0f40")},
	"tray_wood": {"name": "Treehouse", "price": 700, "pattern": 1, "amt": 0.55,
		"frame": [Color("e0a86a"), Color("b0763c"), Color("6e4420")], "floor": [Color("5a3a22"), Color("664428")], "groove": Color("3a2414")},
	"tray_frost": {"name": "Frost", "price": 1100, "pattern": 2, "amt": 0.6,
		"frame": [Color("c9f0ff"), Color("79c6f2"), Color("3a7fb8")], "floor": [Color("1d3d66"), Color("234773")], "groove": Color("0f2442")},
	"tray_neon": {"name": "Neon Grid", "price": 1800, "pattern": 3, "amt": 0.8,
		"frame": [Color("4af2ff"), Color("1fa6d6"), Color("0b4a73")], "floor": [Color("0d0b26"), Color("120f33")], "groove": Color("05040f")},
	"tray_candy": {"name": "Candy Box", "price": 1400, "pattern": 4, "amt": 0.45,
		"frame": [Color("ffb3e0"), Color("ff6fb8"), Color("c23a83")], "floor": [Color("5c1f4c"), Color("6a2558")], "groove": Color("3a0f30")},
	"tray_gold": {"name": "Golden Vault", "price": 3000, "pattern": 5, "amt": 0.7,
		"frame": [Color("ffe98a"), Color("f2b632"), Color("9a6510")], "floor": [Color("3b2a10"), Color("463216")], "groove": Color("24180a")},
}

## Worlds: one per 100-level chapter (cycled). "bg_world" follows the chapter, others are fixed backdrops.
const WORLDS := [
	{"name": "Twilight Toybox", "top": Color("2a145f"), "bottom": Color("7a2a8f"), "a": Color("ff6fc8"), "b": Color("59d8ff")},
	{"name": "Lagoon Lane", "top": Color("0b3a6b"), "bottom": Color("1a9aa8"), "a": Color("6ff7d8"), "b": Color("ffe26b")},
	{"name": "Sunset Sprinkles", "top": Color("5a1f5f"), "bottom": Color("f0753f"), "a": Color("ffd06b"), "b": Color("ff6f9a")},
	{"name": "Minty Meadow", "top": Color("10443a"), "bottom": Color("3aa35a"), "a": Color("c6ff7a"), "b": Color("7af2df")},
	{"name": "Bubblegum Bay", "top": Color("6b1f6a"), "bottom": Color("ff7ab8"), "a": Color("ffe0f2"), "b": Color("9be7ff")},
	{"name": "Starlight Space", "top": Color("060a2a"), "bottom": Color("26206a"), "a": Color("8a7aff"), "b": Color("4af2ff")},
	{"name": "Dune Delight", "top": Color("7a3a1a"), "bottom": Color("f2b45a"), "a": Color("fff0b0"), "b": Color("ff8a5a")},
	{"name": "Frosty Peaks", "top": Color("1a3a7a"), "bottom": Color("7ac8f2"), "a": Color("ffffff"), "b": Color("b0f0ff")},
	{"name": "Lava Lollies", "top": Color("2a0a1a"), "bottom": Color("b0283a"), "a": Color("ffb03a"), "b": Color("ff5a3a")},
	{"name": "Blossom Garden", "top": Color("4a1a5a"), "bottom": Color("e07ab0"), "a": Color("fff0f8"), "b": Color("b0ffda")},
]

const BACKGROUNDS := {
	"bg_world": {"name": "World Tour", "price": 0, "world": -1, "desc": "Changes with every chapter"},
	"bg_lagoon": {"name": "Lagoon", "price": 600, "world": 1, "desc": "Always the blue lagoon"},
	"bg_sunset": {"name": "Sunset", "price": 600, "world": 2, "desc": "Warm evening glow"},
	"bg_space": {"name": "Starlight", "price": 1200, "world": 5, "desc": "Deep space calm"},
	"bg_blossom": {"name": "Blossom", "price": 1200, "world": 9, "desc": "Petals and pastel skies"},
	"bg_lava": {"name": "Lava", "price": 2000, "world": 8, "desc": "Hot and dramatic"},
}


func _ready() -> void:
	Save.inventory_changed.connect(func(): changed.emit())


# ---------------------------------------------------------------- catalogue

func catalogue(kind: String) -> Array:
	var src: Dictionary = CUBIE_SKINS if kind == "cubie" else (TRAY_SKINS if kind == "tray" else BACKGROUNDS)
	var out := []
	for id in src.keys():
		var it: Dictionary = src[id].duplicate()
		it["id"] = id
		it["kind"] = kind
		out.append(it)
	return out


func item(id: String) -> Dictionary:
	for src in [CUBIE_SKINS, TRAY_SKINS, BACKGROUNDS]:
		if src.has(id):
			return src[id]
	return {}


func kind_of(id: String) -> String:
	if CUBIE_SKINS.has(id):
		return "cubie"
	if TRAY_SKINS.has(id):
		return "tray"
	return "bg"


# ---------------------------------------------------------------- cubies

func cubie_skin() -> Dictionary:
	return CUBIE_SKINS.get(Save.equipped("cubie"), CUBIE_SKINS["cubie_jelly"])


func palette(c: int, skin: Dictionary = {}) -> Array:
	if skin.is_empty():
		skin = cubie_skin()
	var e: Array = COLORS[clampi(c, 0, COLORS.size() - 1)]
	var base: Color = e[0]
	var light: Color = e[1]
	var dark: Color = e[2]
	match str(skin.get("tone", "normal")):
		"vivid":
			base = Color.from_hsv(base.h, minf(1.0, base.s * 1.12), base.v)
			light = light.lightened(0.05)
		"pastel":
			base = base.lerp(Color.WHITE, 0.32)
			light = light.lerp(Color.WHITE, 0.45)
			dark = dark.lerp(Color.WHITE, 0.22)
		"neon":
			light = base.lightened(0.25)
			base = base.darkened(0.45)
			dark = base.darkened(0.55)
		"deep":
			light = light.lerp(Color.WHITE, 0.25)
			dark = dark.darkened(0.25)
	return [base, light, dark]


func apply_cubie(mat: ShaderMaterial, c: int) -> void:
	var skin := cubie_skin()
	var p := palette(c, skin)
	mat.set_shader_parameter("base_color", p[0])
	mat.set_shader_parameter("light_color", p[1])
	mat.set_shader_parameter("dark_color", p[2])
	mat.set_shader_parameter("corner", skin["corner"])
	mat.set_shader_parameter("fillet", skin["fillet"])
	mat.set_shader_parameter("bevel", skin["bevel"])
	mat.set_shader_parameter("outline_w", skin["outline_w"])
	if skin.get("tone") == "neon":
		mat.set_shader_parameter("outline_color", (COLORS[clampi(c, 0, 9)][1] as Color).lightened(0.2))
	else:
		mat.set_shader_parameter("outline_color", Color("1b1240"))


func face_enabled() -> bool:
	return bool(cubie_skin().get("face", true))


func color_value(c: int) -> Color:
	return palette(c)[0]


func symbol(c: int) -> String:
	return COLORS[clampi(c, 0, COLORS.size() - 1)][3]


# ---------------------------------------------------------------- tray

func tray_skin() -> Dictionary:
	return TRAY_SKINS.get(Save.equipped("tray"), TRAY_SKINS["tray_royal"])


func apply_tray(mat: ShaderMaterial, skin: Dictionary = {}) -> void:
	if skin.is_empty():
		skin = tray_skin()
	mat.set_shader_parameter("frame_light", skin["frame"][0])
	mat.set_shader_parameter("frame_base", skin["frame"][1])
	mat.set_shader_parameter("frame_dark", skin["frame"][2])
	mat.set_shader_parameter("floor_a", skin["floor"][0])
	mat.set_shader_parameter("floor_b", skin["floor"][1])
	mat.set_shader_parameter("groove", skin["groove"])
	mat.set_shader_parameter("pattern", int(skin["pattern"]))
	mat.set_shader_parameter("pattern_amt", float(skin["amt"]))


# ---------------------------------------------------------------- worlds / backgrounds

func world_index(level: int) -> int:
	return int((maxi(level, 1) - 1) / 100) % WORLDS.size()


func world_for(level: int) -> Dictionary:
	var bg: Dictionary = BACKGROUNDS.get(Save.equipped("bg"), BACKGROUNDS["bg_world"])
	var wi := int(bg["world"])
	if wi < 0:
		wi = world_index(level)
	return WORLDS[wi]


func chapter_name(level: int) -> String:
	return WORLDS[world_index(level)]["name"]


func apply_background(mat: ShaderMaterial, level: int, world: Dictionary = {}) -> void:
	if world.is_empty():
		world = world_for(level)
	mat.set_shader_parameter("top_color", world["top"])
	mat.set_shader_parameter("bottom_color", world["bottom"])
	mat.set_shader_parameter("accent_a", world["a"])
	mat.set_shader_parameter("accent_b", world["b"])
