## Small helpers shared by game popups.
class_name PopUtil
extends RefCounted


static func coin_row(amount: int, px: int = 64) -> HBoxContainer:
	var h := UIK.hbox(12, BoxContainer.ALIGNMENT_CENTER)
	h.add_child(UIK.icon("coin", px + 8))
	var l := UIK.label("+" + UIK.fmt(amount), px, Color("ffd23a"))
	h.add_child(l)
	return h


static func count_up(l: Label, to: int, prefix: String = "+", t: float = 0.8) -> void:
	var tw := l.create_tween()
	tw.tween_method(func(v: float): l.text = prefix + UIK.fmt(int(v)), 0.0, float(to), t).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
