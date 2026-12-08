extends SceneTree
## Diagnostic: how the battle screen composes on a phone-shaped window.
##   godot --path . --script res://tools/wide_probe.gd
## Opens a 1600x717 window (phone-ish 20:9), boots straight into a battle,
## prints the viewport/stage-fit/backdrop numbers and saves a screenshot.

const OUT := "D:/temp/opencode/wide_probe.png"
var frames := 0
var main: Node


func _initialize() -> void:
	OS.set_environment("IRONCLAD_TEST", "1")   # _ready() starts a battle
	# 1370x614 = 2.23:1, the shape of the phone screenshot the user reported
	DisplayServer.window_set_size(Vector2i(1370, 614))
	DisplayServer.window_set_position(Vector2i(80, 60))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	frames += 1
	if frames != 90:
		return
	var vp := root
	print("window size      : ", DisplayServer.window_get_size())
	print("viewport rect    : ", vp.get_visible_rect())
	print("canvas_transform : ", vp.canvas_transform)
	var sf = main.get("stage_fit")
	if sf:
		var bd = sf.get("_backdrop")
		if bd:
			print("strip backdrop   : visible=", bd.visible,
				" texture=", bd.texture, " modulate=", bd.modulate,
				" rect=", bd.get_global_rect())
	var bg = main.get("battle_bg")
	if bg and bg.texture:
		print("battle_bg        : texsize=", bg.texture.get_size(),
			" visible=", bg.visible,
			" rect=", bg.get_rect())
	var img := vp.get_texture().get_image()
	img.save_png(OUT)
	print("screenshot -> ", OUT)
	quit(0)
