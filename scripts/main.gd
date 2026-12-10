extends Node2D

enum S { MENU, INTRO, PLAY, ENEMY, FLY, WAIT, RESULT }

var state: S = S.MENU
var world: Node2D
var effects: Node2D
var terrain: Terrain
var hud: Hud
var battle_bg: Sprite2D     # backdrop sprite, re-textured to the picked map
var stage_fit: StageFit     # centres the 1152x648 stage on wide / tall screens (full-screen on phones)
var menu: MainMenu
var lobby: OnlineLobby
var player: Tank
var tanks: Array = []
var turn_queue: Array = []
var qi := 0
var round_num := 0
var wind := 0.0
var turn_time := 20.0
var charge := 0.0
var charging := false
var intro_timer := 0.0
var between_timer := 0.0
var pending_result := -1  # -1 none, 0 lose, 1 win
## Campaign AI tuning ------------------------------------------------------------
## Accuracy = the share of enemy shots thrown close to the target (the rest are
## deliberately wide).  It starts low and grows with the stage.
const AI_ACCURACY_BASE := 0.40        # stage 1  (was a flat 0.70)
const AI_ACCURACY_PER_STAGE := 0.02   # +2 points of accuracy per stage
const AI_ACCURACY_MAX := 0.55         # ceiling: the accuracy the game shipped with
## Enemy shells hit softer than the player's (x damage); the player's upgrades are unaffected.
const AI_DAMAGE_MULT := 0.75

var ai_stage := 0
var ai_timer := 0.0
var ai_power := 0.0
var ai_solution := {"angle": 45.0, "power": 70.0}
var ai_shooter: Tank
var ai_target: Tank
var shake_t := 0.0
var shake_amp := 0.0
# ---- result camera: the splash zooms onto the winner (VICTORY) / loser (DEFEAT)
const RESULT_ZOOM := 1.9
var cam_on := false
var cam_zoom := 1.0
var cam_focus := Vector2(576.0, 324.0)   # stage centre at rest
var _cam_tween: Tween
var move_held := 0
var aim_held := 0
const TOUCH_AIM_DEG := 0.45      # barrel degrees per pixel of finger drag
var touch_ui := false            # touch screen: raw touch aims, taps never fire
var _aim_touch := -1             # finger currently dragging the barrel (-1 = none)
var test_mode := false
var test_auto_timer := 0.0
var last_shooter: Tank
var pause_menu: PauseMenu         # MENU button + PAUSE / OPTIONS / CONTROLS / EXIT
var game_paused := false          # the match is frozen (online: by the host)

# ---- online battle (host-authoritative: inputs flow in, results flow out)
var net_started := false
var net_am_host := false          # snapshot of lobby.is_host at battle start
var net_auto := false             # IRONCLAD_ONLINE_TEST: self-playing peers
var net_auto_kicked := false      # env-driven create/join fired once
var net_auto_t := 0.0             # delay before the auto shot
var net_host_tank: Tank
var net_guest_tank: Tank
var net_host_scene := ""          # tank the host picked (guest side)
var net_guest_scene := ""         # tank the guest picked (host side)
var net_pending_start := -1       # START pressed before the guest's hello
var net_remote_move := 0          # held move dir of the opponent's tank
var net_sent_move := 0            # last move dir we reported
var net_last_aim := -999.0        # last angle we reported
var net_aim_t := 0.0              # aim packet throttle (unix seconds)
var net_quit_t := 0.0             # delay before exiting after a test result
var result_out := ""              # IRONCLAD_RESULT_OUT: where tests report
# ---- IRONCLAD e2e automation (empty env = completely inert, normal play)
var auto_drop_at := ""            # IRONCLAD_DROP_AT: the host leaves at this phase (room/draft/match/result)
var auto_drop_t := 0.5            # grace period inside the drop phase
var auto_quit_at := ""            # IRONCLAD_QUIT_AT: a player takes the LEAVE path at this phase
var auto_result_act := ""         # IRONCLAD_RESULT_ACT: stay | leave | stay_r on the online result screen
var auto_result_delay := 0.0      # IRONCLAD_RESULT_DELAY: seconds to wait before acting
var auto_result_t := -1.0         # countdown, armed when the result screen appears
var auto_stay_done := false       # the STAY action already ran: watch for its outcome
var auto_watch := ""              # IRONCLAD_WATCH: takeover | closed | stayer - report a milestone
var auto_report_out := ""         # IRONCLAD_STAY_OUT: where the automation writes its verdict
var net_spectator := false        # this peer only watches the duel
var net_want_spectate := false    # joined with the SPECTATE intent
var net_viewers := 0              # online: how many people are watching (host counts, tells everyone)
var net_seed := 0                 # terrain seed of the running duel
var net_map_tex := ""             # host's chosen backdrop, travels in net_start
var net_hp := 200                 # HP of both tanks in the online duel (host's pick, 200 / 250 / 300)
var net_move_tank: Tank           # whose move input net_remote_move belongs to
var _net_scan_join := false       # test: find the room via the LAN list
var _net_scan_t := 0.0            # seconds spent looking for a room

# ---- seats + draft phase (host authoritative, runs before the duel)
var my_seat := -1                 # 0 host, 1 guest player, -1 nobody/spectator
var peer_seats: Dictionary = {}   # host: peer id -> seat (1 player, -1 viewer)
var pending_pin := ""             # PIN to present when the connection lands
var pending_intent := "PLAY"      # PLAY | SPECTATE, announced on connect
var draft_active := false         # the draft screen owns the pre-match phase
var draft_picks := ["", ""]       # seat 0/1 locked tank scene ("" = open)
var draft_ready := [false, false]
var draft_turn := 0               # whose pick it is (0 = host first)
var draft_note := ""              # last rejected-action message for the UI
var draft_auto_t := 0.0           # net_auto: throttle between auto actions
## seated player: the room's settings (map/type/name/hp/pin) the host sent, so the room can live on when the host leaves
var room_meta: Dictionary = {}
var host_stayed := false          # host: pressed STAY IN ROOM on the result screen
var stay_flags: Dictionary = {}   # host: peer id -> that player pressed STAY IN ROOM

# ---- roguelite campaign run (win -> upgrade -> harder battle -> ...)
var run_active := false
var run_battle := 1              # battle number currently being fought
var pending_picks: Array = []    # upgrade cards on the interlude screen
var up_damage := 1.0             # x your shells' damage
var up_fuel := 1.0               # x fuel consumed while driving
var up_hp := 0.0                 # + max hull HP
var up_charge := 1.0             # x charge speed


func _ready() -> void:
	randomize()
	_setup_input()
	stage_fit = StageFit.new()
	add_child(stage_fit)
	_build_world()
	_build_hud()
	_build_menu()
	_build_pause_menu()
	var cur := load("res://assets/cursor_aim.png")
	if cur:
		Input.set_custom_mouse_cursor(cur, Input.CURSOR_ARROW, Vector2(16, 16))
	test_mode = OS.get_environment("IRONCLAD_TEST") == "1"
	# touch screens aim by dragging the battlefield; the emulated mouse path
	# (aim-at-cursor, click-to-fire) must stand aside there.  IRONCLAD_TOUCH
	# forces the mode so tests can exercise it without a real phone.
	touch_ui = DisplayServer.is_touchscreen_available() \
			or OS.get_environment("IRONCLAD_TOUCH") == "1"
	net_auto = OS.get_environment("IRONCLAD_ONLINE_TEST") == "1"
	result_out = OS.get_environment("IRONCLAD_RESULT_OUT")
	auto_drop_at = OS.get_environment("IRONCLAD_DROP_AT")
	auto_quit_at = OS.get_environment("IRONCLAD_QUIT_AT")
	auto_result_act = OS.get_environment("IRONCLAD_RESULT_ACT")
	var rdelay := OS.get_environment("IRONCLAD_RESULT_DELAY")
	auto_result_delay = rdelay.to_float() if not rdelay.is_empty() else 0.0
	auto_watch = OS.get_environment("IRONCLAD_WATCH")
	auto_report_out = OS.get_environment("IRONCLAD_STAY_OUT")
	if test_mode:
		_start_battle()


func _setup_input() -> void:
	_bind_action("move_left", [KEY_A, KEY_LEFT])
	_bind_action("move_right", [KEY_D, KEY_RIGHT])
	_bind_action("aim_up", [KEY_W, KEY_UP])
	_bind_action("aim_down", [KEY_S, KEY_DOWN])
	_bind_action("fire", [KEY_SPACE])
	_bind_action("brace", [KEY_B])
	_bind_action("restart", [KEY_R])


func _bind_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action) and not InputMap.action_get_events(action).is_empty():
		return
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _build_world() -> void:
	world = Node2D.new()
	add_child(world)

	battle_bg = Sprite2D.new()
	battle_bg.texture = load("res://assets/bg_battle.png")  # boot fallback
	battle_bg.centered = false
	battle_bg.z_index = -10
	world.add_child(battle_bg)
	# The sprite's texture is kept in sync (menus/tests read it) but it no
	# longer draws: StageFit's full-bleed backdrop is the visible background
	# on every screen shape, and a second, stage-sized copy in the middle
	# would only show a seam where its edges end.
	battle_bg.visible = false
	stage_fit.set_texture(battle_bg.texture)

	terrain = Terrain.new()
	world.add_child(terrain)

	effects = Node2D.new()
	effects.z_index = 5
	world.add_child(effects)


## Point the battle backdrop at a map texture; an empty path falls back to
## the map picked on the menu screen.
func _apply_map_bg(tex_path: String) -> void:
	if battle_bg == null:
		return
	var p := tex_path if not tex_path.is_empty() else menu.selected_map_tex()
	var tex := load(p) as Texture2D
	if tex:
		battle_bg.texture = tex
		stage_fit.set_texture(tex)


func _build_hud() -> void:
	hud = Hud.new()
	add_child(hud)
	hud.restart_pressed.connect(_on_restart_pressed)
	hud.stay_pressed.connect(_on_stay_pressed)
	hud.fire_down.connect(_charge_start)
	hud.fire_up.connect(_charge_release)
	hud.brace_pressed.connect(_brace)
	hud.move_down.connect(func(d: int) -> void: move_held = d)
	hud.move_up.connect(func(d: int) -> void: if move_held == d: move_held = 0)
	hud.aim_down.connect(func(d: int) -> void: aim_held = d)
	hud.aim_up.connect(func(d: int) -> void: if aim_held == d: aim_held = 0)


func _build_menu() -> void:
	menu = MainMenu.new()
	add_child(menu)
	menu.campaign_start.connect(_start_run)
	menu.upgrade_pick.connect(_on_upgrade_pick)
	menu.online_quick.connect(_room_quick)
	menu.online_spectate.connect(_room_join_spectate)
	menu.rooms_scan.connect(func() -> void: lobby.watch_rooms(true))
	menu.rooms_scan_stop.connect(func() -> void: lobby.watch_rooms(false))
	menu.room_pin_submit.connect(_room_pin_submit)
	menu.room_pin_cancel.connect(_room_pin_cancel)
	menu.draft_pick.connect(_on_draft_pick)
	menu.draft_ready.connect(_on_draft_ready)

	lobby = OnlineLobby.new()
	lobby.name = "OnlineLobby"
	lobby.process_mode = Node.PROCESS_MODE_ALWAYS   # keep the room alive while paused
	add_child(lobby)
	menu.online_create.connect(_room_create)
	menu.online_join.connect(_room_join)
	menu.room_leave.connect(_room_leave)
	lobby.room_created.connect(_on_room_created)
	lobby.room_joined.connect(_on_room_joined)
	lobby.room_error.connect(_on_room_error)
	lobby.opponent_joined.connect(_on_opponent_joined)
	lobby.opponent_left.connect(_on_opponent_left)
	lobby.room_closed.connect(_on_room_closed)
	lobby.net_status.connect(_on_net_status)
	lobby.rooms_refresh.connect(func() -> void: menu.set_room_list(lobby.get_rooms()))


## The battle menu (top-right MENU button).  Added after the main menu so its
## ESC handling runs first.
func _build_pause_menu() -> void:
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.pause_requested.connect(_on_pause_requested)
	pause_menu.exit_requested.connect(_exit_to_menu)
	pause_menu.opened.connect(_on_pause_menu_opened)


# -------------------------------------------------------------- pause / exit

## Campaign: anyone.  Online: only the host (guests and viewers just follow).
func _can_pause_game() -> bool:
	if net_started and (not net_am_host or net_spectator):
		return false
	if game_paused:
		return true   # always allow RESUME
	return state != S.MENU and state != S.RESULT


## What the EXIT confirmation tells the player, by mode and role.
func _exit_confirm_text() -> String:
	if net_started:
		if net_spectator:
			return "Anda akan berhenti menonton\ndan keluar dari ruangan."
		if net_am_host:
			return "Pertandingan berakhir dan Anda keluar.\nJika lawan masih ada, ia tetap di ruangan\ndan menjadi host."
		return "Anda akan keluar dari pertandingan.\nHost tetap berada di ruangan."
	return "Anda akan kembali ke menu\ndan pertandingan ini berakhir."


func _sync_pause_menu() -> void:
	if pause_menu == null:
		return
	pause_menu.exit_text = _exit_confirm_text()
	# the MENU button belongs to a running battle, not to the menu screens
	var in_battle := state != S.MENU and not menu.visible
	pause_menu.sync_state(in_battle, game_paused, _can_pause_game())
	if hud:
		hud.set_viewers(net_viewers if (net_started and in_battle) else -1)   # eye badge, online only


func _on_pause_requested(on: bool) -> void:
	if on and not _can_pause_game():
		return
	if not on and net_started and not net_am_host:
		return   # only the host resumes an online match
	_set_game_paused(on, true)


## Freeze / unfreeze the whole match.  The tree pause stops turn timers, shells,
## the AI and the HUD; the pause menu, Sfx / AudioSettings and the lobby keep
## running (process_mode ALWAYS), so the connection and the volume sliders work.
## broadcast: the host tells the guest and any viewer to follow.
func _set_game_paused(on: bool, broadcast := false) -> void:
	if game_paused == on and get_tree().paused == on:
		return
	game_paused = on
	get_tree().paused = on
	if broadcast and net_started and net_am_host:
		net_pause.rpc(on)
	_sync_pause_menu()


func _on_pause_menu_opened() -> void:
	# the popup swallows the mouse: don't leave a charge or a drive running
	if charging:
		charging = false
		charge = 0.0
		hud.set_power(0)
	move_held = 0
	aim_held = 0


## Handheld BACK button (Android): never quit from inside the game.  Step
## back instead - open / close the pause popup, leave the current menu
## screen - and only leave the app from the menu root, where nothing is at
## stake.  Mid-battle with no popup the press is simply ignored.
func _notification(what: int) -> void:
	if what != NOTIFICATION_WM_GO_BACK_REQUEST:
		return
	if pause_menu != null and pause_menu.go_back():
		return
	if menu != null and menu.visible and menu.confirm_open():
		# the EXIT dialog is up: BACK cancels it instead of leaving the app
		menu.cancel_exit_confirm()
		return
	if menu != null and menu.visible and menu.go_back():
		return
	if menu != null and not menu.visible:
		return   # inside a battle: leave the app alone
	if menu != null and menu.confirm_open():
		return   # last question on screen: BACK must not force quit
	menu.open_exit_confirm()


## EXIT in the battle menu: campaign -> end the run, online -> leave the room.
func _exit_to_menu() -> void:
	_set_game_paused(false)
	if net_started:
		_net_quit_to_online()
	elif run_active:
		_end_run()
	else:
		get_tree().reload_current_scene()


# ------------------------------------------------------------------- rooms

## CREATE ROOM (create screen): open a room carrying the picked map, the
## Public/Private type, its display name and - for Private - the PIN.
func _room_create(opts: Dictionary = {}) -> void:
	menu.set_online_error("")
	var map_idx := clampi(int(opts.get("map", menu.selected_map)), 0, MainMenu.MAPS.size() - 1)
	menu.select_map(map_idx)   # the duel fights on the map picked here
	net_hp = _valid_hp(int(opts.get("hp", 200)))
	opts["hp"] = net_hp
	my_seat = 0
	_reset_draft()
	lobby.create_room(opts)
	if lobby.state == OnlineLobby.St.HOSTING and lobby.code.is_empty():
		menu.show_room("...", false, true, lobby.room_pin, lobby.room_type)
		menu.set_room_status("Connecting to server...")


## Only the three offered sizes are valid; anything else falls back to the smallest.
func _valid_hp(v: int) -> int:
	return v if MainMenu.HP_CHOICES.has(v) else int(MainMenu.HP_CHOICES[0])


## JOIN (list button or code box): connect, then ask for a player seat.
func _room_join(code: String, pin := "") -> void:
	menu.set_online_error("")
	net_want_spectate = false
	pending_intent = "PLAY"
	pending_pin = pin
	my_seat = -1
	room_meta.clear()
	_reset_draft()
	lobby.join_room(code)
	if lobby.state == OnlineLobby.St.CONNECTING:
		# show the waiting room right away instead of a silent online screen
		menu.show_room(code.strip_edges().to_upper(), lobby.lan_only, false)


## Room List: jump into the first open PUBLIC room on the network
## (private rooms need their PIN, so quick join skips them).
func _room_quick() -> void:
	menu.set_online_error("")
	for r in lobby.get_rooms():
		if String(r.get("state", "")) == "WAITING" \
				and String(r.get("type", "PUBLIC")).to_upper() != "PRIVATE":
			_room_join(String(r["code"]))
			return
	menu.set_online_error("No open public rooms found — try REFRESH")


## Room List SPECTATE: watch a room's duel as a viewer (never a player).
func _room_join_spectate(code: String, pin := "") -> void:
	menu.set_online_error("")
	net_want_spectate = true
	pending_intent = "SPECTATE"
	pending_pin = pin
	my_seat = -1
	room_meta.clear()
	_reset_draft()
	lobby.join_room(code)
	if lobby.state == OnlineLobby.St.CONNECTING:
		menu.show_room(code.strip_edges().to_upper(), lobby.lan_only, false)
		menu.set_room_status("Connecting to the battle...")


## PIN typed on the gate screen while the connection is already open:
## re-authenticate instead of reconnecting.
func _room_pin_submit(pin: String) -> void:
	pending_pin = pin
	menu.set_pin_error("")
	menu.show_room(lobby.code, lobby.lan_only, false)
	menu.set_room_status("Checking the room PIN...")
	_send_room_auth()


## CANCEL on the PIN gate: back to the list (dropping the connection if we
## already opened one).
func _room_pin_cancel() -> void:
	if lobby.state == OnlineLobby.St.IDLE:
		menu.show_screen("online")
	else:
		_room_leave()


## Ask the host for a seat; intent + PIN + our default tank travel together.
func _send_room_auth() -> void:
	if lobby.state != OnlineLobby.St.JOINED or lobby.is_host:
		return
	room_auth.rpc_id(1, pending_intent, pending_pin, menu.selected_scene())


func _room_leave() -> void:
	net_pending_start = -1
	net_guest_scene = ""
	net_host_scene = ""
	_reset_spectator()
	my_seat = -1
	peer_seats.clear()
	room_meta.clear()
	_clear_stay()
	_reset_draft()
	lobby.leave_room()
	menu.show_screen("online")


func _reset_spectator() -> void:
	net_spectator = false
	net_want_spectate = false
	net_viewers = 0
	net_move_tank = null
	_net_scan_join = false
	_net_scan_t = 0.0
	lobby.battle_running = false


## Back to "nobody picked anything" (also used when a room is left).
func _reset_draft() -> void:
	draft_active = false
	draft_picks = ["", ""]
	draft_ready = [false, false]
	draft_turn = 0
	draft_note = ""
	draft_auto_t = 0.0


func _on_room_created(code: String, lan_only: bool) -> void:
	# fires twice when UPnP works: LAN code first, then the public one
	menu.show_room(code, lan_only, true, lobby.room_pin, lobby.room_type)
	var co := OS.get_environment("IRONCLAD_CODE_OUT")
	if not co.is_empty():
		var fio := FileAccess.open(co, FileAccess.WRITE)
		if fio:
			fio.store_string(code)
			fio.close()


## UPnP couldn't give us a usable internet address, so the lobby settled it
## over HTTPS instead: either a code that works after a manual port forward
## ("manual") or the honest news that this network can't be joined online.
func _on_net_status(mode: String, _net_code: String, _host_ip: String,
		_port: int, reason: String) -> void:
	if not lobby.is_host or lobby.state != OnlineLobby.St.HOSTING:
		return   # the room is already gone
	if mode == "manual":
		# lobby.code / lan_only / net_manual were updated before the signal:
		# re-show the room with the internet code and the forward recipe
		if menu.current == "room":
			menu.show_room(lobby.code, lobby.lan_only, true,
				lobby.room_pin, lobby.room_type, lobby.net_hint())
		return
	if menu.current == "room":
		menu.set_room_net("LAN ONLY")
		var why := "your network hides behind carrier NAT" if reason == "cgnat" \
			else ("your network hides behind NAT" if reason == "nat" \
			else "the internet address couldn't be detected")
		menu.set_room_hint("Internet play isn't available here (%s) — " % why +
			"friends on your WiFi can still join from the room list.")


func _on_room_joined(_code: String) -> void:
	menu.show_room(lobby.code, lobby.lan_only, false)
	menu.set_room_players(2 if not lobby.is_host else 1)
	if lobby.is_host:
		return
	menu.set_room_status("Connected!")
	menu.set_room_hint("Joining as a spectator..." if net_want_spectate \
		else "Asking the host for a seat...")
	_send_room_auth()


func _on_room_error(reason: String) -> void:
	net_want_spectate = false
	net_spectator = false
	pending_pin = ""
	if menu.current == "pin":
		menu.set_pin_error(reason)
	elif menu.current == "room":
		menu.set_room_status(reason, false)
	else:
		menu.set_online_error(reason)


func _on_opponent_joined(id: int) -> void:
	if net_started:
		# a viewer arrived mid-duel: room_auth hands them the catch-up state
		return
	if not lobby.is_host or peer_seats.has(id):
		return
	# the seat (and the draft) only start once room_auth clears the PIN
	menu.set_room_status("Opponent connecting...")


func _on_opponent_left(id: int) -> void:
	var seat := int(peer_seats.get(id, -2))
	peer_seats.erase(id)
	stay_flags.erase(id)
	lobby.free_seat(id)
	if seat == -2:
		return   # never got a seat (wrong PIN, dropped while connecting): not a player
	if seat == -1:
		# spectators come and go; the duel between the players continues
		_broadcast_viewers()
		return
	if net_started:
		if state == S.RESULT:
			# the host is still reading the result: let them choose STAY / LEAVE
			hud.show_message("Lawan meninggalkan ruangan", 2.5)
			return
		# opponent dropped mid-duel: the duel is gone, the room is not
		_net_back_to_room()
		menu.set_room_status("Opponent disconnected", false)
		menu.set_room_players(1)
		if auto_watch == "roomback":
			_auto_report("TEST_BACK_TO_ROOM", "BACK")
		return
	if draft_active:
		# the player we were drafting against left: back to the waiting room
		_reset_draft()
		menu.show_screen("room")
	menu.set_room_status("Opponent left the room", false)
	menu.set_room_players(1)


func _on_room_closed(reason: String) -> void:
	if lobby.host_dropped and my_seat == 1 and not net_spectator and not room_meta.is_empty():
		_take_over_room.call_deferred()   # host left but we hold the player seat: the room stays
		return
	if auto_watch == "closed":
		# e2e: the room died for us (a spectator never migrates - just this)
		_auto_report("TEST_ROOM_CLOSED " + reason, "CLOSED:" + reason)
	_net_end_battle()
	my_seat = -1
	peer_seats.clear()
	room_meta.clear()
	_clear_stay()
	_reset_draft()
	menu.show_screen("online")
	# "Room closed" = we left on purpose; don't show it as an error
	menu.set_online_error("" if reason == "Room closed" else reason)


## The host left while we held the player seat: keep the room alive by hosting it
## ourselves (same map / HP / type / PIN, fresh code).  Whatever duel or draft was
## running is over, but the player is NOT thrown out of the room.
func _take_over_room() -> void:
	var opts := room_meta.duplicate()
	_net_end_battle()   # drops a running or finished duel, resets draft + viewer flags
	net_pending_start = -1
	net_guest_scene = ""
	net_host_scene = ""
	peer_seats.clear()
	room_meta.clear()
	_clear_stay()
	_room_create(opts)   # lobby is IDLE again after the disconnect: opens the new room
	if lobby.state == OnlineLobby.St.HOSTING:
		menu.set_room_status("The host left - you are now the host of this room", true)
		menu.set_room_hint("Share the new room code to invite an opponent.")
		if auto_watch == "takeover":
			_auto_report("TEST_TAKEOVER_OK", "TAKEOVER_OK")
	else:
		menu.show_screen("online")
		menu.set_online_error("Host left the room")
		if auto_watch == "takeover":
			_auto_report("TEST_TAKEOVER_FAIL", "TAKEOVER_FAIL")


## IRONCLAD_DROP_AT: is the host sitting in the phase the test wants to drop from?
func _auto_drop_ready() -> bool:
	if not lobby.is_host or lobby.state != OnlineLobby.St.HOSTING:
		return false
	match auto_drop_at:
		"room":
			# waiting room with at least one connected peer (a spectator, or a
			# player): dropping here must close the room - nobody takes over
			return menu.current == "room" and not draft_active and not net_started \
				and not peer_seats.is_empty()
		"draft":
			return draft_active and menu.current == "draft"
		"match":
			return net_started and state != S.INTRO and state != S.MENU \
				and state != S.RESULT
		"result":
			return state == S.RESULT
	return false


## IRONCLAD_QUIT_AT: is this player inside the phase where it should walk out?
func _auto_quit_ready() -> bool:
	if auto_quit_at == "match":
		return net_started and state != S.INTRO and state != S.MENU \
			and state != S.RESULT
	return false


## IRONCLAD automation: shout a milestone on stdout, optionally write the
## verdict file, then let the rpcs flush before the process exits.
func _auto_report(marker: String, payload: String) -> void:
	print(marker)
	auto_watch = ""          # one shot: never report this milestone again
	auto_stay_done = false
	if not auto_report_out.is_empty():
		var fio := FileAccess.open(auto_report_out, FileAccess.WRITE)
		if fio:
			fio.store_string(payload)
			fio.close()
	net_quit_t = 1.5


## Duel over (or abandoned) but the room lives on: tear the battle down and show the
## waiting room again.  The lobby, our seat and the viewer flag are left untouched.
func _net_back_to_room() -> void:
	_set_game_paused(false)
	_clear_result_fx()
	if net_started:
		net_started = false
		net_pending_start = -1
		net_guest_scene = ""
		net_host_scene = ""
		net_map_tex = ""
		net_remote_move = 0
		net_move_tank = null
		lobby.battle_running = false
		for t in tanks:
			t.queue_free()
		tanks.clear()
		turn_queue.clear()
		for c in effects.get_children():
			c.queue_free()
		net_host_tank = null
		net_guest_tank = null
		pending_result = -1
		charging = false
		charge = 0.0
		hud.set_battle_visible(false)
		hud.set_result_visible(false)
		state = S.MENU
	_reset_draft()
	menu.visible = true
	menu.show_room(lobby.code, lobby.lan_only, lobby.is_host,
		lobby.room_pin, lobby.room_type, lobby.net_hint())
	if lobby.is_host:
		_broadcast_viewers()


func _clear_stay() -> void:
	host_stayed = false
	stay_flags.clear()


## Host: the peer id sitting in the player seat (0 = nobody).
func _player_peer() -> int:
	for id in peer_seats:
		if int(peer_seats[id]) == 1:
			return int(id)
	return 0


## RESULT screen, STAY IN ROOM: leave the finished duel but keep our place in the room.
func _on_stay_pressed() -> void:
	if state != S.RESULT or not net_started or run_active:
		return
	_net_back_to_room()
	if lobby.is_host:
		host_stayed = true
		_host_stay_check()
	elif lobby.state == OnlineLobby.St.JOINED:
		if net_spectator:
			menu.set_room_status("Connected!")
			menu.set_room_hint("SPECTATING - waiting for the next battle.")
		else:
			room_stay.rpc_id(1)
			menu.set_room_status("Back in the room", true)
			menu.set_room_hint("Waiting for the host to start the next round...")


## Host: once the host AND the player both chose STAY, open a fresh draft.
func _host_stay_check() -> void:
	if not lobby.is_host or net_started or draft_active or not host_stayed:
		return
	var gid := _player_peer()
	if gid == 0:
		menu.set_room_players(1)
		menu.set_room_status("Waiting for opponent...", true)
		return
	menu.set_room_players(2)
	if bool(stay_flags.get(gid, false)):
		_draft_begin()
	else:
		menu.set_room_status("Waiting for your opponent to return to the room...", true)


func _on_restart_pressed() -> void:
	if state == S.RESULT:
		_handle_restart()


# ----------------------------------------------------------- online battle

## Host: kick off the duel.  Normally called by the draft phase once both
## players are READY; net_guest_scene is already locked in by then.
func _room_start_battle() -> void:
	if not lobby.is_host or lobby.state != OnlineLobby.St.HOSTING:
		return
	if net_guest_scene.is_empty() or net_host_scene.is_empty():
		# defensive: the draft should always have filled both in
		net_pending_start = randi()
		menu.set_room_hint("Waiting for the opponent's tank choice...")
		return
	_begin_online_battle(randi(), float(randi_range(-10, 10)))


## Build the 1v1 duel: seeded terrain, host tank left, guest tank right.
func _begin_online_battle(seed_v: int, wind0: float) -> void:
	if net_started:
		return
	net_started = true
	_clear_result_fx()   # flat camera + clean moods for the new duel
	draft_active = false
	net_am_host = lobby.is_host
	net_pending_start = -1
	net_remote_move = 0
	net_sent_move = 0
	net_last_aim = -999.0
	net_move_tank = null
	net_seed = seed_v
	if net_am_host:
		net_map_tex = menu.selected_map_tex()   # host picks the backdrop
	_apply_map_bg(net_map_tex)
	lobby.battle_running = true
	terrain.regenerate(seed_v)
	for t in tanks:
		t.queue_free()
	tanks.clear()
	turn_queue.clear()
	for c in effects.get_children():
		c.queue_free()
	_spawn_online()
	wind = wind0
	qi = 0
	round_num = 0
	charge = 0.0
	charging = false
	pending_result = -1
	menu.visible = false
	_music_context("match")
	hud.set_result_visible(false)
	hud.set_battle_visible(true)
	hud.set_brace_visual(false)
	hud.set_wind(wind)
	hud.show_message("MENONTON — saksikan pertarungan!" if net_spectator else "Pertarungan dimulai!", 1.5)
	_sfx("start")
	state = S.INTRO
	intro_timer = 1.5
	if net_am_host and not multiplayer.get_peers().is_empty():
		# tell every peer (guest AND spectators) to build the identical duel
		net_start.rpc(seed_v, net_host_scene, net_guest_scene, wind0, net_map_tex, net_hp)
	if net_am_host:
		_broadcast_viewers()   # spectators already in the room: show them on the eye badge


func _spawn_online() -> void:
	# both peers keep tanks[0] = host, tanks[1] = guest; the draft locked
	# these two scenes in before the battle was allowed to start
	var host_pick := net_host_scene
	var guest_pick := net_guest_scene
	if host_pick.is_empty():
		host_pick = menu.selected_scene()
	if guest_pick.is_empty():
		guest_pick = "res://scenes/tank_enemy.tscn"
	var h := _make_tank(host_pick)
	h.team = 0
	h.facing = 1
	h.max_hp = float(net_hp)   # the room's HP, same for both (hp = max in _ready)
	_place(h, 150.0)
	var g := _make_tank(guest_pick)
	g.team = 1
	g.facing = -1
	g.max_hp = float(net_hp)
	_place(g, 950.0)
	world.add_child(h)
	world.add_child(g)
	tanks = [h, g]
	turn_queue = tanks.duplicate()
	net_host_tank = h
	net_guest_tank = g
	# a spectator owns no tank: the HUD watches the host's side
	player = h if net_am_host or net_spectator else g


## Tear the duel down (disconnect / leave) and show the menu again.
func _net_end_battle() -> void:
	_set_game_paused(false)
	_clear_result_fx()
	_reset_spectator()
	_reset_draft()
	if not net_started:
		return
	net_started = false
	net_pending_start = -1
	net_guest_scene = ""
	net_host_scene = ""
	net_map_tex = ""
	net_remote_move = 0
	net_move_tank = null
	lobby.battle_running = false
	for t in tanks:
		t.queue_free()
	tanks.clear()
	turn_queue.clear()
	for c in effects.get_children():
		c.queue_free()
	net_host_tank = null
	net_guest_tank = null
	hud.set_battle_visible(false)
	hud.set_result_visible(false)
	menu.visible = true
	state = S.MENU


## RESULT screen: leave the room instead of reloading the scene (a reload
## would kill the connection of whoever is still in the room).
func _net_quit_to_online() -> void:
	room_meta.clear()
	_clear_stay()
	lobby.leave_room()
	_net_end_battle()
	menu.show_screen("online")
	menu.set_online_error("")


# ------------------------------------------------------------ draft phase
# Host-authoritative pre-match phase: both players pick (and may change) their
# tank freely - a tank held by one player is unavailable to the other - then
# each presses READY.
# The duel starts the moment both players are ready - spectators never
# take part (my_seat < 0), so player counts, turns and controls are
# untouched by anything in this section.

## Open the draft for the two players (host only).
func _draft_begin() -> void:
	if draft_active or net_started:
		return
	_reset_draft()
	_clear_stay()
	draft_active = true
	_draft_broadcast()


## Host: apply one pick request (a local click or a guest's RPC).
func _draft_apply_pick(seat: int, idx: int) -> void:
	if _draft_host_pick(seat, idx):
		draft_note = ""
	else:
		draft_note = "Your opponent is already using that tank"
	_draft_broadcast()


## Host: apply one ready request; starts the duel when BOTH are ready.
func _draft_apply_ready(seat: int, flag: bool) -> void:
	if not _draft_host_ready(seat, flag):
		draft_note = "Lock a tank in before you're ready"
		_draft_broadcast()
		return
	draft_note = ""
	if draft_ready[0] and draft_ready[1]:
		_draft_start_battle()   # no manual START: ready x2 begins the match
	else:
		_draft_broadcast()


## Draft rule: free choice.  Either player may pick any tank at any time and change
## it as often as they like; the only limit is that the two players can't hold the
## same tank.  Changing the pick cancels that player's READY.
func _draft_host_pick(seat: int, idx: int) -> bool:
	if not draft_active or net_started:
		return false
	if seat < 0 or seat > 1:
		return false
	if idx < 0 or idx >= MainMenu.TANK_SCENES.size():
		return false
	var scene := String(MainMenu.TANK_SCENES[idx])
	if String(draft_picks[1 - seat]) == scene:
		return false   # the opponent is using this tank right now
	if String(draft_picks[seat]) == scene:
		return true    # already ours: nothing changes, READY stays
	draft_picks[seat] = scene
	draft_ready[seat] = false   # a new tank means you must confirm again
	return true


## Draft rule: you can only ready up with a locked tank.
func _draft_host_ready(seat: int, flag: bool) -> bool:
	if not draft_active or net_started:
		return false
	if seat < 0 or seat > 1:
		return false
	if String(draft_picks[seat]).is_empty():
		return false
	draft_ready[seat] = flag
	return true


## Push the state to the local screen and, if anyone is connected, the peers.
func _draft_broadcast() -> void:
	if not lobby.is_host:
		return
	_draft_refresh()
	if multiplayer.get_peers().is_empty():
		return
	draft_sync.rpc(draft_picks[0], draft_picks[1],
		draft_ready[0], draft_ready[1], draft_turn, draft_note, net_hp)


func _draft_refresh() -> void:
	if not draft_active:
		return
	menu.set_draft_hp(net_hp)
	menu.set_draft(draft_picks, draft_ready, draft_turn, my_seat, draft_note)


## Both players are READY: lock the scenes in and start the duel.
func _draft_start_battle() -> void:
	if not draft_active:
		return
	net_host_scene = String(draft_picks[0])
	net_guest_scene = String(draft_picks[1])
	draft_active = false
	draft_picks = ["", ""]
	draft_ready = [false, false]
	menu.show_screen("room")   # the battle hides the menu a moment later
	_room_start_battle()


## Menu: a draft tank card was clicked.
func _on_draft_pick(idx: int) -> void:
	if not draft_active or net_started:
		return
	if lobby.is_host:
		_draft_apply_pick(my_seat, idx)
	elif lobby.state == OnlineLobby.St.JOINED:
		draft_pick_req.rpc(idx)


## Menu: the READY button toggled.
func _on_draft_ready(flag: bool) -> void:
	if not draft_active or net_started:
		return
	if lobby.is_host:
		_draft_apply_ready(my_seat, flag)
	elif lobby.state == OnlineLobby.St.JOINED:
		draft_ready_req.rpc(flag)


## IRONCLAD_ONLINE_TEST: play the draft unattended - pick the first tank
## the opponent hasn't locked, then ready up.  Throttled by draft_auto_t.
func _draft_auto_step() -> void:
	if my_seat < 0 or my_seat > 1:
		return
	var seat := my_seat
	if String(draft_picks[seat]).is_empty():
		for i in MainMenu.TANK_SCENES.size():
			var scene := String(MainMenu.TANK_SCENES[i])
			if draft_picks.has(scene):
				continue
			if lobby.is_host:
				_draft_apply_pick(seat, i)
			else:
				draft_pick_req.rpc(i)
			return
	if not bool(draft_ready[seat]):
		if lobby.is_host:
			_draft_apply_ready(seat, true)
		else:
			draft_ready_req.rpc(true)


# ------------------------------------------------------- online rpc layer
# Host authority: inputs flow player->player, results flow host->everyone.
# Inputs and shots are broadcast with rpc() so any connected spectator
# sees them too; receivers derive the owner from the sender id (1 = host).

@rpc("any_peer", "call_remote", "reliable")
func room_auth(intent: String, pin: String, scene: String) -> void:
	# client -> host: ask for a seat.  intent is PLAY (a duel slot) or
	# SPECTATE (a viewer); a private room checks the PIN first and keeps
	# the connection open on failure so the client can retype it.
	if not lobby.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if sender <= 1:
		return
	if not lobby.pin_ok(pin):
		room_verdict.rpc_id(sender, false,
			"BAD_PIN" if not pin.is_empty() else "PIN", -1)
		return
	if intent == "SPECTATE":
		if lobby.spectator_count() >= OnlineLobby.MAX_SPECTATORS:
			room_verdict.rpc_id(sender, false, "SPEC_FULL", -1)   # viewer slots are taken
			return
		peer_seats[sender] = -1
		lobby.assign_seat(sender, -1)
		room_verdict.rpc_id(sender, true, "", -1)
		if net_started and pending_result < 0:
			# mid-duel: hand over the seed, the tanks and the live turn
			net_start.rpc_id(sender, net_seed, net_host_scene, net_guest_scene,
				wind, net_map_tex, net_hp)
			net_turn.rpc_id(sender,
				(qi - 1 + turn_queue.size()) % turn_queue.size(),
				wind, round_num, _net_snap())
			if game_paused:
				net_pause.rpc_id(sender, true)   # joined while the host had it paused
		elif not draft_active:
			menu.set_room_status("Spectator joined")
		_broadcast_viewers()   # the eye badge counts every viewer, live
		return
	# ---- PLAY
	if net_started:
		room_verdict.rpc_id(sender, false, "BATTLE", -1)
		return
	if lobby.seat1_taken():
		room_verdict.rpc_id(sender, false, "FULL", -1)
		return
	peer_seats[sender] = 1
	lobby.assign_seat(sender, 1)
	if not scene.is_empty():
		net_guest_scene = scene   # fallback only; the draft locks the real pick
	room_verdict.rpc_id(sender, true, "", 1)
	# the room's settings travel with the seat: if the host leaves, this player re-opens
	# the same room (same map / HP / type / PIN) instead of being thrown out
	room_info.rpc_id(sender, lobby.room_map, lobby.room_type, lobby.room_name, net_hp, lobby.room_pin)
	menu.set_room_status("Opponent joined!")
	menu.set_room_players(2)
	_broadcast_viewers()   # tell the new player how many are watching
	_draft_begin()   # both players are in: open the draft phase


@rpc("any_peer", "call_remote", "reliable")
func room_verdict(ok: bool, reason: String, seat: int) -> void:
	# host -> client: here is your seat, or why you don't get one (yet)
	if not _net_from_host() or lobby.is_host:
		return
	if ok:
		my_seat = seat
		pending_pin = ""
		if seat < 0:
			net_spectator = true
			menu.set_room_status("Connected!")
			menu.set_room_hint("SPECTATING — you are watching this room.")
		else:
			net_spectator = false
			menu.set_room_status("Connected!")
			menu.set_room_hint("Pick your tank and press READY.")
		return
	match reason:
		"PIN", "BAD_PIN":
			# private room: stay connected and ask for the PIN
			menu.show_pin_prompt(lobby.code, pending_intent, true, "")
			menu.set_pin_error("Wrong room PIN — try again." if reason == "BAD_PIN" \
				else "This room is private — enter its room PIN.")
		"FULL":
			_room_reject("Room is full — spectate instead")
		"SPEC_FULL":
			_room_reject("Spectator slots are full (%d/%d)" % [OnlineLobby.MAX_SPECTATORS, OnlineLobby.MAX_SPECTATORS])
		"BATTLE":
			_room_reject("The battle already started — use SPECTATE")
		_:
			_room_reject(reason if not reason.is_empty() \
				else "Couldn't join that room")


## Rejected by the host: drop the connection and land on the room list.
func _room_reject(msg: String) -> void:
	lobby.leave_room()
	menu.show_screen("online")
	menu.set_online_error(msg)


@rpc("any_peer", "call_remote", "reliable")
func room_info(map_i: int, rtype: String, rname: String, hp: int, pin: String) -> void:
	# host -> seated player: the room's settings (kept so the room survives the host leaving)
	if not _net_from_host() or lobby.is_host:
		return
	room_meta = {"map": map_i, "type": rtype, "name": rname, "hp": _valid_hp(hp), "pin": pin}
	net_hp = _valid_hp(hp)


@rpc("any_peer", "call_remote", "reliable")
func room_stay() -> void:
	# player -> host: "I'm staying in the room after the duel"
	if not lobby.is_host:
		return
	var sender := multiplayer.get_remote_sender_id()
	if int(peer_seats.get(sender, -2)) != 1:
		return   # only the duel opponent takes part in the rematch handshake
	stay_flags[sender] = true
	if net_started and state == S.RESULT:
		hud.show_message("Lawan memilih tetap di ruangan", 2.5)
	_host_stay_check()


@rpc("any_peer", "call_remote", "reliable")
func draft_pick_req(idx: int) -> void:
	# client -> host: request tank `idx` (turn + duplicate rules live here)
	if not lobby.is_host or net_started:
		return
	var seat := _seat_of_sender()
	if seat < 0:
		return   # spectators (and unknown peers) never draft
	_draft_apply_pick(seat, idx)


@rpc("any_peer", "call_remote", "reliable")
func draft_ready_req(flag: bool) -> void:
	# client -> host: ready / un-ready; the match starts on the host when
	# BOTH players are ready
	if not lobby.is_host or net_started:
		return
	var seat := _seat_of_sender()
	if seat < 0:
		return   # spectators never ready up
	_draft_apply_ready(seat, flag)


@rpc("any_peer", "call_remote", "reliable")
func draft_sync(p0: String, p1: String, r0: bool, r1: bool, turn: int, note: String, hp: int) -> void:
	# host -> everyone: the authoritative draft state (real-time for both
	# players, read-only for a spectator)
	if not _net_from_host() or net_started:
		return
	draft_picks = [p0, p1]
	draft_ready = [r0, r1]
	draft_turn = turn
	draft_note = note
	net_hp = _valid_hp(hp)
	draft_active = true
	if my_seat < 0:
		return   # spectators watch from the waiting room; they never draft
	_draft_refresh()


## Sender's seat: 0 for the host, 1/-1 from the booked seats, -2 unknown.
func _seat_of_sender() -> int:
	var id := multiplayer.get_remote_sender_id()
	if id == 1:
		return 0
	return int(peer_seats.get(id, -2))


@rpc("any_peer", "call_remote", "reliable")
func net_start(seed_v: int, host_scene: String, guest_scene: String, wind0: float, map_tex: String, hp: int) -> void:
	# host -> guest: build the same duel (same map backdrop too)
	if not _net_from_host():
		return
	if net_started:
		if state != S.RESULT:
			return
		_net_back_to_room()   # still looking at the last result: the new round replaces it
	net_host_scene = host_scene
	net_guest_scene = guest_scene
	net_map_tex = map_tex
	net_hp = _valid_hp(hp)
	_begin_online_battle(seed_v, wind0)


@rpc("any_peer", "call_remote", "reliable")
func net_turn(idx: int, wind_v: float, round_v: int, snap: Dictionary) -> void:
	# host -> guest: begin the turn of tanks[idx]
	if not _net_from_host() or net_started and net_am_host:
		return
	if not net_started or pending_result >= 0:
		return
	if idx < 0 or idx >= turn_queue.size():
		return
	qi = (idx + 1) % turn_queue.size()
	round_num = round_v
	wind = wind_v
	hud.set_wind(wind)
	_net_apply_snap(snap)
	_begin_turn(turn_queue[idx])


@rpc("any_peer", "call_remote", "reliable")
func net_input(kind: String, value: float) -> void:
	# either direction: the sender already applied it locally
	if not net_started:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _net_sender_is_player(sender):
		return   # a viewer's packet
	var tank: Tank = net_host_tank if sender == 1 else net_guest_tank
	if tank == null:
		return
	match kind:
		"move":
			# the owner of that tank is driving it right now
			net_remote_move = int(value)
			net_move_tank = tank
		"aim":
			if tank.alive:
				tank.angle_deg = clampf(value, 1.0, 89.0)
		"brace":
			if tank.alive:
				tank.braced = true
				if state == S.ENEMY:
					state = S.WAIT
					between_timer = 0.4
					net_remote_move = 0
					net_move_tank = null


@rpc("any_peer", "call_remote", "reliable")
func net_fire(idx: int, pwr: float, snap: Dictionary) -> void:
	# either direction: only the peer that owns tanks[idx] may fire it
	if not net_started:
		return
	var sender := multiplayer.get_remote_sender_id()
	if not _net_sender_is_player(sender):
		return   # a viewer's packet
	if (sender == 1 and idx != 0) or (sender != 1 and idx != 1):
		return
	if state != S.ENEMY or idx < 0 or idx >= tanks.size():
		return
	_net_apply_snap(snap)
	var tank := tanks[idx] as Tank
	if tank == null or not tank.alive:
		return
	_fire(tank, pwr)


@rpc("any_peer", "call_remote", "reliable")
func net_explosion(pos: Vector2, dealt: Array, snap: Dictionary) -> void:
	# host -> guest: authoritative blast (our local shell sim may differ)
	if not _net_from_host() or net_started and net_am_host:
		return
	if not net_started or state != S.FLY:
		return
	for c in effects.get_children():
		if c is Shell:
			c.queue_free()
	_net_apply_explosion(pos, dealt, snap)
	state = S.WAIT
	between_timer = 1.0


@rpc("any_peer", "call_remote", "reliable")
func net_result(host_won: bool) -> void:
	# host -> guest: the duel is over
	if not _net_from_host() or net_started and net_am_host:
		return
	if not net_started:
		return
	pending_result = 0 if host_won else 1
	_show_result()


## Host: how many connected peers are watching (seat -1).
func _count_viewers() -> int:
	var n := 0
	for seat in peer_seats.values():
		if int(seat) == -1:
			n += 1
	return n


## Host: recount the viewers and tell every peer, so the eye badge stays live.
func _broadcast_viewers() -> void:
	if not lobby.is_host:
		return
	net_viewers = _count_viewers()
	menu.set_room_viewers(net_viewers)
	_sync_pause_menu()
	if not multiplayer.get_peers().is_empty():
		net_viewers_update.rpc(net_viewers)


@rpc("any_peer", "call_remote", "reliable")
func net_viewers_update(n: int) -> void:
	# host -> guest / viewers: the number of people watching changed
	if not _net_from_host() or lobby.is_host:
		return
	net_viewers = maxi(n, 0)
	menu.set_room_viewers(net_viewers)
	_sync_pause_menu()


## Only the two duelists may steer a tank: the host, or the peer holding seat 1.
## (Viewers are unlimited now, so never trust "any other sender" to be the guest.)
func _net_sender_is_player(sender: int) -> bool:
	if sender == 1:
		return true
	if net_am_host:
		return int(peer_seats.get(sender, -2)) == 1
	return false


@rpc("any_peer", "call_remote", "reliable")
func net_pause(on: bool) -> void:
	# host -> guest / viewer: the host paused or resumed the match
	if not _net_from_host() or not net_started or net_am_host:
		return
	_set_game_paused(on)


func _net_from_host() -> bool:
	return multiplayer.get_remote_sender_id() == 1


func _net_remote_tank() -> Tank:
	return net_guest_tank if net_am_host else net_host_tank


func _net_send(kind: String, value: float) -> void:
	if not net_started:
		return
	# broadcast: the host applies it, and so does any connected spectator
	net_input.rpc(kind, value)


func _net_send_aim(force := false) -> void:
	if not net_started or player == null:
		return
	if not force and is_equal_approx(player.angle_deg, net_last_aim):
		return
	var now := Time.get_ticks_msec() / 1000.0
	if not force and now - net_aim_t < 0.1:
		return   # mouse motion is chatty: throttle to 10 Hz
	net_aim_t = now
	net_last_aim = player.angle_deg
	_net_send("aim", player.angle_deg)


## Compact world state so both peers converge at every turn/fire boundary.
func _net_snap() -> Dictionary:
	var pos := []
	var ang := []
	var fu := []
	var hp := []
	var al := []
	for t in tanks:
		var tk := t as Tank
		pos.append(tk.position)
		ang.append(tk.angle_deg)
		fu.append(tk.fuel)
		hp.append(tk.hp)
		al.append(tk.alive)
	return {"p": pos, "a": ang, "f": fu, "h": hp, "l": al}


func _net_apply_snap(snap: Dictionary) -> void:
	if not snap.has("p"):
		return
	var pos: Array = snap["p"]
	var ang: Array = snap["a"]
	var fu: Array = snap["f"]
	var hp: Array = snap["h"]
	var al: Array = snap["l"]
	for i in tanks.size():
		if i >= pos.size():
			break
		var tk := tanks[i] as Tank
		tk.position = pos[i]
		tk.angle_deg = ang[i]
		tk.fuel = fu[i]
		tk.sync_state(hp[i], al[i])


## Guest-side explosion: local visuals + host-authoritative damage.
func _net_apply_explosion(pos: Vector2, dealt: Array, snap: Dictionary) -> void:
	terrain.carve_crater(pos, 36.0)
	var e := FxExplosion.new()
	e.position = pos
	effects.add_child(e)
	_shake(9.0, 0.35)
	for i in tanks.size():
		var tk := tanks[i] as Tank
		var dmg := float(dealt[i]) if i < dealt.size() else 0.0
		if dmg >= 1.0 and tk.alive:
			_float_text(tk.position + Vector2(0, -30), str(int(round(dmg))), Color(1.0, 0.85, 0.3))
		if not tk.alive:
			continue
		var d := tk.position.distance_to(pos)
		if d > 100.0:
			continue
		var dir := tk.position - pos
		if dir.length() < 1.0:
			dir = Vector2.UP
		var force := (1.0 - d / 100.0) * 250.0
		tk.apply_knock(dir.normalized() * force + Vector2.UP * force * 0.45)
	_net_apply_snap(snap)
	hud.set_turn_order(tanks, _current_active())
	hud.refresh_order(tanks, _current_active())


## IRONCLAD_ONLINE_TEST: pick a solved shot at the opponent and take it.
func _net_auto_fire() -> void:
	if state != S.PLAY or not player.alive:
		return
	var target := _net_remote_tank()
	if target == null or not target.alive:
		return
	var sol := _ai_solve(player, target, false)
	player.angle_deg = float(sol["angle"])
	hud.set_angle(player.angle_deg)
	net_last_aim = -999.0
	_net_send_aim(true)
	_fire_and_send(player, float(sol["power"]))


func _make_tank(path: String) -> Tank:
	# stats + animations live in the .tscn; only runtime data is set here
	var t := (load(path) as PackedScene).instantiate() as Tank
	t.terrain = terrain
	return t


func _spawn_units() -> void:
	# player tank comes from the picker on the campaign screen; the enemy
	# scenes bake team=1/facing=-1, so re-home them before _ready() runs
	player = _make_tank(menu.selected_scene())
	player.team = 0
	player.facing = 1
	player.max_hp += up_hp          # roguelite hull upgrade (hp = max in _ready)
	player.fuel_use = up_fuel
	_place(player, 150.0)
	world.add_child(player)
	tanks.append(player)

	# roguelite: more enemies as the run goes on, and beefier ones
	var count := 2
	var hmult := 1.0
	if run_active:
		count = 2 if run_battle <= 2 else 3
		hmult = 1.0 + 0.3 * float(run_battle - 1)
	var kinds := [
		# dedicated foe scenes: identical art/anim, HP stays 60-80 (the
		# selectable tank scenes are the player-side 120 HP variants)
		"res://scenes/tank_foe1.tscn",
		"res://scenes/tank_foe2.tscn",
		"res://scenes/tank_foe3.tscn",
	]
	var xs := [560.0, 950.0, 760.0]
	for i in count:
		var e := _make_tank(kinds[i])
		e.max_hp *= hmult
		_place(e, xs[i])
		world.add_child(e)
		tanks.append(e)


func _place(t: Tank, x: float) -> void:
	t.position = Vector2(x, terrain.ground_y(x) - t.hull_h * 0.5)


## Play a sound effect through the Sfx autoload (silently skipped where it is absent).
func _music_context(ctx: String) -> void:
	var aud := get_node_or_null("/root/AudioSettings")
	if aud:
		aud.set_context(ctx)


func _sfx(sound: String) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx:
		sfx.play(sound)


func _start_battle() -> void:
	_set_game_paused(false)
	_clear_result_fx()   # any leftover camera zoom / moods from the last match
	_music_context("match")
	_apply_map_bg("")   # campaign: the map picked on the menu screen
	for t in tanks:
		t.queue_free()
	tanks.clear()
	turn_queue.clear()
	for c in effects.get_children():
		c.queue_free()
	if run_active:
		terrain.regenerate(randi())   # fresh map every roguelite battle
	_spawn_units()
	turn_queue = tanks.duplicate()
	qi = 0
	round_num = 0
	wind = float(randi_range(-10, 10))
	charge = 0.0
	charging = false
	pending_result = -1
	menu.visible = false
	hud.set_result_visible(false)
	hud.set_battle_visible(true)
	hud.set_brace_visual(false)
	hud.set_wind(wind)
	hud.show_message("Pertarungan dimulai!", 1.2)
	_sfx("start")
	state = S.INTRO
	intro_timer = 1.5


# ------------------------------------------------------------- roguelite run

## Campaign button: start a fresh run at battle 1 with no upgrades.
func _start_run() -> void:
	run_active = true
	run_battle = 1
	up_damage = 1.0
	up_fuel = 1.0
	up_hp = 0.0
	up_charge = 1.0
	pending_picks = []
	_start_battle()


## Victory: hide the result, show three random upgrade cards.
func _show_upgrades() -> void:
	_clear_result_fx()
	var pool := [
		{"id": "damage", "name": "HEAVY SHELLS", "desc": "+25% damage from your shells"},
		{"id": "fuel", "name": "ECONOMY ENGINE", "desc": "-35% fuel used while driving"},
		{"id": "hp", "name": "REINFORCED HULL", "desc": "+30 maximum hull HP"},
		{"id": "charge", "name": "QUICK LOADER", "desc": "+30% shot charge speed"},
	]
	pool.shuffle()
	pending_picks = pool.slice(0, 3)
	hud.set_result_visible(false)
	hud.set_battle_visible(false)
	menu.visible = true
	menu.show_upgrade(pending_picks, run_battle)


## Card picked: apply it and roll into the next, harder battle.
func _on_upgrade_pick(idx: int) -> void:
	if menu.current != "upgrade" or idx < 0 or idx >= pending_picks.size():
		return
	match String(pending_picks[idx]["id"]):
		"damage":
			up_damage += 0.25
		"fuel":
			up_fuel = maxf(up_fuel * 0.65, 0.3)
		"hp":
			up_hp += 30.0
		"charge":
			up_charge += 0.3
	pending_picks = []
	run_battle += 1
	_start_battle()


## Defeat: record the run and land back on the campaign screen.
func _end_run() -> void:
	_clear_result_fx()
	_set_game_paused(false)
	menu.record_run(run_battle - 1)   # the battle that was just lost
	run_active = false
	pending_picks = []
	hud.set_result_visible(false)
	hud.set_battle_visible(false)
	state = S.MENU
	menu.visible = true
	menu.show_screen("campaign")


## RESULT button / R key: continue the run, quit online, or restart.
func _handle_restart() -> void:
	if run_active:
		if pending_result == 1:
			_show_upgrades()
		else:
			_end_run()
	elif net_started:
		_net_quit_to_online()
	else:
		get_tree().reload_current_scene()


func _next_turn() -> void:
	if net_started and not net_am_host:
		return   # guests only advance when the host says so
	if pending_result >= 0:
		if net_started and net_am_host:
			net_result.rpc(pending_result == 1)
		_show_result()
		return
	var t: Tank = turn_queue[qi]
	# wrecks don't get turns: walk past any dead tank in the queue
	var guard := 0
	while not t.alive and guard < turn_queue.size():
		qi = (qi + 1) % turn_queue.size()
		if qi == 0:
			round_num += 1
			wind = float(randi_range(-10, 10))
			hud.set_wind(wind)
		t = turn_queue[qi]
		guard += 1
	if not t.alive:
		# every tank is a wreck (unreachable in normal play): force a result
		pending_result = 0 if player != null and not player.alive else 1
		if net_started and net_am_host:
			net_result.rpc(pending_result == 1)
		_show_result()
		return
	qi = (qi + 1) % turn_queue.size()
	if qi == 0:
		round_num += 1
		wind = float(randi_range(-10, 10))
		hud.set_wind(wind)
	_begin_turn(t)
	if net_started and net_am_host:
		net_turn.rpc(turn_queue.find(t), wind, round_num, _net_snap())


func _begin_turn(t: Tank) -> void:
	if test_mode:
		print("TURN: ", t.display_name, " qi=", qi, " wind=", wind)
	if not t.alive:
		# wreck: hand the turn to the next tank instead of fighting a corpse
		state = S.WAIT
		between_timer = 0.3
		return
	if t.stunned:
		# campaign rule: a critically damaged enemy loses its next turn
		t.stunned = false
		hud.set_active(t)
		hud.set_turn_order(tanks, t)
		hud.show_message("%s STUNNED — giliran dilewati!" % t.display_name, 1.4)
		if test_mode:
			print("STUN: ", t.display_name)
		state = S.WAIT
		between_timer = 1.2
		return
	t.fuel = 100.0
	t.braced = false
	if t == player:
		hud.set_brace_visual(false)
	charge = 0.0
	charging = false
	turn_time = 20.0
	net_remote_move = 0
	net_sent_move = 0
	net_move_tank = null
	hud.set_active(t)
	hud.set_turn_order(tanks, t)
	hud.set_power(0)
	hud.set_fuel(player.fuel)
	hud.set_time(turn_time)
	hud.set_angle(t.angle_deg)
	if t == player and not net_spectator:
		state = S.PLAY
		hud.show_message("Giliran Anda!", 0.9)
		if test_mode:
			test_auto_timer = 0.8
		if net_auto:
			net_auto_t = 1.2
	else:
		state = S.ENEMY
		ai_shooter = t
		ai_target = player
		ai_stage = 0
		ai_timer = 0.7
		ai_power = 0.0
		t.facing = 1 if player.position.x > t.position.x else -1
		hud.show_message("MENONTON: giliran %s" % t.display_name if net_spectator \
			else "Giliran %s" % t.display_name, 0.9)


func _fire(tank: Tank, pwr: float) -> void:
	if tank == null or not tank.alive:
		# a wreck can't shoot; move the duel along instead of stalling
		if state == S.PLAY or state == S.ENEMY:
			state = S.WAIT
			between_timer = 0.4
		return
	state = S.FLY
	charging = false
	last_shooter = tank
	tank.play_shoot()
	hud.set_power(pwr)
	var s := Shell.new()
	s.setup(tank.muzzle_pos(), tank.aim_dir(), pwr, wind, terrain, tanks, tank)
	effects.add_child(s)
	s.exploded.connect(_on_shell_exploded)


## Fire locally and, online, tell the peers to simulate the same shot.
func _fire_and_send(tank: Tank, pwr: float) -> void:
	_fire(tank, pwr)
	if not net_started:
		return
	var idx := tanks.find(tank)
	if idx < 0:
		return
	# broadcast (host or guest): receivers validate the owner from sender id
	net_fire.rpc(idx, pwr, _net_snap())


func _on_shell_exploded(pos: Vector2, hit_tank: Tank) -> void:
	if state != S.FLY:
		return
	if net_started and not net_am_host:
		return   # the host's net_explosion broadcast decides everything
	var dealt := _apply_explosion(pos, hit_tank)
	if not player.alive:
		pending_result = 0
	else:
		var all_enemies_dead := true
		for t in tanks:
			var tk := t as Tank
			if tk.alive and tk.team == 1:
				all_enemies_dead = false
				break
		if all_enemies_dead:
			pending_result = 1
	if test_mode:
		print("BOOM at ", pos, " pending=", pending_result)
	if net_started and net_am_host:
		net_explosion.rpc(pos, dealt, _net_snap())
	state = S.WAIT
	between_timer = 1.0


## Campaign / host: compute the blast, apply it, return damage per tank.
func _apply_explosion(pos: Vector2, direct: Tank) -> Array:
	terrain.carve_crater(pos, 36.0)
	var e := FxExplosion.new()
	e.position = pos
	effects.add_child(e)
	_shake(9.0, 0.35)
	var dealt := []
	dealt.resize(tanks.size())
	dealt.fill(0.0)
	for i in tanks.size():
		var tk := tanks[i] as Tank
		if not tk.alive:
			continue
		var d := tk.position.distance_to(pos)
		if d > 100.0:
			continue
		var raw := lerpf(46.0, 8.0, d / 100.0)
		if tk == direct:
			raw += 12.0
		if run_active and last_shooter == player:
			raw *= up_damage   # roguelite damage upgrade
		elif run_active:
			raw *= AI_DAMAGE_MULT   # campaign: enemy shells hit softer
		var dmg := tk.take_damage(raw)
		dealt[i] = dmg
		_maybe_stun(tk)
		if dmg >= 1.0:
			_float_text(tk.position + Vector2(0, -30), str(int(round(dmg))), Color(1.0, 0.85, 0.3))
		var dir := tk.position - pos
		if dir.length() < 1.0:
			dir = Vector2.UP
		var force := (1.0 - d / 100.0) * 250.0
		tk.apply_knock(dir.normalized() * force + Vector2.UP * force * 0.45)
	hud.set_turn_order(tanks, _current_active())
	hud.refresh_order(tanks, _current_active())
	return dealt


## Campaign rule: an enemy that ends a blast below half HP is critically
## damaged — it gets stunned and loses its next turn (refreshes on every
## qualifying hit). Online play stays out of it: stun isn't in the snapshots.
func _maybe_stun(tk: Tank) -> void:
	if net_started or tk == null or tk.team != 1 or not tk.alive:
		return
	if tk.hp < tk.max_hp * 0.5:
		var fresh := not tk.stunned
		tk.stunned = true
		if fresh:
			_float_text(tk.position + Vector2(0, -48), "STUN!", Color(0.6, 0.78, 1.0))


func _current_active() -> Tank:
	if state == S.FLY and last_shooter:
		return last_shooter
	if state == S.PLAY:
		return player
	if state == S.ENEMY:
		return ai_shooter
	if turn_queue.size() > 0:
		var idx := (qi - 1 + turn_queue.size()) % turn_queue.size()
		return turn_queue[idx]
	return player


func _float_text(pos: Vector2, text: String, col: Color) -> void:
	var l := Label.new()
	l.text = text
	l.modulate = col
	l.position = pos + Vector2(-24, 0)
	l.size = Vector2(48, 20)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	effects.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "position:y", l.position.y - 44, 0.8)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


func _show_result() -> void:
	state = S.RESULT
	lobby.battle_running = false   # the room list shows WAITING again
	if test_mode:
		print("RESULT: win=", pending_result == 1)
	# the splash art speaks for itself; a viewer has no side, so their splash
	# always celebrates the winner (the neutral BATTLE OVER stays as fallback text)
	hud.set_result(pending_result == 1 or net_spectator)
	if net_spectator:
		hud.set_result_text("BATTLE OVER", Color(0.72, 0.82, 1.0))
	hud.set_result_visible(true)
	if run_active:
		hud.set_restart_text("CONTINUE" if pending_result == 1 else "END RUN")
	elif net_started:
		hud.set_restart_text("LEAVE ROOM")
	else:
		hud.set_restart_text("PLAY AGAIN")
	hud.set_online_result(net_started and not run_active)   # online: STAY IN ROOM + LEAVE ROOM
	_begin_result_fx()   # camera fly-in + winner hop / loser sulk (before the panel fades)
	if not result_out.is_empty():
		var fio := FileAccess.open(result_out, FileAccess.WRITE)
		if fio:
			if net_spectator:
				fio.store_string("WATCH")
			else:
				fio.store_string("WIN" if pending_result == 1 else "LOSE")
			fio.close()
		# give the reliable rpcs a moment to flush before the process dies
		# (unless the e2e automation still has to press STAY / LEAVE here)
		if auto_result_act.is_empty():
			net_quit_t = 1.5
	if not auto_result_act.is_empty():
		auto_result_t = auto_result_delay   # the automation acts after the delay


## End-of-match flourish: every tank takes a mood (alive = hopping winner,
## wreck = sulking loser) and the camera eases onto the tank the splash is
## about — the winner on VICTORY, the loser on DEFEAT.  Purely visual: the
## result panel fades in a beat later so the player sees the tanks first.
func _begin_result_fx() -> void:
	for t in tanks:
		var tk := t as Tank
		if tk == null:
			continue
		if tk.alive:
			tk.play_happy()
		else:
			tk.play_sad()
	var focus := _result_focus()
	if focus == null:
		return
	# start from the flat stage view, then fly in over ~1.1 s
	var vp := get_viewport().get_visible_rect().size
	var off := Vector2(maxf((vp.x - 1152.0) * 0.5, 0.0), maxf((vp.y - 648.0) * 0.5, 0.0))
	cam_on = true
	cam_zoom = 1.0
	cam_focus = vp * 0.5 - off
	if _cam_tween:
		_cam_tween.kill()
	_cam_tween = create_tween()
	_cam_tween.set_parallel(true)
	_cam_tween.tween_property(self, "cam_focus", focus.position, 1.1) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_cam_tween.tween_property(self, "cam_zoom", RESULT_ZOOM, 1.1) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## The tank the result camera lands on: participants always watch their own
## hull (they are the winner when the splash says VICTORY, the loser when it
## says DEFEAT), spectators fly to whoever is still standing.
func _result_focus() -> Tank:
	if player != null and not net_spectator:
		return player
	for t in tanks:
		var tk := t as Tank
		if tk != null and tk.alive:
			return tk
	for t in tanks:
		var tk := t as Tank
		if tk != null:
			return tk
	return null


## Leave the result screen: flat camera again, moods off.
func _clear_result_fx() -> void:
	if _cam_tween:
		_cam_tween.kill()
		_cam_tween = null
	cam_on = false
	cam_zoom = 1.0
	if stage_fit:
		stage_fit.clear_camera()
	for t in tanks:
		var tk := t as Tank
		if tk != null:
			tk.clear_mood()


func _charge_start() -> void:
	if state != S.PLAY or charging:
		return
	if net_started and net_spectator:
		return   # viewers don't shoot
	charging = true
	charge = 0.0


func _charge_release() -> void:
	if state != S.PLAY or not charging:
		return
	charging = false
	if charge >= 8.0:
		_fire_and_send(player, charge)
	else:
		charge = 0.0
		hud.set_power(0)


func _brace() -> void:
	if state != S.PLAY:
		return
	if net_started and net_spectator:
		return
	player.braced = true
	hud.set_brace_visual(true)
	hud.show_message("Pertahanan aktif!", 0.7)
	state = S.WAIT
	between_timer = 0.4
	if net_started:
		_net_send("brace", 0.0)


func _unhandled_input(event: InputEvent) -> void:
	# --- touch aiming: a finger that lands on the battlefield (no control
	# consumed it) swings the barrel while it drags.  Raw InputEventScreen*
	# is used on purpose: mouse emulation only ever maps ONE touch, so this
	# keeps working while another finger holds FIRE.
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _aim_touch < 0 and _drag_aim_allowed():
				_aim_touch = st.index
		elif st.index == _aim_touch:
			_aim_touch = -1
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _aim_touch:
			if not _drag_aim_allowed():
				_aim_touch = -1
			else:
				player.adjust_angle(-sd.relative.y * TOUCH_AIM_DEG)
				hud.set_angle(player.angle_deg)
				if net_started:
					_net_send_aim()
	if pause_menu and pause_menu.is_open():
		return   # the battle menu has the floor
	var watching := net_started and net_spectator
	if event.is_action_pressed("fire"):
		_charge_start()
	elif event.is_action_released("fire"):
		_charge_release()
	elif event.is_action_pressed("brace"):
		_brace()
	elif event.is_action_pressed("restart"):
		if state == S.RESULT:
			if net_started and not run_active:
				_on_stay_pressed()   # R = the harmless choice online: stay in the room
			else:
				_handle_restart()
	elif event is InputEventMouseMotion:
		if touch_ui:
			pass   # emulated from the aiming finger; the raw drag above did it
		elif state == S.PLAY and not watching:
			player.set_aim_toward(get_global_mouse_position())
			if net_started:
				_net_send_aim()
	elif event is InputEventMouseButton:
		if touch_ui:
			pass   # on touch, firing belongs to the FIRE button only
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_charge_start()
			else:
				_charge_release()


## Touch aiming only moves the barrel while it is actually our live turn.
func _drag_aim_allowed() -> bool:
	if player == null or not player.alive or state != S.PLAY:
		return false
	if net_started and net_spectator:
		return false
	return not (pause_menu and pause_menu.is_open())


func _shake(amp: float, dur: float) -> void:
	shake_amp = amp
	shake_t = dur


func _ai_solve(shooter: Tank, target: Tank, jitter := true, jitter_scale := 1.0) -> Dictionary:
	var origin := shooter.muzzle_pos()
	var tgt := target.position
	var best_angle := 45.0
	var best_power := 70.0
	var best_score := INF
	for power in range(40, 101, 5):
		var speed := Shell.MAX_SPEED * (0.35 + 0.65 * power / 100.0)
		for angle in range(2, 89, 4):
			var a := deg_to_rad(float(angle))
			var dir := Vector2(cos(a) * shooter.facing, -sin(a))
			var pos := origin
			var vel := dir * speed
			var score := INF
			for step in 110:
				vel.y += Shell.GRAVITY * 0.045
				vel.x += wind * Shell.WIND_FACTOR * 0.045
				pos += vel * 0.045
				if pos.x < -30 or pos.x > 1182 or pos.y > 680 or pos.y < -350:
					break
				var dd := pos.distance_to(tgt)
				if dd < score:
					score = dd
				if dd < 16.0:
					score = 0.0
					break
				var px := int(pos.x)
				var py := int(pos.y)
				if px >= 0 and px < Terrain.W and py >= 0 and py < Terrain.H:
					if terrain.is_solid(px, py):
						break
			if score < best_score:
				best_score = score
				best_angle = float(angle)
				best_power = float(power)
	if jitter:
		# Accuracy: _ai_accuracy() of the shots are thrown close (likely hit), the
		# rest are deliberately wide so the AI is never a laser. The wide miss is
		# not scaled by jitter_scale; accuracy itself grows with the stage.
		if randf() < _ai_accuracy():
			best_angle += randf_range(-1.8, 1.8) * jitter_scale
			best_power += randf_range(-2.5, 2.5) * jitter_scale
		else:
			var sg := 1.0 if randf() < 0.5 else -1.0
			best_angle += sg * randf_range(9.0, 18.0)
			best_power += sg * randf_range(14.0, 26.0)
	return {"angle": clampf(best_angle, 1.0, 89.0), "power": clampf(best_power, 15.0, 100.0)}


## Share of enemy shots that are aimed close: 55% on stage 1, +2% per stage,
## capped at the old 70% ceiling.  (Outside a campaign run, e.g. the test
## harness, stage 1 applies.)
func _ai_accuracy() -> float:
	if not run_active:
		return AI_ACCURACY_BASE
	return minf(AI_ACCURACY_BASE + AI_ACCURACY_PER_STAGE * float(run_battle - 1), AI_ACCURACY_MAX)


## Roguelite difficulty: the AI aims a bit truer as the run progresses
## (only the tight-group spread shrinks; the wide-miss band is fixed).
func _ai_jitter_scale() -> float:
	if not run_active:
		return 1.0
	return maxf(0.6, 1.0 - 0.1 * float(run_battle - 1))


func _ai_tick(delta: float) -> void:
	if ai_shooter == null or not ai_shooter.alive:
		# the shooter was finished off mid-turn: pass the turn on
		state = S.WAIT
		between_timer = 0.4
		return
	ai_timer -= delta
	match ai_stage:
		0:
			if ai_timer <= 0.0:
				ai_solution = _ai_solve(ai_shooter, ai_target, true, _ai_jitter_scale())
				ai_shooter.angle_deg = ai_solution["angle"]
				hud.set_angle(ai_shooter.angle_deg)
				ai_stage = 1
				ai_timer = 0.7
				ai_power = 0.0
		1:
			var sp: float = ai_solution["power"]
			var k := 1.0 - maxf(ai_timer, 0.0) / 0.7
			ai_power = sp * clampf(k, 0.0, 1.0)
			hud.set_power(ai_power)
			if ai_timer <= 0.0:
				ai_stage = 2
				ai_timer = 0.15
		2:
			if ai_timer <= 0.0:
				_fire(ai_shooter, ai_solution["power"])


func _handle_player_input(delta: float) -> void:
	if pause_menu and pause_menu.is_open():
		return
	var dir := 0
	if Input.is_action_pressed("move_left") or move_held == -1:
		dir = -1
	elif Input.is_action_pressed("move_right") or move_held == 1:
		dir = 1
	if dir != 0:
		if player.try_move(dir, delta):
			hud.set_fuel(player.fuel)
	if Input.is_action_pressed("aim_up"):
		player.adjust_angle(55.0 * delta)
		hud.set_angle(player.angle_deg)
	elif Input.is_action_pressed("aim_down"):
		player.adjust_angle(-55.0 * delta)
		hud.set_angle(player.angle_deg)
	if aim_held != 0:
		player.adjust_angle(-aim_held * 55.0 * delta)
		hud.set_angle(player.angle_deg)
	if charging:
		# slower fill: a full charge takes ~1.7 s instead of ~0.95 s
		charge = minf(charge + 60.0 * up_charge * delta, 100.0)
		hud.set_power(charge)
	if net_started:
		if dir != net_sent_move:
			net_sent_move = dir
			_net_send("move", float(dir))
		_net_send_aim()


func _process(delta: float) -> void:
	# online test automation: create/join/spectate once the multiplayer is live
	if net_auto and not net_auto_kicked:
		net_auto_kicked = true
		var role := OS.get_environment("IRONCLAD_ONLINE_ROLE")
		if role == "host":
			_room_create()
		elif role == "guest":
			var rc := OS.get_environment("IRONCLAD_ROOM_CODE")
			if not rc.is_empty():
				_room_join(rc)
		elif role == "spectate":
			var sc := OS.get_environment("IRONCLAD_ROOM_CODE")
			if not sc.is_empty():
				_room_join_spectate(sc)
			else:
				# no code given: find the room through the LAN list
				_net_scan_join = true
				_net_scan_t = 0.0
				lobby.start_scan()

	# spectate test: join the first room the scan turns up
	if _net_scan_join:
		_net_scan_t += delta
		var found := lobby.get_rooms()
		if not found.is_empty():
			_net_scan_join = false
			_room_join_spectate(String(found[0]["code"]))
		elif not lobby.is_scanning() and _net_scan_t < 15.0:
			lobby.start_scan()   # keep looking until something shows up
		elif _net_scan_t >= 15.0:
			_net_scan_join = false
			menu.set_online_error("No rooms found on this network")

	# test result written in _show_result: let the rpcs flush, then exit
	if net_quit_t > 0.0:
		net_quit_t -= delta
		if net_quit_t <= 0.0:
			get_tree().quit()

	# e2e automation: the host drops the room at a chosen phase (0.5 s after
	# the phase is reached, so the seat/settings rpcs have landed first)
	if not auto_drop_at.is_empty():
		if _auto_drop_ready():
			auto_drop_t -= delta
			if auto_drop_t <= 0.0:
				print("TEST_DROP ", auto_drop_at)
				auto_drop_at = ""
				lobby.leave_room()
				net_quit_t = 2.0   # our part is done: give the disconnect time to land, then exit
		else:
			auto_drop_t = 0.5

	# e2e automation: this player takes the LEAVE path out of the live duel
	if not auto_quit_at.is_empty() and _auto_quit_ready():
		print("TEST_QUIT ", auto_quit_at)
		auto_quit_at = ""
		_net_quit_to_online()
		net_quit_t = 2.0   # our part is done: let the host notice, then exit

	# e2e automation: press STAY / LEAVE on the online result screen
	if auto_result_t >= 0.0 and state == S.RESULT:
		auto_result_t -= delta
		if auto_result_t <= 0.0:
			auto_result_t = -1.0
			var act := auto_result_act
			auto_result_act = ""
			print("TEST_ACT ", act)
			match act:
				"leave":
					_handle_restart()
					net_quit_t = 3.0   # leaving: watch the disconnect, then exit
				"stay_r":
					# the real R key path: _unhandled_input maps R to STAY online
					var ev := InputEventKey.new()
					ev.physical_keycode = KEY_R
					ev.pressed = true
					Input.parse_input_event(ev)
					auto_stay_done = true
				_:
					_on_stay_pressed()
					auto_stay_done = true

	# e2e automation: report how the STAY handshake ended
	if auto_watch == "stayer" and auto_stay_done:
		if draft_active:
			_auto_report("TEST_STAY_REMATCH", "REMATCH")   # both stayed: fresh draft
		elif lobby.is_host and state == S.MENU and menu.current == "room" \
				and _player_peer() == 0:
			_auto_report("TEST_STAY_ALONE", "ALONE")       # opponent left: we kept the room

	# online test automation: play the draft (pick + ready) unattended
	# (frozen while the e2e wants to drop the host OUT of the draft)
	if net_auto and draft_active and not net_started and auto_drop_at != "draft":
		draft_auto_t -= delta
		if draft_auto_t <= 0.0:
			draft_auto_t = 0.3
			_draft_auto_step()

	_sync_pause_menu()

	# screen shake
	if shake_t > 0.0:
		shake_t -= delta
		var k := shake_amp * maxf(shake_t, 0.0) / 0.35
		world.position = Vector2(randf_range(-k, k), randf_range(-k, k))
		if shake_t <= 0.0:
			world.position = Vector2.ZERO

	# result camera: keep world + backdrop locked on the focus tank
	if cam_on:
		stage_fit.set_camera(cam_zoom, cam_focus)

	# keep order panel HP fresh
	if state != S.MENU and state != S.RESULT:
		hud.refresh_order(tanks, _current_active())
		if player:
			hud.set_active(_current_active())
			if player.alive:
				hud.set_fuel(player.fuel)

	match state:
		S.MENU:
			pass
		S.INTRO:
			intro_timer -= delta
			if intro_timer <= 0.0:
				_next_turn()
		S.PLAY:
			if test_mode:
				player.try_move(1, delta)
				test_auto_timer -= delta
				if test_auto_timer <= 0.0:
					_fire(player, randf_range(55.0, 85.0))
			elif net_started and net_spectator:
				pass   # viewers never touch the controls
			elif net_started and net_auto:
				net_auto_t -= delta
				if net_auto_t <= 0.0:
					_net_auto_fire()
			else:
				_handle_player_input(delta)
			turn_time -= delta
			hud.set_time(turn_time)
			if turn_time <= 0.0 and state == S.PLAY:
				if charging and charge >= 8.0:
					_fire_and_send(player, charge)
				else:
					# guests also fall into WAIT here: the host's net_turn
					# is what actually advances them
					charging = false
					state = S.WAIT
					between_timer = 0.3
		S.ENEMY:
			if net_started:
				# drive whichever tank is sending us move inputs right now
				if net_remote_move != 0 and net_move_tank:
					net_move_tank.try_move(net_remote_move, delta)
			else:
				_ai_tick(delta)
			turn_time -= delta
			hud.set_time(turn_time)
			if turn_time <= 0.0 and ai_stage < 2:
				if net_started:
					if net_am_host:
						# opponent's time is up: end their turn without a shot
						state = S.WAIT
						between_timer = 0.3
						net_remote_move = 0
						net_move_tank = null
					# guests / spectators wait for the host to advance
				else:
					_fire(ai_shooter, ai_solution["power"])
		S.FLY:
			pass
		S.WAIT:
			between_timer -= delta
			if between_timer <= 0.0:
				_next_turn()
		S.RESULT:
			pass
