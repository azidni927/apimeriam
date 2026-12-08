extends SceneTree
## Visual proof of the phone UI: the main-menu EXIT confirmation dialog and
## the in-battle CONTROLS view of the pause menu.
##   godot --path . --script res://tools/mobile_ui_shot.gd   (no --headless)

const OUT_DIR := "D:/temp/opencode/v6"

var main
var f := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	# phone-shaped viewport (20:9): the dialog must stay centred even when
	# the screen is wider than the 1152x648 stage
	DisplayServer.window_set_size(Vector2i(1600, 720))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	f += 1
	if f == 4:
		(main.menu as MainMenu).open_exit_confirm()
	elif f == 10:
		root.get_texture().get_image().save_png(OUT_DIR + "/exit_confirm.png")
		(main.menu as MainMenu).cancel_exit_confirm()
		main._start_battle()
	elif f == 120:
		main.pause_menu._set_open(true)
		main.pause_menu._show_view("controls")
	elif f == 130:
		root.get_texture().get_image().save_png(OUT_DIR + "/pause_controls.png")
		print("saved ", OUT_DIR)
		quit(0)
		return false
	return false
