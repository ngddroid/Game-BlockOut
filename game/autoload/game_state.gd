## Persistent player data (autoload "Save"). Atomic JSON save with a tamper checksum.
extends Node

signal coins_changed(value: int)
signal progress_changed
signal settings_changed
signal inventory_changed

const SAVE_PATH := "user://save.json"
const SALT := "cubie-gates-2026"

var d: Dictionary = {}
var _dirty := false
var _save_timer := 0.0


func _ready() -> void:
	load_game()
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if _dirty:
		_save_timer -= delta
		if _save_timer <= 0.0:
			save_now()
	d["stats"]["playtime"] = float(d["stats"].get("playtime", 0.0)) + delta


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if not d.is_empty():
			save_now()


func defaults() -> Dictionary:
	return {
		"v": 1,
		"coins": AppConfig.START_COINS,
		"unlocked": 1,
		"stars": {},
		"best_time": {},
		"boosters": {"hint": 0, "freeze": 0, "hammer": 0, "magnet": 0},
		"owned": {"cubie_jelly": true, "tray_royal": true, "bg_world": true},
		"equip": {"cubie": "cubie_jelly", "tray": "tray_royal", "bg": "bg_world"},
		"settings": {"music": true, "sfx": true, "haptics": true, "colorblind": false},
		"onboarded": false,
		"profile": {"name": "Player", "avatar": 5},
		"daily": {"last_login": "", "login_day": 0, "claimed_today": false, "last_spin": "", "done": {}, "streak": 0},
		"stats": {"wins": 0, "plays": 0, "best_combo": 0, "exits": 0, "boosters_used": 0, "playtime": 0.0,
			"perfect": 0, "coins_earned": 0, "fails": 0, "daily_wins": 0, "spins": 0, "themes": 0},
		"ach": {},
		"chest_progress": 0,
		"chests_opened": 0,
		"milestones": {},
		"seen": {},
	}


func load_game() -> void:
	d = defaults()
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var txt := FileAccess.get_file_as_string(SAVE_PATH)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY or not parsed.has("body") or not parsed.has("sum"):
		push_warning("Save file unreadable; starting fresh")
		return
	var body := str(parsed["body"])
	if (body + SALT).sha256_text() != str(parsed["sum"]):
		push_warning("Save checksum mismatch; keeping data but flagging")
		d["tampered"] = true
	var data = JSON.parse_string(body)
	if typeof(data) == TYPE_DICTIONARY:
		_merge(d, data)


func _merge(dst: Dictionary, src: Dictionary) -> void:
	for k in src.keys():
		if dst.has(k) and typeof(dst[k]) == TYPE_DICTIONARY and typeof(src[k]) == TYPE_DICTIONARY:
			_merge(dst[k], src[k])
		else:
			dst[k] = src[k]


func mark_dirty() -> void:
	_dirty = true
	_save_timer = 0.6


func save_now() -> void:
	_dirty = false
	var body := JSON.stringify(d, "", true)
	var wrapper := {"body": body, "sum": (body + SALT).sha256_text()}
	var tmp := SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_error("Cannot write save")
		return
	f.store_string(JSON.stringify(wrapper))
	f.close()
	var abs_tmp := ProjectSettings.globalize_path(tmp)
	var abs_dst := ProjectSettings.globalize_path(SAVE_PATH)
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(abs_dst)
	DirAccess.rename_absolute(abs_tmp, abs_dst)


func reset_progress() -> void:
	var keep_settings: Dictionary = d["settings"].duplicate(true)
	d = defaults()
	d["settings"] = keep_settings
	d["onboarded"] = true
	save_now()
	coins_changed.emit(coins())
	progress_changed.emit()
	inventory_changed.emit()


# ---------------------------------------------------------------- coins

func coins() -> int:
	return int(d["coins"])


func add_coins(n: int, earned := true) -> void:
	d["coins"] = coins() + n
	if earned and n > 0:
		d["stats"]["coins_earned"] = int(d["stats"]["coins_earned"]) + n
	mark_dirty()
	coins_changed.emit(coins())


func spend(n: int) -> bool:
	if coins() < n:
		return false
	d["coins"] = coins() - n
	mark_dirty()
	coins_changed.emit(coins())
	return true


# ---------------------------------------------------------------- progress

func unlocked() -> int:
	return int(d["unlocked"])


func is_unlocked(n: int) -> bool:
	return n <= unlocked() or bool(d["seen"].get("unlock_%d" % n, false))


func unlock_single(n: int) -> void:
	d["seen"]["unlock_%d" % n] = true
	mark_dirty()
	progress_changed.emit()


func stars_for(n: int) -> int:
	return int(d["stars"].get(str(n), 0))


func total_stars() -> int:
	var t := 0
	for v in d["stars"].values():
		t += int(v)
	return t


## Returns {"first": bool, "new_stars": int}
func record_win(n: int, stars: int, time_used: float) -> Dictionary:
	var key := str(n)
	var prev := stars_for(n)
	var first := prev == 0
	if stars > prev:
		d["stars"][key] = stars
		d["chest_progress"] = int(d["chest_progress"]) + (stars - prev)
	var bt := float(d["best_time"].get(key, 99999.0))
	if time_used < bt:
		d["best_time"][key] = snappedf(time_used, 0.1)
	if n == unlocked() and n < AppConfig.MAX_LEVEL:
		# advance the progression frontier, skipping levels already beaten via an ad unlock
		var u := n + 1
		while u < AppConfig.MAX_LEVEL and stars_for(u) > 0:
			u += 1
		d["unlocked"] = u
	elif n > unlocked() and n < AppConfig.MAX_LEVEL:
		# an individually (ad-)unlocked level: open just the next one, never skip the gap
		d["seen"]["unlock_%d" % (n + 1)] = true
	d["stats"]["wins"] = int(d["stats"]["wins"]) + 1
	if stars == 3:
		d["stats"]["perfect"] = int(d["stats"]["perfect"]) + 1
	mark_dirty()
	progress_changed.emit()
	return {"first": first, "new_stars": max(0, stars - prev)}


func stat_add(key: String, n: float = 1) -> void:
	d["stats"][key] = d["stats"].get(key, 0) + n
	mark_dirty()


func stat_max(key: String, v: float) -> void:
	d["stats"][key] = max(float(d["stats"].get(key, 0)), v)
	mark_dirty()


# ---------------------------------------------------------------- boosters & themes

func booster_count(b: String) -> int:
	return int(d["boosters"].get(b, 0))


func add_booster(b: String, n: int) -> void:
	d["boosters"][b] = booster_count(b) + n
	mark_dirty()
	inventory_changed.emit()


func use_booster(b: String) -> bool:
	if booster_count(b) <= 0:
		return false
	d["boosters"][b] = booster_count(b) - 1
	d["stats"]["boosters_used"] = int(d["stats"]["boosters_used"]) + 1
	mark_dirty()
	inventory_changed.emit()
	return true


func owns(id: String) -> bool:
	return bool(d["owned"].get(id, false))


func give_item(id: String) -> void:
	d["owned"][id] = true
	d["stats"]["themes"] = d["owned"].size()
	mark_dirty()
	inventory_changed.emit()


func equipped(slot: String) -> String:
	return str(d["equip"].get(slot, ""))


func equip(slot: String, id: String) -> void:
	d["equip"][slot] = id
	mark_dirty()
	inventory_changed.emit()


# ---------------------------------------------------------------- settings

func setting(key: String) -> Variant:
	return d["settings"].get(key)


func set_setting(key: String, v: Variant) -> void:
	d["settings"][key] = v
	mark_dirty()
	settings_changed.emit()


func seen(key: String) -> bool:
	return bool(d["seen"].get(key, false))


func mark_seen(key: String) -> void:
	d["seen"][key] = true
	mark_dirty()


func today() -> String:
	var t := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [t["year"], t["month"], t["day"]]


func day_index() -> int:
	return int(Time.get_unix_time_from_system() / 86400.0)
