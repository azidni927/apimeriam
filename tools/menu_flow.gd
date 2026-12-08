extends SceneTree
## Click-through test of the MainMenu wiring + tank picker:
##   main -> CAMPAIGN -> pick card 4 (Challenger) -> START BATTLE must spawn
##   that scene re-homed as the player (team 0, facing right), BACK/ESC navigate.
##   ONLINE -> CREATE ROOM opens the create screen (map / type / PIN) -> CREATE
##   opens the waiting room (13-char code) -> LEAVE returns to the list, which
##   renders map previews, Public/Private badges and JOIN / SPECTATE actions;
##   a private room's JOIN opens the PIN prompt, and the draft screen renders
##   the turn / lock / ready state fed to it.
##   The original selection is restored before quitting so other tests are unaffected.
##   godot --headless --path . --script res://tools/menu_flow.gd

var main  # main.gd has no class_name -> keep untyped to access its members
var f := 0
var stage := 0
var fails := 0
var orig_tank := 0
var orig_map := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


## Finds a Button whose text OR node name matches: the online screen now
## renders labels like "+ BUAT ROOM" / an icon-only spectate button, while
## tests keep addressing them by stable keys.
func _find_btn(screen: Control, key: String) -> Button:
	for c in screen.get_children():
		if c is Button and ((c as Button).text == key or c.name == key):
			return c
	return null


func _find_btn_deep(node: Node, key: String) -> Button:
	for c in node.get_children():
		if c is Button and ((c as Button).text == key or c.name == key):
			return c
		var r := _find_btn_deep(c, key)
		if r:
			return r
	return null


func _card(idx: int) -> Button:
	for c in (main.menu as MainMenu).tank_cards:
		var b := c as Button
		if b and int(b.get_meta("card_index")) == idx:
			return b
	return null


func _draft_card(idx: int) -> Button:
	for c in (main.menu as MainMenu).draft_cards:
		var b := c as Button
		if b and int(b.get_meta("card_index")) == idx:
			return b
	return null


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok: ", what)
	else:
		print("FAIL: ", what)
		fails += 1


func _process(_delta: float) -> bool:
	f += 1
	var menu: MainMenu = main.menu
	match stage:
		0 when f == 3:
			orig_tank = menu.selected_tank   # main.menu is null until _ready runs
			orig_map = menu.selected_map
			_check(menu.current == "main", "boots on main screen")
			menu.show_screen("campaign")
			stage = 1
		1 when f == 5:
			_check(menu.current == "campaign", "campaign screen shown")
			_check(menu.tank_cards.size() == 7, "7 tank cards built (got %d)" % menu.tank_cards.size())
			for c in menu.tank_cards:
				var b := c as Button
				var hp_lab := b.get_node_or_null("Hp") as Label
				_check(hp_lab != null and hp_lab.text == "HP 120",
					"card '%s' shows HP 120 (%s)" % [b.get_node_or_null("Name").text if b.get_node_or_null("Name") else "?", hp_lab.text if hp_lab else "null"])
			_check(menu.map_cards.size() == 5, "5 map cards built (got %d)" % menu.map_cards.size())
			_check(menu._find_label("campaign", "MapPick") != null, "map picker label exists")
			var back := _find_btn(menu.screens["campaign"], "BACK")
			_check(back != null, "campaign BACK button exists")
			if back:
				back.pressed.emit()
			stage = 2
		2 when f == 7:
			_check(menu.current == "main", "BACK returns to main")
			menu.show_screen("online")
			stage = 3
		3 when f == 9:
			_check(menu.current == "online", "online screen shown")
			var esc2 := InputEventKey.new()
			esc2.keycode = KEY_ESCAPE
			esc2.pressed = true
			Input.parse_input_event(esc2)
			stage = 4
		4 when f == 11:
			_check(menu.current == "main", "ESC pops back to main")
			menu.show_screen("online")
			stage = 10
		# ---- create flow: ONLINE -> CREATE ROOM -> create screen -> waiting room
		10 when f == 13:
			_check(menu.current == "online", "online screen shown before create")
			var create := _find_btn(menu.screens["online"], "+ BUAT ROOM")
			_check(create != null, "+ BUAT ROOM button exists")
			_check(create != null and not create.disabled, "+ BUAT ROOM enabled")
			var input := menu.screens["online"].get_node_or_null("CodeInput") as LineEdit
			_check(input != null and input.editable, "room code input editable")
			var join := _find_btn(menu.screens["online"], "GABUNG")
			_check(join != null and not join.disabled, "GABUNG enabled")
			if create:
				create.pressed.emit()
			stage = 11
		11 when f == 15:
			_check(menu.current == "createroom", "CREATE ROOM opens the create screen (got %s)" % menu.current)
			_check(menu.create_map_cards.size() == 5,
				"create screen has 5 map cards (got %d)" % menu.create_map_cards.size())
			_check(menu.create_pin_row != null and not menu.create_pin_row.visible,
				"PIN row hidden while PUBLIC")
			var name_in := menu.screens["createroom"].get_node_or_null("RoomNameInput") as LineEdit
			_check(name_in != null and not name_in.text.strip_edges().is_empty(),
				"default room name filled (%s)" % (name_in.text if name_in else "?"))
			var prv := _find_btn(menu.screens["createroom"], "PRIVATE")
			_check(prv != null, "PRIVATE toggle exists")
			if prv:
				prv.pressed.emit()
			_check(menu.create_type == "PRIVATE", "PRIVATE selectable")
			_check(menu.create_pin_row != null and menu.create_pin_row.visible,
				"PIN row revealed for PRIVATE")
			var pin_in := menu.create_pin
			_check(pin_in != null and pin_in.text.length() == 6,
				"PIN auto-generated (%s)" % (pin_in.text if pin_in else "?"))
			var pub := _find_btn(menu.screens["createroom"], "PUBLIC")
			if pub:
				pub.pressed.emit()
			_check(menu.create_type == "PUBLIC", "PUBLIC selectable again")
			_check(menu.create_pin_row != null and not menu.create_pin_row.visible,
				"PIN row hidden again")
			var confirm := menu.screens["createroom"].get_node_or_null("CreateConfirm") as Button
			_check(confirm != null and not confirm.disabled, "CREATE confirm enabled")
			if confirm:
				confirm.pressed.emit()
			stage = 12
		12 when f == 17:
			_check(menu.current == "room", "CREATE opens the waiting room (got %s)" % menu.current)
			var cl := menu._find_label("room", "RoomCode")
			_check(cl != null and cl.text.length() == 13,
				"waiting room shows a code (%s)" % (cl.text if cl else "null"))
			_check(main.lobby != null and main.lobby.state == OnlineLobby.St.HOSTING,
				"lobby is hosting")
			_check(main.lobby.room_type == "PUBLIC", "room advertised as PUBLIC")
			var pin_lab := menu._find_label("room", "RoomPin")
			_check(pin_lab != null and not pin_lab.visible,
				"PIN badge hidden for a public room")
			var flow := menu._find_label("room", "RoomFlow")
			_check(flow != null and flow.visible, "draft-phase explainer shown")
			var leave := _find_btn(menu.screens["room"], "LEAVE ROOM")
			_check(leave != null, "LEAVE ROOM button exists")
			if leave:
				leave.pressed.emit()
			stage = 13
		# ---- room list: previews, badges, actions, private PIN gate
		13 when f == 19:
			_check(menu.current == "online", "LEAVE returns to online screen")
			_check(main.lobby.state == OnlineLobby.St.IDLE, "lobby back to IDLE")
			menu.set_room_list([
				{"code": "AAAA-AAAA-AAA", "players": 1, "state": "WAITING",
					"map": 0, "type": "PUBLIC", "name": "ALPINE DUEL"},
				{"code": "BBBB-BBBB-BBB", "players": 1, "state": "WAITING",
					"map": 4, "type": "PRIVATE", "name": "SUNSET SECRET"},
				{"code": "CCCC-CCCC-CCC", "players": 2, "state": "BATTLE",
					"map": 2, "type": "PUBLIC", "name": ""},
			])
			var cards := menu.room_list.get_children()
			_check(cards.size() == 3, "3 room cards built (got %d)" % cards.size())
			if cards.size() == 3:
				var c0 := cards[0] as Control
				var prev := c0.get_node_or_null("MapPreview") as TextureRect
				_check(prev != null and prev.texture != null
					and prev.texture.resource_path == "res://assets/maps/map_valley.png",
					"card 1 previews its map (%s)" % (prev.texture.resource_path if prev and prev.texture else "null"))
				var t0 := c0.get_node_or_null("TypeBadge/TypeText") as Label
				_check(t0 != null and not t0.visible,
					"card 1 (public) hides the type chip (%s)" % (t0.text if t0 else "null"))
				var j0 := _find_btn_deep(c0, "JOIN")
				_check(j0 != null and not j0.disabled, "card 1 JOIN enabled")
				_check(_find_btn_deep(c0, "SpectateBtn") != null, "card 1 spectate exists")
				var c1 := cards[1] as Control
				var t1 := c1.get_node_or_null("TypeBadge/TypeText") as Label
				_check(t1 != null and t1.visible and t1.text == "PRIVAT",
					"card 2 (private) chips PRIVAT (%s)" % (t1.text if t1 else "?"))
				var prev1 := c1.get_node_or_null("MapPreview") as TextureRect
				_check(prev1 != null and prev1.texture != null
					and prev1.texture.resource_path == "res://assets/maps/map_sunset.png",
					"card 2 previews its own map (%s)" % (prev1.texture.resource_path if prev1 and prev1.texture else "null"))
				var c2 := cards[2] as Control
				var st2 := c2.get_node_or_null("StatusBadge/StatusText") as Label
				_check(st2 != null and st2.text == "Bertanding", "card 3 status Bertanding (%s)" % (st2.text if st2 else "null"))
				var j2 := _find_btn_deep(c2, "JOIN")
				_check(j2 != null and j2.disabled, "card 3 JOIN disabled (no slot)")
				var s2 := _find_btn_deep(c2, "SpectateBtn")
				_check(s2 != null and not s2.disabled, "card 3 spectate enabled")
				var j1 := _find_btn_deep(c1, "JOIN")
				_check(j1 != null and not j1.disabled, "card 2 JOIN enabled")
				if j1:
					j1.pressed.emit()
			stage = 14
		14 when f == 21:
			_check(menu.current == "pin", "private JOIN opens the PIN prompt (got %s)" % menu.current)
			_check(main.lobby.state == OnlineLobby.St.IDLE, "still offline while prompting")
			var pin_in := menu.pin_input
			_check(pin_in != null, "PIN input exists")
			var cancel := _find_btn(menu.screens["pin"], "CANCEL")
			_check(cancel != null, "CANCEL exists")
			if cancel:
				cancel.pressed.emit()
			_check(menu.current == "online", "CANCEL returns to the room list")

			# ---- draft screen renders the authoritative state
			menu.set_draft(["", ""], [false, false], 0, 0, "")
			_check(menu.current == "draft", "draft screen shown")
			var banner := menu._find_label("draft", "DraftTurn")
			_check(banner != null and banner.text.contains("PICK YOUR TANK"),
				"banner asks for my pick (%s)" % (banner.text if banner else "?"))
			var a0 := _draft_card(0)
			_check(a0 != null and not a0.disabled, "tank cards enabled (no turn order)")
			var rb := menu.screens["draft"].get_node_or_null("DraftReady") as Button
			_check(rb != null and rb.disabled, "READY disabled without a pick")

			# the tank the OTHER player is using is the only off-limits card
			menu.set_draft(["", "res://scenes/tank_enemy.tscn"], [false, false], 0, 0, "")
			var b1 := _draft_card(1)
			_check(b1 != null and b1.disabled, "opponent's tank disabled for me")
			var b0 := _draft_card(0)
			_check(b0 != null and not b0.disabled, "my other tanks still open")

			# free pick: after I pick, my own card stays clickable (change any time)
			menu.set_draft(["res://scenes/tank_player.tscn", "res://scenes/tank_enemy.tscn"],
				[false, false], 1, 0, "")
			var c0d := _draft_card(0)
			_check(c0d != null and not c0d.disabled, "my own tank stays clickable (free pick)")
			_check(rb != null and not rb.disabled,
				"READY enabled once I have a pick")
			_check(banner != null and banner.text.contains("TANK SELECTED"),
				"banner after picking (%s)" % (banner.text if banner else "?"))

			# a spectator gets no draft controls at all
			menu.set_draft(["", ""], [false, false], 0, -1, "")
			_check(rb != null and rb.disabled, "spectator cannot READY")
			_check(banner != null and banner.text.contains("SPECTATING"),
				"spectator banner (%s)" % (banner.text if banner else "?"))
			menu.show_screen("campaign")
			stage = 5
		5 when f == 23:
			# pick the 4th tank (Challenger = tank_enemy3.tscn)
			var card := _card(3)
			_check(card != null, "card 3 exists")
			if card:
				card.pressed.emit()
			stage = 6
		6 when f == 25:
			_check(menu.selected_tank == 3, "picker records selection (got %d)" % menu.selected_tank)
			_check(menu.selected_scene() == "res://scenes/tank_enemy3.tscn",
				"selected_scene -> tank_enemy3 (%s)" % menu.selected_scene())
			var cf := ConfigFile.new()
			_check(cf.load("user://settings.cfg") == OK
				and int(cf.get_value("menu", "tank", -1)) == 3, "selection persisted to settings.cfg")
			# pick the 3rd map (NEON HARBOR) before starting
			if menu.map_cards.size() > 2:
				(menu.map_cards[2] as Button).pressed.emit()
			_check(menu.selected_map == 2, "map picker records selection (got %d)" % menu.selected_map)
			_check(menu.selected_map_tex() == "res://assets/maps/map_night.png",
				"selected_map_tex -> map_night (%s)" % menu.selected_map_tex())
			var mcf := ConfigFile.new()
			_check(mcf.load("user://settings.cfg") == OK
				and int(mcf.get_value("menu", "map", -1)) == 2, "map selection persisted to settings.cfg")
			var start := _find_btn(menu.screens["campaign"], "START BATTLE")
			_check(start != null, "START BATTLE button exists")
			if start:
				start.pressed.emit()
			stage = 7
		7 when f == 29:
			_check(main.state != 0, "battle left MENU state (state=%d)" % main.state)
			_check(not menu.visible, "menu hidden during battle")
			_check(main.hud.battle_ui.visible, "battle HUD visible")
			var bg_path := ""
			if main.battle_bg != null and main.battle_bg.texture != null:
				bg_path = main.battle_bg.texture.resource_path
			_check(bg_path == menu.selected_map_tex(),
				"battle backdrop follows the picked map (%s)" % bg_path)
			var p = main.player
			_check(p != null, "player spawned")
			if p:
				_check(p.display_name == "Challenger",
					"player is picked tank (%s)" % p.display_name)
				_check(is_equal_approx(float(p.max_hp), 120.0),
					"picked tank has 120 HP (got %s)" % str(p.max_hp))
				_check(int(p.team) == 0, "enemy scene re-homed to team 0 (got %d)" % int(p.team))
				_check(int(p.facing) == 1, "player faces right (got %d)" % int(p.facing))
				_check(is_equal_approx(float(p.hull_h), 55.0),
					"player hull_h 55 (got %s)" % str(p.hull_h))
			# restore the user's/other tests' selection
			menu.select_tank(orig_tank)
			menu.select_map(orig_map)
			print("MENU_FLOW: ", "FAIL" if fails else "PASS")
			quit(1 if fails else 0)
			return false
	return false
