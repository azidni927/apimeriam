class_name Shell
extends Node2D

signal exploded(pos: Vector2, hit_tank: Tank)

const GRAVITY := 430.0
const MAX_SPEED := 660.0
const WIND_FACTOR := 13.0

var vel := Vector2.ZERO
var wind := 0.0
var terrain: Terrain
var tanks: Array = []
var owner_tank: Tank
var age := 0.0
var trail := PackedVector2Array()

func setup(origin: Vector2, dir: Vector2, power: float, p_wind: float, p_terrain: Terrain, p_tanks: Array, p_owner: Tank) -> void:
	position = origin
	wind = p_wind
	terrain = p_terrain
	tanks = p_tanks
	owner_tank = p_owner
	var speed := MAX_SPEED * (0.35 + 0.65 * power / 100.0)
	vel = dir.normalized() * speed

func _physics_process(delta: float) -> void:
	age += delta
	vel.y += GRAVITY * delta
	vel.x += wind * WIND_FACTOR * delta
	var prev_pos := position
	position += vel * delta
	trail.append(position)
	if trail.size() > 42:
		trail.remove_at(0)
	queue_redraw()

	if position.x < -60 or position.x > 1212 or position.y > 720 or position.y < -500:
		exploded.emit(position, null)
		queue_free()
		return
	if age < 0.08:
		return
	if age >= 0.1:
		# hit test against the tanks' CollisionShape2D (ray from previous to
		# current step so fast shells cannot tunnel through a hull).
		# prev_pos is in parent space -> convert to local before to_global,
		# otherwise the shell's own origin gets added twice.
		var q := PhysicsRayQueryParameters2D.create(
				to_global(prev_pos - position), global_position)
		if age < 0.4 and owner_tank != null and is_instance_valid(owner_tank):
			q.exclude = [owner_tank.get_rid()]   # no point-blank self hit
		var hit := get_world_2d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.get("collider") is Tank:
			exploded.emit(position, hit.get("collider"))
			queue_free()
			return
	var px := int(position.x)
	var py := int(position.y)
	if px >= 0 and px < Terrain.W and py >= 0 and py < Terrain.H:
		if terrain.is_solid(px, py):
			exploded.emit(position, null)
			queue_free()

func _draw() -> void:
	var n := trail.size()
	for i in range(1, n):
		var k := float(i) / float(n)
		var col := Color(1.0, 0.9, 0.55, k * 0.65)
		draw_line(trail[i - 1] - position, trail[i] - position, col, 2.0)
	draw_circle(Vector2.ZERO, 4.5, Color(1.0, 0.98, 0.85))
	draw_arc(Vector2.ZERO, 4.5, 0.0, TAU, 16, Color(1.0, 0.72, 0.3), 1.5)
