extends SceneTree
## Screenshot all four tank types side by side, seated on the terrain (idle + one rotated barrel).
##   godot --path . --script res://tools/tanks_preview.gd   (no --headless)

const OUT := "D:/temp/opencode/tanks_preview.png"

const ROWS := [
	["res://scenes/tank_player.tscn", 150.0, 45.0],
	["res://scenes/tank_enemy.tscn", 460.0, 30.0],
	["res://scenes/tank_enemy2.tscn", 770.0, 60.0],
	["res://scenes/tank_enemy3.tscn", 1055.0, 40.0],
]

var world: Node2D
var terrain: Terrain
var tanks: Array = []
var f := 0


func _initialize() -> void:
	world = Node2D.new()
	root.add_child(world)
	terrain = Terrain.new()
	world.add_child(terrain)
	for r in ROWS:
		var t := (load(r[0]) as PackedScene).instantiate() as Tank
		t.terrain = terrain
		t.angle_deg = r[2]
		world.add_child(t)
		tanks.append(t)


func _process(_delta: float) -> bool:
	f += 1
	if f == 1:
		# terrain._ready (heights[]) runs after _initialize -> seat tanks on the ground here
		for i in tanks.size():
			var x: float = ROWS[i][1]
			tanks[i].position = Vector2(x, terrain.ground_y(x) - tanks[i].hull_h * 0.5)
	if f == 4:
		var img := root.get_texture().get_image()
		img.save_png(OUT)
		print("saved ", OUT)
		quit(0)
		return false
	return false
