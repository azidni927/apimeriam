extends SceneTree
## Roguelite flow check: start run -> win -> upgrade cards -> next battle
## (harder spawns, smarter AI) -> lose -> record best run.
##   godot --headless --path . --script res://tools/roguelite_check.gd

var main: Node2D
var f := 0
var checks := 0
var fails := 0
var base_hp := 0.0


func _check(cond: bool, msg: String) -> void:
	checks += 1
	if cond:
		print("  ok: ", msg)
	else:
		fails += 1
		print("  FAIL: ", msg)


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	f += 1
	if f == 2:
		# ---- START BATTLE begins a run at battle 1
		_check(not main.run_active, "run inactive before START")
		main._start_run()
		_check(main.run_active, "run active after START")
		_check(main.run_battle == 1, "starts at battle 1")
		_check(main.state == 1, "battle 1 in INTRO")
		_check(main.tanks.size() == 3,
			"battle 1 spawns player + 2 enemies (got %d)" % main.tanks.size())
		base_hp = main.player.max_hp
	elif f == 3:
		# ---- victory opens the upgrade interlude
		main.pending_result = 1
		main._show_result()
		_check(main.hud.again_btn.text == "CONTINUE",
			"victory button says CONTINUE (got %s)" % main.hud.again_btn.text)
		main._handle_restart()
		_check(main.menu.current == "upgrade", "victory opens the upgrade screen")
		_check(main.pending_picks.size() == 3, "three upgrade cards offered")
		_check(main.menu.up_name_labels[0].text != "", "card 1 has a name")
		_check(main.menu.up_btns[0].visible, "card 1 has a PICK button")
	elif f == 4:
		# ---- picking a card applies exactly one stat and starts battle 2
		var before := [main.up_damage, main.up_fuel, main.up_hp, main.up_charge]
		var pid := String(main.pending_picks[0]["id"])
		main._on_upgrade_pick(0)
		var after := [main.up_damage, main.up_fuel, main.up_hp, main.up_charge]
		var changed := 0
		for i in 4:
			if before[i] != after[i]:
				changed += 1
		_check(changed == 1, "exactly one stat changed (picked %s)" % pid)
		_check(main.run_battle == 2, "advanced to battle 2")
		_check(main.state == 1, "battle 2 in INTRO")
		_check(main.player.max_hp == base_hp + main.up_hp,
			"hull upgrade reaches the spawned tank")
		_check(main.tanks.size() == 3, "battle 2 still has 2 enemies")
	elif f == 5:
		# ---- battle 3: third enemy + AI aims truer
		main.run_battle = 3
		main._start_battle()
		_check(main.tanks.size() == 4,
			"battle 3 spawns 3 enemies (got %d)" % main.tanks.size())
		_check(main._ai_jitter_scale() < 1.0, "AI aims truer at battle 3")
	elif f == 6:
		# ---- defeat records the run and returns to the campaign screen
		main.pending_result = 0
		main._show_result()
		_check(main.hud.again_btn.text == "END RUN",
			"defeat button says END RUN (got %s)" % main.hud.again_btn.text)
		main._handle_restart()
		_check(not main.run_active, "run ended on defeat")
		_check(main.menu.current == "campaign", "defeat returns to campaign screen")
		_check(main.menu.best_run >= 2,
			"best run recorded as >= 2 (got %d)" % main.menu.best_run)
		_check(main.menu._find_label("campaign", "CampaignBest") != null,
			"BEST RUN label present")
		print("ROGUELITE_CHECK: %s (%d checks, %d failed)" % [
			"PASS" if fails == 0 else "FAIL", checks, fails])
		quit(0 if fails == 0 else 1)
		return false
	return false
