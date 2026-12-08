extends SceneTree
## Probe: why do space-state queries miss the tank?
## Checks server-side body transform, a control StaticBody2D, and queries
## issued from inside _physics_process (the documented safe point).
##   godot --headless --path . --script res://tools/ray_probe.gd

var world: Node2D
var terrain: Terrain
var tank: Tank
var box: StaticBody2D
var f := 0
var done := false


func _initialize() -> void:
	world = Node2D.new()
	root.add_child(world)
	terrain = Terrain.new()
	world.add_child(terrain)
	tank = (load("res://scenes/tank_enemy.tscn") as PackedScene).instantiate() as Tank
	tank.terrain = terrain
	tank.position = Vector2(700.0, 440.0)
	world.add_child(tank)
	# control group: plain StaticBody2D + RectangleShape2D at x=400
	box = StaticBody2D.new()
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(72, 37)
	cs.shape = rs
	box.add_child(cs)
	box.position = Vector2(400.0, 440.0)
	world.add_child(box)


func _physics_process(_delta: float) -> bool:
	if done:
		return false
	f += 1
	if f < 5:
		return false
	done = true
	var st := PhysicsServer2D.body_get_direct_state(tank.get_rid())
	print("tank server transform=", st.transform if st else "NULL",
			" rid=", tank.get_rid())
	var st2 := PhysicsServer2D.body_get_direct_state(box.get_rid())
	print("box  server transform=", st2.transform if st2 else "NULL")
	var space := world.get_world_2d().direct_space_state
	var q1 := PhysicsRayQueryParameters2D.create(Vector2(700.0, 300.0), Vector2(700.0, 560.0))
	print("ray tank  x=700 -> ", space.intersect_ray(q1))
	var q2 := PhysicsRayQueryParameters2D.create(Vector2(400.0, 300.0), Vector2(400.0, 560.0))
	print("ray box   x=400 -> ", space.intersect_ray(q2))
	var q3 := PhysicsRayQueryParameters2D.create(Vector2(700.0, 300.0), Vector2(700.0, 560.0))
	q3.exclude = [tank.get_rid()]
	print("ray tank excluded -> ", space.intersect_ray(q3))
	# shape query as cross-check
	var sq := PhysicsShapeQueryParameters2D.new()
	var rs := RectangleShape2D.new()
	rs.size = Vector2(72, 37)
	sq.shape = rs
	sq.transform = Transform2D(0.0, tank.position)
	sq.collision_mask = 1
	print("shape query tank -> ", space.intersect_shape(sq, 8))
	quit(0)
	return false
