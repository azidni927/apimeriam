extends SceneTree
## Deterministic animation preview: idle -> shoot (flash+recoil) -> hit -> walk,
## captured in-process. Run with: IRONCLAD_TEST=1 (unused, kept for parity)
##   godot --path . --script res://tools/anim_preview.gd

const OUT := "D:/temp/opencode/animshots"

var world: Node2D
var player
var enemy
var foe3
var f := 0
var n := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	world = Node2D.new()
	root.add_child(world)
	var terrain: Node2D = load("res://scripts/terrain.gd").new()
	world.add_child(terrain)
	if terrain.heights.is_empty():   # _ready may not have run yet in _initialize
		terrain._generate()
	player = load("res://scenes/tank_player.tscn").instantiate()
	player.terrain = terrain
	player.position = Vector2(350.0, terrain.ground_y(350.0) - 18.5)
	world.add_child(player)
	enemy = load("res://scenes/tank_enemy.tscn").instantiate()
	enemy.terrain = terrain
	enemy.position = Vector2(750.0, terrain.ground_y(750.0) - 18.5)
	world.add_child(enemy)
	foe3 = load("res://scenes/tank_enemy3.tscn").instantiate()
	foe3.terrain = terrain
	foe3.position = Vector2(1050.0, terrain.ground_y(1050.0) - foe3.hull_h * 0.5)
	world.add_child(foe3)


func _shot(tag: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png("%s/%s.png" % [OUT, tag])
	n += 1
	print(tag, ": P[anim=", player.body_sprite.animation, " fr=", player.body_sprite.frame,
		" flash=", player.muzzle_flash.visible, "] E[anim=", enemy.body_sprite.animation,
		" fr=", enemy.body_sprite.frame, " flash=", enemy.muzzle_flash.visible,
		"] E3[anim=", foe3.body_sprite.animation, " fr=", foe3.body_sprite.frame,
		" flash=", foe3.muzzle_flash.visible, "]")


func _process(_delta: float) -> bool:
	f += 1
	match f:
		4:
			_shot("1_idle")
		6:
			player.play_shoot()
			enemy.play_shoot()
			foe3.play_shoot()
		7:
			_shot("2_shoot_frame0")
		10:
			_shot("3_shoot_recoil")
		12:
			player.take_damage(25.0)
			enemy.take_damage(15.0)
			foe3.take_damage(15.0)
		13:
			_shot("4_hit_flash0")
		15:
			_shot("5_hit_flash1")
	if f >= 30 and f <= 46:
		player.try_move(1, 0.05)
		foe3.try_move(1, 0.05)
		if f == 33:
			_shot("6_walk_f0")
		elif f == 38:
			_shot("7_walk_f1")
		elif f == 46:
			_shot("8_walk_f2")
	if f >= 50:
		print("anim_preview done: ", n, " shots")
		quit(0)
	return false
