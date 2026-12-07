## Short vibration cues (autoload "Haptics"). Android only; respects the Haptics setting.
extends Node

var _last := 0


func _ok() -> bool:
	if not bool(Save.setting("haptics")):
		return false
	if not (OS.has_feature("android") or OS.has_feature("ios")):
		return false
	var now := Time.get_ticks_msec()
	if now - _last < 30:
		return false
	_last = now
	return true


func tick() -> void:
	if _ok():
		Input.vibrate_handheld(8, 0.25)


func tap() -> void:
	if _ok():
		Input.vibrate_handheld(14, 0.4)


func medium() -> void:
	if _ok():
		Input.vibrate_handheld(28, 0.6)


func heavy() -> void:
	if _ok():
		Input.vibrate_handheld(60, 1.0)


func success() -> void:
	if _ok():
		Input.vibrate_handheld(40, 0.7)
