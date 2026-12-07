## Achievement definitions + state helpers (static). States live in Save.d["ach"][id]:
## missing/0 = in progress, 1 = completed (reward waiting), 2 = claimed.
## "stat" is a key of Save.d["stats"], or one of the custom sources: "level" (highest unlocked level),
## "stars" (total stars), "owned" (cosmetics owned), "chests" (star chests opened).
class_name Achievements
extends RefCounted

const LIST := [
	{"id": "first_win", "title": "First Escape", "desc": "Win your first level", "icon": "star", "stat": "wins", "target": 1, "reward": 50},
	{"id": "level_10", "title": "Warming Up", "desc": "Reach level 10", "icon": "map", "stat": "level", "target": 10, "reward": 100},
	{"id": "level_50", "title": "On a Roll", "desc": "Reach level 50", "icon": "map", "stat": "level", "target": 50, "reward": 200},
	{"id": "level_100", "title": "Century Club", "desc": "Reach level 100", "icon": "map", "stat": "level", "target": 100, "reward": 400},
	{"id": "level_500", "title": "Gate Explorer", "desc": "Reach level 500", "icon": "crown", "stat": "level", "target": 500, "reward": 1000},
	{"id": "level_1000", "title": "Cubie Legend", "desc": "Reach level 1,000", "icon": "crown", "stat": "level", "target": 1000, "reward": 2000},
	{"id": "stars_100", "title": "Star Catcher", "desc": "Collect 100 stars", "icon": "star", "stat": "stars", "target": 100, "reward": 200},
	{"id": "stars_1000", "title": "Galaxy Brain", "desc": "Collect 1,000 stars", "icon": "star", "stat": "stars", "target": 1000, "reward": 1000},
	{"id": "perfect_10", "title": "Perfectionist", "desc": "Finish 10 levels with 3 stars", "icon": "trophy", "stat": "perfect", "target": 10, "reward": 150},
	{"id": "perfect_100", "title": "Flawless", "desc": "Finish 100 levels with 3 stars", "icon": "trophy", "stat": "perfect", "target": 100, "reward": 600},
	{"id": "combo_5", "title": "Combo Starter", "desc": "Reach a x5 combo", "icon": "fire", "stat": "best_combo", "target": 5, "reward": 100},
	{"id": "combo_10", "title": "Chain Reaction", "desc": "Reach a x10 combo", "icon": "fire", "stat": "best_combo", "target": 10, "reward": 300},
	{"id": "exits_500", "title": "Cubie Rescuer", "desc": "Guide 500 Cubies home", "icon": "cubie", "stat": "exits", "target": 500, "reward": 200},
	{"id": "exits_5000", "title": "Cubie Hero", "desc": "Guide 5,000 Cubies home", "icon": "cubie", "stat": "exits", "target": 5000, "reward": 800},
	{"id": "boosters_10", "title": "Power Player", "desc": "Use 10 boosters", "icon": "hint", "stat": "boosters_used", "target": 10, "reward": 150},
	{"id": "coins_5000", "title": "Coin Collector", "desc": "Earn 5,000 coins", "icon": "coin", "stat": "coins_earned", "target": 5000, "reward": 300},
	{"id": "daily_7", "title": "Daily Devotee", "desc": "Win 7 daily challenges", "icon": "calendar", "stat": "daily_wins", "target": 7, "reward": 250},
	{"id": "spins_10", "title": "Lucky Streak", "desc": "Spin the Lucky Wheel 10 times", "icon": "spin", "stat": "spins", "target": 10, "reward": 150},
	{"id": "themes_6", "title": "Stylist", "desc": "Own 6 themes", "icon": "palette", "stat": "owned", "target": 6, "reward": 200},
	{"id": "chests_5", "title": "Treasure Hunter", "desc": "Open 5 star chests", "icon": "chest", "stat": "chests", "target": 5, "reward": 250},
	{"id": "playtime_1h", "title": "Dedicated", "desc": "Play for one hour", "icon": "timer", "stat": "playtime", "target": 3600, "reward": 200},
]


static func get_def(id: String) -> Dictionary:
	for a in LIST:
		if a["id"] == id:
			return a
	return {}


static func _value(stat: String) -> int:
	match stat:
		"level":
			return Save.unlocked()
		"stars":
			return Save.total_stars()
		"owned":
			return maxi(int(Save.d["stats"].get("themes", 0)), Save.d["owned"].size())
		"chests":
			return int(Save.d.get("chests_opened", 0))
	return int(Save.d["stats"].get(stat, 0))


static func state(id: String) -> int:
	return int(Save.d["ach"].get(id, 0))


## x = current (clamped to target), y = target.
static func progress(id: String) -> Vector2i:
	var a := get_def(id)
	if a.is_empty():
		return Vector2i(0, 1)
	var target := int(a["target"])
	if state(id) > 0:
		return Vector2i(target, target)
	return Vector2i(clampi(_value(str(a["stat"])), 0, target), target)


## Marks newly completed achievements (state 1) and returns their ids.
static func check_all() -> Array:
	var fresh := []
	for a in LIST:
		var id: String = a["id"]
		if state(id) == 0 and _value(str(a["stat"])) >= int(a["target"]):
			Save.d["ach"][id] = 1
			fresh.append(id)
	if not fresh.is_empty():
		Save.mark_dirty()
	return fresh


## Pays out a completed achievement. Returns the coins granted (0 if not claimable).
static func claim(id: String) -> int:
	if state(id) != 1:
		return 0
	var a := get_def(id)
	Save.d["ach"][id] = 2
	var reward := int(a.get("reward", 0))
	Save.add_coins(reward)
	Save.mark_dirty()
	return reward


static func unclaimed_count() -> int:
	check_all()
	var n := 0
	for a in LIST:
		if state(a["id"]) == 1:
			n += 1
	return n
