extends SceneTree
## Bake a tight "full tank" preview (hull + barrel at its battle angle) for
## every tank scene -> res://assets/preview_<scene>.png.
## The raw tank_*.png art is hull-only (the barrel is a separate scene node),
## so the menu picker must not use it directly.
##   godot --path . --script res://tools/tank_previews.gd   (no --headless)

const SCENES := [
	"res://scenes/tank_player.tscn",
	"res://scenes/tank_enemy.tscn",
	"res://scenes/tank_enemy2.tscn",
	"res://scenes/tank_enemy3.tscn",
	"res://scenes/tank_bronze.tscn",
	"res://scenes/tank_violet.tscn",
	"res://scenes/tank_teal.tscn",
]

var vp: SubViewport
var idx := 0
var stage := 0  # 0 = spawn, 1 = settle, 2 = capture
var current  # untyped: needs Tank's show_labels export


func _initialize() -> void:
	vp = SubViewport.new()
	vp.transparent_bg = true
	vp.size = Vector2i(160, 140)
	# a detached SubViewport is never "visible" -> force it to render every frame
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)


func _process(_delta: float) -> bool:
	match stage:
		0:
			current = (load(SCENES[idx]) as PackedScene).instantiate()
			# hull centre sits slightly below middle so the raised barrel fits
			current.position = Vector2(80, 92)
			vp.add_child(current)
			stage = 1
		1:
			# no name/hp overlay and a clean idle pose (frame 1) in the bake
			current.show_labels = false
			# menu cards: every tank faces the same way (right), whatever its battle facing
			current.facing = 1
			current.queue_redraw()
			var body := current.get_node_or_null("Body") as AnimatedSprite2D
			if body:
				body.stop()
				body.frame = 1
			var flash := current.get_node_or_null("MuzzleFlash") as Sprite2D
			if flash:
				flash.visible = false
			stage = 2
		2:
			stage = 3   # one more frame so the viewport has definitely drawn
		3:
			var img := vp.get_texture().get_image()
			var rect := img.get_used_rect()
			if rect.size.x > 0 and rect.size.y > 0:
				img = img.get_region(rect)
			var out := "res://assets/preview_%s.png" \
				% SCENES[idx].get_file().get_basename()
			img.save_png(out)
			print("saved ", out, "  ", img.get_width(), "x", img.get_height())
			vp.remove_child(current)
			current.free()
			current = null
			idx += 1
			stage = 0
			if idx >= SCENES.size():
				quit(0)
				return false
	return false
