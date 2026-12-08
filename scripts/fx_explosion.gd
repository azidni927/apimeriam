class_name FxExplosion
extends Node2D

const DUR := 0.5

var t := 0.0
var sparks: Array[Vector2] = []
var spark_spd: Array[float] = []

func _ready() -> void:
	# the boom is heard wherever a shell lands, with or without a tank in range
	if is_inside_tree():
		var sfx := get_tree().root.get_node_or_null("Sfx")
		if sfx:
			sfx.play("explode")
	var rng := RandomNumberGenerator.new()
	for i in 14:
		sparks.append(Vector2.from_angle(rng.randf_range(0.0, TAU)))
		spark_spd.append(rng.randf_range(60.0, 170.0))
	queue_redraw()

func _process(delta: float) -> void:
	t += delta
	if t >= DUR:
		queue_free()
	else:
		queue_redraw()

func _draw() -> void:
	var k := clampf(t / DUR, 0.0, 1.0)
	var a := 1.0 - k
	draw_circle(Vector2.ZERO, lerp(8.0, 54.0, k), Color(0.45, 0.45, 0.47, a * 0.4))
	draw_circle(Vector2.ZERO, lerp(10.0, 40.0, k), Color(1.0, 0.62, 0.18, a * 0.8))
	draw_circle(Vector2.ZERO, lerp(6.0, 24.0, k), Color(1.0, 0.94, 0.55, a * 0.9))
	draw_circle(Vector2.ZERO, lerp(3.0, 11.0, k), Color(1.0, 1.0, 0.95, a))
	for i in sparks.size():
		var p := sparks[i] * spark_spd[i] * k
		draw_circle(p, 2.0, Color(1.0, 0.8, 0.3, a))
