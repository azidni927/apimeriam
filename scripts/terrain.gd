class_name Terrain
extends Node2D

const W := 1152
const H := 648

var mask: Image
var col_img: Image
var tex: ImageTexture
var heights := PackedInt32Array()
var gen_seed := -1   # < 0 = random; >= 0 = fixed (online: shared by the host)

func _ready() -> void:
	_generate()


## Rebuild the terrain from a fixed seed so both online peers get the
## exact same landscape.
func regenerate(new_seed: int) -> void:
	gen_seed = new_seed
	_generate()

func _generate() -> void:
	mask = Image.create(W, H, false, Image.FORMAT_L8)
	col_img = Image.create(W, H, false, Image.FORMAT_RGBA8)
	mask.fill(Color(0, 0, 0))
	col_img.fill(Color(0, 0, 0, 0))
	heights.resize(W)

	# every random draw derives from one base seed -> reproducible online
	var seed_rng := RandomNumberGenerator.new()
	seed_rng.seed = randi() if gen_seed < 0 else gen_seed

	var n1 := FastNoiseLite.new()
	n1.seed = seed_rng.randi()
	n1.frequency = 0.0032
	n1.fractal_octaves = 5

	var n2 := FastNoiseLite.new()
	n2.seed = seed_rng.randi()
	n2.frequency = 0.05

	var base := PackedInt32Array()
	base.resize(W)
	for x in W:
		var v := n1.get_noise_1d(float(x))
		var hy := int(468.0 + v * 58.0)
		hy += int(n2.get_noise_1d(float(x) * 3.0) * 4.0)
		base[x] = clampi(hy, 352, H - 24)

	# flat plateaus / pillars like the reference video
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_rng.randi()
	for i in 5:
		var pw := rng.randi_range(70, 150)
		var px := rng.randi_range(60, W - 60 - pw)
		var py := rng.randi_range(396, 452)
		for x in range(px, px + pw):
			base[x] = py

	# keep spawn zones walkable
	for x in range(0, 200):
		base[x] = clampi(base[x], 440, 480)
	for x in range(480, 640):
		base[x] = clampi(base[x], 420, 470)
	for x in range(860, 1020):
		base[x] = clampi(base[x], 420, 470)

	for x in W:
		var hy := base[x]
		heights[x] = hy
		mask.fill_rect(Rect2i(x, hy, 1, H - hy), Color(1, 1, 1))
		col_img.fill_rect(Rect2i(x, hy + 11, 1, H - hy - 11), Color(0.45, 0.34, 0.22))
		for y in range(hy, mini(hy + 11, H)):
			var dpth := y - hy
			var col: Color
			if dpth == 0:
				col = Color(0.10, 0.17, 0.09)  # dark grass outline like the reference
			elif dpth < 8:
				var hv := float((x * 9301 + y * 49297 + 233280) % 233280) / 233280.0
				col = Color(0.29, 0.58, 0.21).lerp(
						Color(0.45, 0.76, 0.31), hv * 0.75 + float(dpth) / 24.0)
				if (x + y * 3) % 7 == 0:
					col = col.lightened(0.08)
			else:
				col = Color(0.44, 0.38, 0.22).lerp(
						Color(0.45, 0.34, 0.22), float(dpth - 8) / 3.0)
			col_img.set_pixel(x, y, col)

	for i in 2600:
		var x := rng.randi_range(0, W - 1)
		var y := rng.randi_range(heights[x] + 10, H - 1)
		var c := Color(0.39, 0.29, 0.18) if rng.randf() < 0.5 else Color(0.5, 0.39, 0.26)
		col_img.set_pixel(x, y, c)

	tex = ImageTexture.create_from_image(col_img)
	queue_redraw()

func is_solid(x: int, y: int) -> bool:
	if x < 0 or x >= W or y < 0 or y >= H:
		return false
	return mask.get_pixel(x, y).r > 0.5

func ground_y(x: float) -> float:
	return float(heights[clampi(int(x), 0, W - 1)])

func _scan_height(x: int) -> int:
	for y in H:
		if mask.get_pixel(x, y).r > 0.5:
			return y
	return H

func carve_crater(center: Vector2, radius: float) -> void:
	var r := int(ceil(radius))
	var cx := int(center.x)
	var cy := int(center.y)
	var x0 := maxi(cx - r, 0)
	var x1 := mini(cx + r, W - 1)
	var y0 := maxi(cy - r, 0)
	var y1 := mini(cy + r, H - 1)
	if x1 < x0 or y1 < y0:
		return
	var r2 := radius * radius
	for x in range(x0, x1 + 1):
		var dx := x - cx
		var dy2 := r2 - float(dx * dx)
		if dy2 <= 0.0:
			continue
		var dy := int(sqrt(dy2))
		var ys := maxi(cy - dy, y0)
		var ye := mini(cy + dy, y1)
		for y in range(ys, ye + 1):
			if mask.get_pixel(x, y).r > 0.5:
				mask.set_pixel(x, y, Color(0, 0, 0))
				# keep visual: darken dug-out dirt instead of showing a hole
				col_img.set_pixel(x, y, Color(0.28, 0.21, 0.13))
		heights[x] = _scan_height(x)
	tex.update(col_img)
	queue_redraw()

func _draw() -> void:
	if tex:
		draw_texture(tex, Vector2.ZERO)
