extends SceneTree
## Visual proof: a live battle with stunned enemies (stars + wobble + pulse).
##   godot --path . --script res://tools/stun_shot.gd   (no --headless)
## Writes D:/temp/opencode/v5/stun_shot.png

const OUT := "D:/temp/opencode/v5/stun_shot.png"

var main
var f := 0


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	f += 1
	if f == 3:
		main._start_battle()
		# both enemies critically damaged + stunned, exactly like the rule
		for i in range(1, main.tanks.size()):
			var tk := main.tanks[i] as Tank
			tk.hp = tk.max_hp * 0.4
			tk.stunned = true
	elif f == 110:
		root.get_texture().get_image().save_png(OUT)
		print("saved ", OUT)
		quit(0)
		return false
	return false
