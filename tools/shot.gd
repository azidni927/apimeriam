extends SceneTree
## Render a real screenshot of the game (needs a display, not --headless):
##   godot --path . --script res://tools/shot.gd
## Env vars:
##   SHOT_W / SHOT_H  window size (default 1600x720, a 20:9 phone)
##   SHOT_OUT         output png (default D:/temp/opencode/shot.png)
##   IRONCLAD_TEST=1  boot straight into a battle instead of the menu

var frames := 0


func _initialize() -> void:
	var w := int(OS.get_environment("SHOT_W"))
	var h := int(OS.get_environment("SHOT_H"))
	DisplayServer.window_set_size(Vector2i(w if w > 0 else 1600, h if h > 0 else 720))
	DisplayServer.window_set_position(Vector2i(30, 30))
	var o := OS.get_environment("SHOT_OUT")
	var sc := load("res://scenes/main.tscn") as PackedScene
	_scene = sc.instantiate()
	root.add_child(_scene)
	_out = o if not o.is_empty() else "D:/temp/opencode/shot.png"


var _out := "D:/temp/opencode/shot.png"
var _scene: Node
var _screen_done := false


func _process(_delta: float) -> bool:
	frames += 1
	# the scene's _ready runs after _initialize, so navigate once it exists
	if not _screen_done and _scene.get("menu") != null:
		_screen_done = true
		var s := OS.get_environment("SHOT_SCREEN")
		if not s.is_empty():
			(_scene.get("menu") as MainMenu).show_screen(s)
			print("navigated to ", (_scene.get("menu") as MainMenu).current)
	elif not _screen_done and frames > 120:
		_screen_done = true
		print("SHOT_SCREEN: menu never appeared")
	if frames < 40:
		return false
	var img := root.get_texture().get_image()
	var err := img.save_png(_out)
	print("shot: ", _out, " err=", err, " size=", img.get_size())
	quit(0)
	return false
