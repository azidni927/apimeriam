extends SceneTree
## Headless check for the tank scenes:
##   godot --headless --path . --script res://tools/scene_check.gd
## Verifies: scene loads, child nodes exist, SpriteFrames have idle/walk/shoot/hit
## with correct frame counts, and the exported stats match the design.

const EXPECTED := {
	# selectable player-side tanks: all 120 HP (campaign picker)
	"res://scenes/tank_player.tscn": ["TankPlayer", "Abram Green", 0, 120.0, 1, 0.0, Vector2(72, 37)],
	"res://scenes/tank_enemy.tscn": ["TankEnemy", "Abram Red", 1, 120.0, -1, 0.0, Vector2(72, 37)],
	"res://scenes/tank_enemy2.tscn": ["TankEnemy2", "Abram Blue", 1, 120.0, -1, 0.0, Vector2(72, 37)],
	"res://scenes/tank_enemy3.tscn": ["TankEnemy3", "Challenger", 1, 120.0, -1, 0.0, Vector2(72, 55)],
	"res://scenes/tank_bronze.tscn": ["TankBronze", "Bronze Fang", 0, 120.0, 1, 0.0, Vector2(72, 42)],
	"res://scenes/tank_violet.tscn": ["TankViolet", "Violet Titan", 0, 120.0, 1, 0.0, Vector2(72, 39)],
	"res://scenes/tank_teal.tscn": ["TankTeal", "Teal Hover", 0, 120.0, 1, 0.0, Vector2(72, 36)],
	# dedicated enemy scenes: identical art/anim, HP stays 60-80
	"res://scenes/tank_foe1.tscn": ["TankFoe1", "Abram Red", 1, 60.0, -1, 0.0, Vector2(72, 37)],
	"res://scenes/tank_foe2.tscn": ["TankFoe2", "Abram Blue", 1, 70.0, -1, 0.0, Vector2(72, 37)],
	"res://scenes/tank_foe3.tscn": ["TankFoe3", "Challenger", 1, 80.0, -1, 0.0, Vector2(72, 55)],
}
const ANIMS := {"idle": 4, "walk": 8, "shoot": 5, "hit": 4}


func _initialize() -> void:
	var failed := false
	for p in EXPECTED:
		var ps := load(p) as PackedScene
		if ps == null:
			print("FAIL load ", p)
			failed = true
			continue
		var n := ps.instantiate()
		var exp: Array = EXPECTED[p]
		var ok := true
		if n.name != exp[0]:
			print("FAIL root name: ", n.name, " != ", exp[0])
			ok = false
		if n.get_script() == null:
			print("FAIL no script on root")
			ok = false
		if n.display_name != exp[1] or n.team != exp[2] or absf(n.max_hp - exp[3]) > 0.01 \
				or n.facing != exp[4] or absf(n.angle_deg - exp[5]) > 0.01:
			print("FAIL exports: ", n.display_name, "/", n.team, "/", n.max_hp, "/",
				n.facing, "/", n.angle_deg)
			ok = false
		var body := n.get_node_or_null("Body") as AnimatedSprite2D
		var barrel := n.get_node_or_null("Barrel") as Sprite2D
		var flash := n.get_node_or_null("MuzzleFlash") as Sprite2D
		var cshape := n.get_node_or_null("CollisionShape2D") as CollisionShape2D
		if body == null or barrel == null or flash == null:
			print("FAIL missing child nodes")
			ok = false
		if not (n is CharacterBody2D):
			print("FAIL root is not CharacterBody2D (got ", n.get_class(), ")")
			ok = false
		if cshape == null:
			print("FAIL missing CollisionShape2D")
			ok = false
		elif not (cshape.shape is RectangleShape2D) or (cshape.shape as RectangleShape2D).size != exp[6]:
			print("FAIL CollisionShape2D shape wrong: ", cshape.shape, " (want ", exp[6], ")")
			ok = false
		else:
			print("  CollisionShape2D: RectangleShape2D ", exp[6], ", layer=", n.collision_layer)
			if Vector2(n.hull_w, n.hull_h) != exp[6]:
				print("FAIL hull exports: ", Vector2(n.hull_w, n.hull_h), " != ", exp[6])
				ok = false
		if body != null:
			var sf := body.sprite_frames
			for a in ANIMS:
				if sf == null or not sf.has_animation(a):
					print("FAIL missing animation: ", a)
					ok = false
					continue
				var cnt := sf.get_frame_count(a)
				if cnt != ANIMS[a]:
					print("FAIL ", a, " frames=", cnt, " != ", ANIMS[a])
					ok = false
				print("  ", a, ": frames=", cnt, " loop=", sf.get_animation_loop(a),
					" speed=", sf.get_animation_speed(a))
			if barrel.texture == null or flash.texture == null:
				print("FAIL barrel/flash texture missing")
				ok = false
			elif barrel.texture.get_width() != int(n.barrel_len):
				print("FAIL barrel texture width ", barrel.texture.get_width(),
						" != barrel_len ", n.barrel_len)
				ok = false
			if body.autoplay != "idle":
				print("FAIL autoplay=", body.autoplay)
				ok = false
		print(("PASS " if ok else "FAIL ") + p, "  (", n.display_name, ")")
		failed = failed or not ok
		n.free()
	print("SCENE_CHECK: ", "FAIL" if failed else "PASS")
	quit(1 if failed else 0)
