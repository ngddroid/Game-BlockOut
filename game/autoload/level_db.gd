## Loads levels on demand from the packed, zlib-compressed level files built by tools/levelgen.
extends Node

const PACK := "res://assets/levels/levels.dat"
const DAILY := "res://assets/levels/daily.dat"

var _packs: Dictionary = {}
var _cache: Dictionary = {}
var _cache_order: Array = []


func _ready() -> void:
	BoardModel.ensure_shapes()


func count() -> int:
	return int(_pack(PACK).get("count", 0))


func daily_count() -> int:
	return int(_pack(DAILY).get("count", 0))


func get_level(n: int) -> Dictionary:
	return _fetch(PACK, n - 1)


func get_daily(i: int) -> Dictionary:
	var c := daily_count()
	if c == 0:
		return {}
	return _fetch(DAILY, posmod(i, c))


func _pack(path: String) -> Dictionary:
	if _packs.has(path):
		return _packs[path]
	var info := {}
	if FileAccess.file_exists(path):
		var bytes := FileAccess.get_file_as_bytes(path)
		if bytes.size() >= 16 and bytes.slice(0, 4).get_string_from_ascii() == "CGLV":
			info["bytes"] = bytes
			info["count"] = bytes.decode_u32(6)
			info["chunk"] = bytes.decode_u16(10)
			var nchunks := bytes.decode_u32(12)
			var table := []
			for i in nchunks:
				var o := 16 + i * 12
				table.append([bytes.decode_u32(o), bytes.decode_u32(o + 4), bytes.decode_u32(o + 8)])
			info["table"] = table
		else:
			push_error("Level pack %s is missing or corrupt" % path)
	_packs[path] = info
	return info


func _fetch(path: String, idx: int) -> Dictionary:
	var info := _pack(path)
	if info.is_empty() or idx < 0 or idx >= int(info["count"]):
		return {}
	var chunk_size: int = info["chunk"]
	var ci := idx / chunk_size
	var key := "%s#%d" % [path, ci]
	var arr: Array
	if _cache.has(key):
		arr = _cache[key]
		_cache_order.erase(key)
	else:
		var t: Array = info["table"][ci]
		var bytes: PackedByteArray = info["bytes"]
		var comp := bytes.slice(int(t[0]), int(t[0]) + int(t[1]))
		var raw := comp.decompress(int(t[2]), FileAccess.COMPRESSION_DEFLATE)
		var parsed = JSON.parse_string(raw.get_string_from_utf8())
		if typeof(parsed) != TYPE_ARRAY:
			push_error("Level chunk %d failed to decode" % ci)
			return {}
		arr = parsed
		_cache[key] = arr
	_cache_order.append(key)
	while _cache_order.size() > 6:
		_cache.erase(_cache_order.pop_front())
	return (arr[idx % chunk_size] as Dictionary).duplicate(true)
