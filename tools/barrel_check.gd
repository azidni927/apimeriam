extends SceneTree
## Barrel pivot proof: the barrel must rotate around its BASE, never its middle,
## for every angle 0..90 in both facings.
##   godot --path . --script res://tools/barrel_check.gd   (no --headless: needs texture)
## Asserts:
##   barrel texture base center  == turret_pivot()
##   barrel texture tip          == muzzle_pos()  (pivot + aim_dir * barrel_len)
## and saves a montage screenshot to D:/temp/opencode/barrel_check.

const OUT := "D:/temp/opencode/barrel_check"
const ANGLES := [0.0, 15.0, 30.0, 45.0, 60.0, 75.0, 90.0]

var world: Node2D
var terrain: Terrain
var tanks: Array = []
var f := 0
var fails := 0
var shot_i := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	world = Node2D.new()
	root.add_child(world)
	terrain = Terrain.new()
	world.add_child(terrain)
	# player (facing right) + enemy (facing left) side by side
	var p := (load("res://scenes/tank_player.tscn") as PackedScene).instantiate() as Tank
	p.terrain = terrain
	p.position = Vector2(300.0, 300.0)
	world.add_child(p)
	tanks.append(p)
	var e := (load("res://scenes/tank_enemy.tscn") as PackedScene).instantiate() as Tank
	e.terrain = terrain
	e.position = Vector2(800.0, 300.0)
	world.add_child(e)
	tanks.append(e)
	var e3 := (load("res://scenes/tank_enemy3.tscn") as PackedScene).instantiate() as Tank
	e3.terrain = terrain
	e3.position = Vector2(550.0, 300.0)
	world.add_child(e3)
	tanks.append(e3)
	# the three extra tank types (all selectable, facing right)
	for sp in [["res://scenes/tank_bronze.tscn", 120.0], ["res://scenes/tank_violet.tscn", 680.0],
			["res://scenes/tank_teal.tscn", 1040.0]]:
		var nt := (load(sp[0]) as PackedScene).instantiate() as Tank
		nt.terrain = terrain
		nt.position = Vector2(sp[1], 300.0)
		world.add_child(nt)
		tanks.append(nt)


func _check() -> void:
	for t in tanks:
		for a in ANGLES:
			t.angle_deg = a
			t._sync_visuals()
			var base: Vector2 = t.barrel_sprite.to_global(Vector2.ZERO)
			var tip: Vector2 = t.barrel_sprite.to_global(Vector2(t.barrel_len, 0.0))
			var want_base: Vector2 = t.turret_pivot()
			var want_tip: Vector2 = t.muzzle_pos()
			var ok_base := base.distance_to(want_base) <= 1.01  # idle bob is 0..1px
			var ok_tip := (tip - base).distance_to(want_tip - want_base) < 0.01
			var ok := ok_base and ok_tip
			# bend test: base must stay put while the tip moves on an arc
			print("%s facing=%d angle=%3.0f base=%s (want %s, bob ok=%s) dir=%s (want %s) -> %s" % [
					t.display_name, t.facing, a, base, want_base, ok_base,
					tip - base, want_tip - want_base, "OK" if ok else "WRONG"])
			if not ok:
				fails += 1


func _shot() -> void:
	var img := root.get_texture().get_image()
	if img == null:
		return   # headless runs have no framebuffer to read
	img.save_png("%s/angle_%02d.png" % [OUT, shot_i])
	shot_i += 1


func _process(_delta: float) -> bool:
	f += 1
	if f == 3:
		_check()
		return false
	if f >= 4:
		# set the angle one frame BEFORE the shot: get_image() returns the
		# previously rendered frame, so both must be staggered by one frame
		var idx := f - 4
		if idx > 0 and idx - 1 < ANGLES.size():
			_shot()
		if idx < ANGLES.size():
			for t in tanks:
				t.angle_deg = ANGLES[idx]
				t._sync_visuals()
			return false
		print("BARREL_CHECK: ", "PASS" if fails == 0 else "FAIL (%d)" % fails)
		quit(0 if fails == 0 else 1)
		return false
	return false
