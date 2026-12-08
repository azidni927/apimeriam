extends SceneTree
## Headless check for the campaign death + stun rules:
##   godot --headless --path . --script res://tools/stun_check.gd
## Verifies: wrecks are skipped by the turn queue and can't fire, an enemy
## below 50% HP is stunned for exactly one turn (the player is immune, a
## fresh hit refreshes it), the real explosion path applies the rule, and
## the stun animation runs on every tank type.

var fails := 0
var checks := 0
var main
var f := 0
var anim_tanks: Array = []


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  ok: ", what)
	else:
		print("FAIL: ", what)
		fails += 1


func _shell_count() -> int:
	var n := 0
	for c in main.effects.get_children():
		if c is Shell:
			n += 1
	return n


func _process(_delta: float) -> bool:
	f += 1
	match f:
		3:
			main._start_battle()
			_check(main.tanks.size() == 3,
				"battle spawns player + 2 enemies (got %d)" % main.tanks.size())
			var player := main.player as Tank
			var e1 := main.tanks[1] as Tank
			var e2 := main.tanks[2] as Tank

			# ---- a wreck must not get a turn
			e1.hp = 0.0
			e1.alive = false
			main.qi = 1
			main._next_turn()
			_check(main.state == main.S.ENEMY and main.ai_shooter == e2,
				"dead tank skipped: turn went to %s" %
				(main.ai_shooter.display_name if main.ai_shooter else "null"))

			# ---- a wreck cannot fire
			var n0 := _shell_count()
			main._fire(e1, 60.0)
			_check(_shell_count() == n0 and main.state == main.S.WAIT,
				"wreck cannot fire (shells=%d state=%d)" % [_shell_count(), main.state])

			# ---- begin_turn on a wreck passes the turn on
			main._begin_turn(e1)
			_check(main.state == main.S.WAIT,
				"begin_turn on a wreck -> WAIT (state=%d)" % main.state)

			# ---- campaign rule: enemy below 50% is stunned, player is not
			e2.take_damage(e2.max_hp * 0.6)   # 40% left
			main._maybe_stun(e2)
			_check(e2.stunned,
				"enemy below 50%% is stunned (hp=%.0f/%.0f)" % [e2.hp, e2.max_hp])
			player.take_damage(player.max_hp * 0.6)
			main._maybe_stun(player)
			_check(not player.stunned, "player is never stunned")

			# ---- the stun lasts exactly one turn
			main._begin_turn(e2)
			_check(main.state == main.S.WAIT and not e2.stunned,
				"stunned turn skipped and consumed (state=%d)" % main.state)

			# ---- another hit below 50% refreshes it
			main._maybe_stun(e2)
			_check(e2.stunned, "hit below 50% refreshes the stun")

			# ---- the real blast path applies the rule too
			e2.stunned = false
			e2.hp = e2.max_hp - 1.0   # survives the 46-damage point blank
			main._apply_explosion(e2.position, null)
			_check(e2.alive and e2.hp < e2.max_hp * 0.5 and e2.stunned,
				"explosion below 50%% stuns (hp=%.0f/%.0f)" % [e2.hp, e2.max_hp])

			# ---- the stun animation must run on every tank type
			for p in ["res://scenes/tank_player.tscn", "res://scenes/tank_enemy.tscn",
					"res://scenes/tank_enemy2.tscn", "res://scenes/tank_enemy3.tscn",
					"res://scenes/tank_bronze.tscn", "res://scenes/tank_violet.tscn", "res://scenes/tank_teal.tscn"]:
				var tk := (load(p) as PackedScene).instantiate() as Tank
				tk.stunned = true
				root.add_child(tk)
				anim_tanks.append(tk)

			main.state = main.S.MENU   # freeze the battle while the anim runs
		6:
			for tk in anim_tanks:
				_check(tk.stun_t > 0.0 and tk.modulate != Color.WHITE,
					"stun anim runs on %s (t=%.2f)" % [tk.display_name, tk.stun_t])
				tk.queue_free()
			print("STUN_CHECK: %s (%d checks, %d failed)" % [
				"PASS" if fails == 0 else "FAIL", checks, fails])
			quit(0 if fails == 0 else 1)
			return false
	return false
