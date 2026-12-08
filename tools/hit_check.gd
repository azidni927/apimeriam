extends SceneTree
## Deterministic hit-test for the shell raycast vs tank CollisionShape2D:
##   godot --headless --path . --script res://tools/hit_check.gd
## Phase 0: shell dropped straight onto the target hull -> direct hit required
## Phase 1: shell dropped 150px to the side of target   -> must miss
## Phase 2: shell dropped through the shooter's own hull -> owner immunity, must miss
## Tanks are snapped to the terrain on the first frame so the test does not
## depend on when Terrain._ready() fires.

var world: Node2D
var terrain: Terrain
var shooter: Tank
var target: Tank
var shell: Shell
var results: Array = []
var phase := 0
var f := 0
var armed := false
var done := false


func _initialize() -> void:
	world = Node2D.new()
	root.add_child(world)
	terrain = Terrain.new()
	world.add_child(terrain)
	shooter = (load("res://scenes/tank_player.tscn") as PackedScene).instantiate() as Tank
	shooter.terrain = terrain
	shooter.position = Vector2(200.0, 460.0)
	world.add_child(shooter)
	target = (load("res://scenes/tank_enemy.tscn") as PackedScene).instantiate() as Tank
	target.terrain = terrain
	target.position = Vector2(700.0, 460.0)
	world.add_child(target)


func _fire_next() -> void:
	shell = Shell.new()
	var origin: Vector2
	var expect := "hit"
	match phase:
		0:
			origin = target.position + Vector2(0.0, -150.0)
		1:
			origin = target.position + Vector2(150.0, -150.0)
			expect = "miss"
		_:
			origin = shooter.position + Vector2(0.0, -150.0)
			expect = "miss"
	shell.setup(origin, Vector2(0.0, 1.0), 100.0, 0.0, terrain, [shooter, target], shooter)
	shell.exploded.connect(_on_exploded.bind(expect))
	world.add_child(shell)


func _on_exploded(pos: Vector2, hit_tank, expect: String) -> void:
	var got := "hit" if hit_tank != null else "miss"
	var ok := got == expect
	results.append({"expect": expect, "got": got, "ok": ok})
	print("phase %d: expect=%s got=%s at %s -> %s" % [phase, expect, got, pos,
			"OK" if ok else "WRONG"])
	phase += 1
	f = 0
	if phase > 2:
		done = true
	else:
		_fire_next()


func _process(_delta: float) -> bool:
	if done:
		var allok := true
		for r in results:
			allok = allok and r["ok"]
		print("HIT_CHECK: ", "PASS" if allok else "FAIL")
		quit(0 if allok else 1)
		return false
	if not armed:
		# first frame: Terrain._ready() has run, snap tanks onto the ground
		armed = true
		shooter.position.y = terrain.ground_y(shooter.position.x) - 18.5
		target.position.y = terrain.ground_y(target.position.x) - 18.5
		print("terrain ready: shooter ground=", terrain.ground_y(shooter.position.x),
				" target ground=", terrain.ground_y(target.position.x))
		_fire_next()
		return false
	f += 1
	if f > 600:
		print("HIT_CHECK: FAIL (timeout at phase ", phase, ")")
		quit(1)
		return false
	return false
