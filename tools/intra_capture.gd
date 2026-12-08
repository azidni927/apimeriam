extends SceneTree
## In-process frame capture: runs the real battle and saves its own rendered
## frames, so it works even while other windows cover the game.
##   $env:IRONCLAD_TEST="1"; godot --path . --script res://tools/intra_capture.gd

const OUT_DIR := "D:/temp/opencode/vshots"
const FIRST := 70         # skip engine start + battle intro (~1.5s)
const EVERY := 5          # 12 shots/s at 60 fps
const MAX := 48
const TAIL := 150         # extra frames after the last shot

var t := 0
var shots := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	t += 1
	if t >= FIRST and shots < MAX and (t - FIRST) % EVERY == 0:
		var img := root.get_texture().get_image()
		img.save_png("%s/v%02d.png" % [OUT_DIR, shots])
		shots += 1
		if shots % 12 == 0:
			print("shot ", shots, " @frame ", t)
	if t >= FIRST + (MAX - 1) * EVERY + TAIL:
		print("capture done: ", shots, " frames")
		quit(0)
	return false
