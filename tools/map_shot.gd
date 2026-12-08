extends SceneTree
## Visual proof: screenshot every selectable map backdrop in a live battle.
##   godot --path . --script res://tools/map_shot.gd   (no --headless)
## Writes D:/temp/opencode/v5/map_battle_<idx>.png and restores settings.

const OUT_DIR := "D:/temp/opencode/v5"
const FRAME_GAP := 110   # frames between captures (intro message fades first)

var main
var f := 0
var idx := 0
var orig := 0
var next_at := 110


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	f += 1
	var menu: MainMenu = main.menu
	if f == 3:
		orig = menu.selected_map
		menu.select_map(0)
		main._start_battle()
	elif f == next_at:
		var out := "%s/map_battle_%d.png" % [OUT_DIR, idx]
		root.get_texture().get_image().save_png(out)
		print("saved ", out, " map=", menu.selected_map_name())
		idx += 1
		if idx >= menu.MAPS.size():
			menu.select_map(orig)
			quit(0)
			return false
		menu.select_map(idx)
		main._start_battle()
		next_at += FRAME_GAP
	return false
