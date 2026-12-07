## Sound effects pool + crossfading music (autoload "Audio").
extends Node

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"

var _streams: Dictionary = {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _active: AudioStreamPlayer
var _current_music := ""
var _tension: AudioStreamPlayer
var _last_play: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_bus("Music")
	_ensure_bus("SFX")
	for i in 14:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool.append(p)
	_music_a = _make_music()
	_music_b = _make_music()
	_tension = _make_music()
	_active = _music_a
	Save.settings_changed.connect(_apply_settings)
	_apply_settings()


func _make_music() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = "Music"
	p.volume_db = -80.0
	add_child(p)
	return p


func _ensure_bus(bus_name: String) -> void:
	if AudioServer.get_bus_index(bus_name) == -1:
		AudioServer.add_bus()
		var idx := AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")


func _apply_settings() -> void:
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Music"), not bool(Save.setting("music")))
	AudioServer.set_bus_mute(AudioServer.get_bus_index("SFX"), not bool(Save.setting("sfx")))
	AudioServer.set_bus_volume_db(AudioServer.get_bus_index("Music"), -7.0)


func _stream(path: String) -> AudioStream:
	if _streams.has(path):
		return _streams[path]
	var s: AudioStream = null
	if ResourceLoader.exists(path):
		s = load(path)
	_streams[path] = s
	return s


func sfx(sfx_name: String, pitch: float = 1.0, vol_db: float = 0.0, jitter: float = 0.04) -> void:
	var s := _stream(SFX_DIR + sfx_name + ".wav")
	if s == null:
		return
	var now := Time.get_ticks_msec()
	if now - int(_last_play.get(sfx_name, -1000)) < 35:
		return  # avoid stacking identical sounds in the same frame
	_last_play[sfx_name] = now
	var p := _pool[_next]
	_next = (_next + 1) % _pool.size()
	p.stream = s
	p.pitch_scale = pitch * randf_range(1.0 - jitter, 1.0 + jitter)
	p.volume_db = vol_db
	p.play()


func music(track: String, fade: float = 0.9) -> void:
	if track == _current_music:
		return
	_current_music = track
	var s := _stream(MUSIC_DIR + track + ".ogg")
	var old := _active
	var nxt := _music_b if _active == _music_a else _music_a
	_active = nxt
	if s != null:
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		nxt.stream = s
		nxt.volume_db = -40.0
		nxt.play()
		create_tween().tween_property(nxt, "volume_db", 0.0, fade)
	if old.playing:
		var tw := create_tween()
		tw.tween_property(old, "volume_db", -60.0, fade)
		tw.tween_callback(old.stop)
	set_tension(false)


func set_tension(on: bool) -> void:
	if on:
		if _tension.playing:
			return
		var s := _stream(MUSIC_DIR + "music_tension.ogg")
		if s == null:
			return
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_tension.stream = s
		_tension.volume_db = -40.0
		_tension.play()
		create_tween().tween_property(_tension, "volume_db", -2.0, 1.0)
		create_tween().tween_property(_active, "volume_db", -18.0, 1.0)
	else:
		if not _tension.playing:
			return
		var tw := create_tween()
		tw.tween_property(_tension, "volume_db", -60.0, 0.8)
		tw.tween_callback(_tension.stop)
		create_tween().tween_property(_active, "volume_db", 0.0, 0.8)


func duck(on: bool) -> void:
	create_tween().tween_property(_active, "volume_db", -14.0 if on else 0.0, 0.3)
