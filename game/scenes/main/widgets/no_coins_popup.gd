## Friendly "not enough coins" popup pointing the player to Rewards (and free coins when ads exist).
extends GamePopup

var need := 0
var on_rewards: Callable
var on_free: Callable


func _init(p_need: int = 0, p_on_rewards: Callable = Callable(), p_on_free: Callable = Callable()) -> void:
	super("Need Coins", true)
	need = p_need
	on_rewards = p_on_rewards
	on_free = p_on_free
	ribbon_style = "orange"


func build() -> void:
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(0, 250)
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body.add_child(stage)
	var cub := CubieSprite.new()
	cub.color_idx = 2
	cub.cells = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	cub.face_mode = 2
	cub.size = Vector2(240, 240)
	stage.add_child(cub)
	var holders: Array[Control] = []
	for px in [86.0, 64.0]:
		var h := Control.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stage.add_child(h)
		var c := UIK.icon("coin", px)
		h.add_child(c)
		holders.append(h)
		var tw: Tween = c.create_tween().set_loops()
		tw.tween_property(c, "position:y", -16.0, 0.8 + px * 0.004).set_trans(Tween.TRANS_SINE)
		tw.tween_property(c, "position:y", 0.0, 0.8 + px * 0.004).set_trans(Tween.TRANS_SINE)
	stage.resized.connect(func():
		cub.position = Vector2((stage.size.x - 240) * 0.5, 4)
		holders[0].position = Vector2(stage.size.x * 0.5 + 130, 40)
		holders[1].position = Vector2(stage.size.x * 0.5 - 200, 130))
	var msg := UIK.body("You need %s more coins." % UIK.fmt(need), 48) if need > 0 else UIK.body("Not enough coins yet.", 48)
	body.add_child(msg)
	var tip := UIK.body("Claim daily rewards, spin the Lucky Wheel and open Star Chests to earn more!", 38, Color(UIK.INK, 0.72))
	body.add_child(tip)
	body.add_child(UIK.spacer(6))
	if on_free.is_valid() and Ads.available():
		var free := UIK.button("Free +%d" % AppConfig.AD_REWARD_COINS, "teal", Vector2(560, 130), "ad", 50)
		free.pressed.connect(func():
			close()
			on_free.call())
		body.add_child(free)
	var go := UIK.button("Get Coins", "pink", Vector2(560, 136), "gift", 52)
	go.pulse = true
	go.pressed.connect(func():
		close()
		if on_rewards.is_valid():
			on_rewards.call())
	body.add_child(go)
	await get_tree().create_timer(0.35).timeout
	if is_instance_valid(cub):
		cub.bounce(0.8)
