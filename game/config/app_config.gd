## Global game constants. Rename the game here (and in project.godot / export presets).
class_name AppConfig
extends RefCounted

const APP_NAME := "Cubie Gates"
const TAGLINE := "Color Escape"
const VERSION := "1.0.0"
const STUDIO := "NG Studio"
const MAX_LEVEL := 10000

const START_COINS := 200
const WIN_BASE := 10
const WIN_PER_STAR := 5
const REPLAY_REWARD := 5
const TIER_BONUS := [0, 10, 25]
const COMBO_COIN := 2          # coins per combo step above x1

const CONTINUE_SECONDS := 30
const CONTINUE_PRICE := [150, 250, 400]
const TUTORIAL_FREE_TIME := 60  # free extra time on levels 1-10

const BOOSTERS := ["hint", "freeze", "hammer", "magnet"]
const BOOSTER_UNLOCK := {"hint": 11, "freeze": 21, "hammer": 31, "magnet": 51}
const BOOSTER_PRICE := {"hint": 100, "freeze": 150, "hammer": 200, "magnet": 300}
const BOOSTER_FREE_ON_UNLOCK := 2
const FREEZE_SECONDS := 15.0

const STAR_CHEST_EVERY := 30
const MILESTONE_EVERY := 25
const DAILY_CHALLENGE_REWARD := 120
const AD_REWARD_COINS := 60

const LOGIN_REWARDS := [50, 75, 100, 150, 200, 250, 400]
const SPIN_PRIZES := [
	{"type": "coins", "amount": 25, "weight": 26},
	{"type": "coins", "amount": 50, "weight": 22},
	{"type": "hint", "amount": 1, "weight": 14},
	{"type": "coins", "amount": 100, "weight": 12},
	{"type": "freeze", "amount": 1, "weight": 10},
	{"type": "coins", "amount": 200, "weight": 7},
	{"type": "hammer", "amount": 1, "weight": 6},
	{"type": "coins", "amount": 500, "weight": 3},
]

const MECHANIC_INFO := {
	"wall": {"title": "Stone Walls", "text": "Stone blocks never move. Plan your path around them!", "icon": "lock"},
	"rail": {"title": "Rail Cubies", "text": "Striped Cubies slide only along their stripes: left-right or up-down.", "icon": "cubie"},
	"ice": {"title": "Frozen Cubies", "text": "Ice melts a little every time another Cubie escapes. Watch the number!", "icon": "ice"},
	"lock": {"title": "Lock & Key", "text": "Chained Cubies wait for their key. Free the Cubie carrying the key first!", "icon": "key"},
	"paint": {"title": "Paint Pads", "text": "Drop a Cubie on a paint splash and it changes to that colour!", "icon": "paint"},
	"shutter": {"title": "Shutter Portals", "text": "Shutters open after enough Cubies escape. The number shows how many.", "icon": "lock"},
	"bomb": {"title": "Fizz Bombs", "text": "This Cubie is fizzing! Get it out before its move counter reaches zero.", "icon": "bomb"},
}
