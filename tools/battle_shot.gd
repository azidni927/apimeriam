extends SceneTree
## Visual proof: start a real battle with the tank picked in the menu
## (reads/writes user://settings.cfg, restores it afterwards).
##   godot --path . --script res://tools/battle_shot.gd   (no --headless)

const OUT := "D:/temp/opencode/v5/battle_picked.png"
const PICK := 3  # Challenger

var main
var f := 0
var orig := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	f += 1
	if f == 3:
		var menu: MainMenu = main.menu
		orig = menu.selected_tank
		menu.select_tank(PICK)
		main._start_battle()
	elif f == 110:
		var img := root.get_texture().get_image()
		img.save_png(OUT)
		print("saved ", OUT, " player=", main.player.display_name,
			" team=", main.player.team, " facing=", main.player.facing)
		(main.menu as MainMenu).select_tank(orig)
		quit(0)
		return false
	return false
