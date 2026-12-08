extends SceneTree
## Screenshot every MainMenu screen.
##   godot --path . --script res://tools/menu_preview.gd   (no --headless)

const OUT_DIR := "D:/temp/opencode/v5"
const SCREENS := ["main", "campaign", "online", "createroom", "pin", "draft",
	"room", "roompub", "upgrade", "controls"]

var menu: MainMenu
var f := 0
var idx := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	menu = MainMenu.new()
	root.add_child(menu)


func _process(_delta: float) -> bool:
	f += 1
	if f == 3 and idx < SCREENS.size():
		var s: String = SCREENS[idx]
		if s == "room":
			# the waiting room only has content once show_room() fills it in
			menu.show_room("K7QM-4RTV-XP9", false, true,
				"82QK4M", "PRIVATE")
			menu.set_room_status("Opponent joined!")
		elif s == "roompub":
			# public room: no PIN panel, code panel centred on its own
			menu.show_room("6JAX-B98Q-ZP7", false, true,
				"", "PUBLIC",
				"Forward UDP 24566 to 192.168.1.7 on your router, then internet friend can join.")
			menu.set_room_status("Waiting for opponent...")
		elif s == "createroom":
			menu.show_create_screen()
			menu.select_map(3)   # DUSTY CANYON behind the picker
			menu._set_room_type("PRIVATE")
		elif s == "pin":
			menu.show_pin_prompt("K7QM-4RTV-XP9", "PLAY", false, "SUNSET SECRET")
		elif s == "draft":
			# mid-draft: host picked + ready, guest's turn to pick
			menu.set_draft(
				["res://scenes/tank_player.tscn", ""],
				[true, false], 1, 0,
				"That tank isn't available right now")
		elif s == "upgrade":
			menu.show_upgrade([
				{"id": "damage", "name": "HEAVY SHELLS", "desc": "+25% damage from your shells"},
				{"id": "fuel", "name": "ECONOMY ENGINE", "desc": "-35% fuel used while driving"},
				{"id": "hp", "name": "REINFORCED HULL", "desc": "+30 maximum hull HP"},
			], 3)
		elif s == "online":
			menu.show_screen("online")
			# sample list so the screenshot shows every card variant:
			# public waiting, private waiting, full battle
			menu.set_room_list([
				{"code": "K7QM-4RTV-XP9", "players": 1, "state": "WAITING",
					"map": 0, "type": "PUBLIC", "name": "ALPINE VALLEY DUEL"},
				{"code": "60N0-0GEQ-ZN4", "players": 1, "state": "WAITING",
					"map": 4, "type": "PRIVATE", "name": "SUNSET SECRET"},
				{"code": "B7T2-MQ9X-LE4", "players": 2, "state": "BATTLE",
					"map": 2, "type": "PUBLIC", "name": "NEON HARBOR CLASH"},
			])
		else:
			menu.show_screen(s)
	elif f >= 4:
		var img := root.get_texture().get_image()
		img.save_png("%s/menu_%s.png" % [OUT_DIR, SCREENS[idx]])
		print("saved menu_", SCREENS[idx])
		idx += 1
		f = 2
		if idx >= SCREENS.size():
			quit(0)
			return false
	return false
