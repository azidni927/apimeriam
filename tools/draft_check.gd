extends SceneTree
## Headless rules test for the host-authoritative draft phase:
##   - free pick: no turn order, either player may pick / change tank at any time
##   - the two players can't hold the same tank; changing a pick cancels READY
##   - READY needs a pick; the duel starts only when BOTH players are ready
##   - a spectator seat (-1) can never pick, ready, or change counts
##   - STAY IN ROOM after a duel returns to the room, then a new draft opens
##   - net_auto's _draft_auto_step plays a full draft unattended
##   godot --headless --path . --script res://tools/draft_check.gd

var main
var fails := 0


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok: ", what)
	else:
		print("FAIL: ", what)
		fails += 1


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	# wait for Main._ready + the menu's _ready to finish
	if Engine.get_process_frames() < 3:
		return false

	var m = main
	# ---- open a room so the draft has somewhere to live
	m._room_create({})
	_check(m.lobby.state == OnlineLobby.St.HOSTING, "room hosting")
	m.my_seat = 0
	m._draft_begin()
	_check(m.draft_active, "draft opened")
	_check(m.draft_picks == ["", ""] and m.draft_ready == [false, false],
		"fresh draft state")

	# ---- free pick: the guest does NOT have to wait for the host
	m._draft_apply_pick(-1, 0)
	_check(m.draft_picks[0] == "" and m.draft_picks[1] == "",
		"spectator seat (-1) cannot pick")
	m._draft_apply_pick(1, 0)
	_check(m.draft_picks[1] == String(MainMenu.TANK_SCENES[0]),
		"guest can pick first (no turn order)")
	m._draft_apply_pick(0, 2)
	_check(m.draft_picks[0] == String(MainMenu.TANK_SCENES[2]),
		"host can pick right after")

	# ---- the other player's tank is off limits
	m._draft_apply_pick(1, 2)
	_check(m.draft_picks[1] == String(MainMenu.TANK_SCENES[0]),
		"duplicate tank rejected (guest keeps its tank)")

	# ---- picks can be changed freely; a freed tank can be taken by the other
	m._draft_apply_pick(0, 3)
	_check(m.draft_picks[0] == String(MainMenu.TANK_SCENES[3]),
		"host can swap its tank")
	m._draft_apply_pick(1, 2)
	_check(m.draft_picks[1] == String(MainMenu.TANK_SCENES[2]),
		"a tank the host released can be taken by the guest")

	# ---- READY needs a pick; the spectator can never ready
	m._draft_apply_ready(-1, true)
	_check(m.draft_ready == [false, false], "spectator cannot READY")

	# ---- changing the tank after READY cancels READY
	m._draft_apply_ready(1, true)
	_check(m.draft_ready == [false, true], "guest ready recorded")
	m._draft_apply_pick(1, 5)
	_check(m.draft_picks[1] == String(MainMenu.TANK_SCENES[5]) and not m.draft_ready[1],
		"changing the tank cancels READY")
	_check(m.draft_picks[0] != m.draft_picks[1], "the two picks differ")
	m._draft_apply_ready(1, true)
	_check(m.draft_active and not m.net_started,
		"battle NOT started with only one player ready")

	# ---- host readies: both ready => the duel begins immediately (the
	# draft state is reset in the same call, so assert on the outcome)
	m._draft_apply_ready(0, true)
	_check(m.net_started, "battle started on double ready")
	_check(not m.draft_active and m.draft_ready == [false, false],
		"draft state reset after starting")
	_check(m.net_host_scene == String(MainMenu.TANK_SCENES[3]),
		"host tank = its draft pick (%s)" % m.net_host_scene)
	_check(m.net_guest_scene == String(MainMenu.TANK_SCENES[5]),
		"guest tank = its draft pick (%s)" % m.net_guest_scene)

	# ---- STAY IN ROOM: the finished duel returns to the room, the room survives
	m.state = m.S.RESULT
	m.pending_result = 1
	m._on_stay_pressed()
	_check(not m.net_started, "STAY tears the duel down")
	_check(m.lobby.state == OnlineLobby.St.HOSTING, "room still open after STAY")
	_check(m.host_stayed and not m.draft_active,
		"host waits for the opponent after STAY (nobody else in the room)")
	# the opponent joins the room and also chose to stay -> a fresh draft opens
	m.peer_seats[2] = 1
	m.stay_flags[2] = true
	m._host_stay_check()
	_check(m.draft_active and m.draft_picks == ["", ""],
		"both stayed -> new draft with clean picks")
	m.peer_seats.clear()
	m._reset_draft()

	# ---- teardown, then a full unattended net_auto draft
	m.lobby.leave_room()
	_check(not m.net_started and not m.draft_active, "clean teardown")

	m._room_create({})
	m.my_seat = 0
	m._draft_begin()
	var guard := 0
	while m.draft_active and guard < 40:
		m._draft_auto_step()   # host side: pick then ready
		guard += 1
		if not m.net_started:
			# simulate the guest's half of the draft directly on the host
			if m.draft_picks[1] == "":
				for i in MainMenu.TANK_SCENES.size():
					var sc := String(MainMenu.TANK_SCENES[i])
					if not m.draft_picks.has(sc):
						m._draft_apply_pick(1, i)
						break
			elif m.draft_picks[1] != "" and not m.draft_ready[1]:
				m._draft_apply_ready(1, true)
	_check(m.net_started, "net_auto draft reaches the battle")
	_check(m.net_host_scene != m.net_guest_scene, "auto draft picks differ")

	print("DRAFT_CHECK: ", "FAIL" if fails else "PASS")
	quit(1 if fails else 0)
	return false
