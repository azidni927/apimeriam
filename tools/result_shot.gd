extends SceneTree
## Visual proof of the result sequence: start a real battle, force the VICTORY
## (default) or DEFEAT (RESULT_WIN=0) splash, capture the camera fly-in while
## the panel is still hidden and the settled frame, and assert the camera,
## splash art and tank moods.
##   godot --path . --script res://tools/result_shot.gd   (no --headless)

const OUT_DIR := "D:/temp/opencode/v5"

var main
var win := true
var fails := 0
var t := 0.0
var result_t := -100.0
var phase := 0
var mid_path := ""
var final_path := ""
var mood_y0 := 0.0
var mood_rot0 := 0.0


func _initialize() -> void:
	win = OS.get_environment("RESULT_WIN") != "0"
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok: ", what)
	else:
		print("FAIL: ", what)
		fails += 1


func _process(delta: float) -> bool:
	t += delta
	match phase:
		0 when t > 0.1:
			main._start_battle()
			phase = 1
		1 when t > 1.9:
			# intro (1.5 s) is over: wipe the right side for a VICTORY, our
			# own hull for a DEFEAT, then show the result screen for real
			for tk in main.tanks:
				var tank := tk as Tank
				if tank == null:
					continue
				if (win and tank.team == 1) or ((not win) and tank.team == 0):
					tank.take_damage(99999.0)
			main.pending_result = 1 if win else 0
			main._show_result()
			result_t = t
			mid_path = OUT_DIR + ("/result_mid.png" if win else "/result_mid_lose.png")
			final_path = OUT_DIR + ("/result_win.png" if win else "/result_lose.png")
			phase = 2
		2 when t - result_t > 0.33:
			# mid fly-in: camera moving, panel still invisible
			_check(main.cam_on, "camera engaged")
			_check(main.cam_zoom > 1.05 and main.cam_zoom < main.RESULT_ZOOM,
				"camera mid-flight (zoom=%.2f)" % main.cam_zoom)
			var ov = main.hud.result_overlay
			_check(ov.visible and ov.modulate.a < 0.35,
				"panel hidden during the fly-in (a=%.2f)" % ov.modulate.a)
			var img := root.get_texture().get_image()
			img.save_png(mid_path)
			print("saved ", mid_path)
			phase = 3
		3 when t - result_t > 2.3:
			# settled: splash art up, camera parked, moods assigned
			_check(is_equal_approx(main.cam_zoom, main.RESULT_ZOOM),
				"camera parked at zoom %.2f" % main.cam_zoom)
			var sc: Vector2 = root.canvas_transform.get_scale()
			_check(absf(sc.x - main.RESULT_ZOOM) < 0.01,
				"canvas transform follows the zoom (%.2f)" % sc.x)
			var hud = main.hud
			_check(hud.banner != null and hud.banner.visible and hud.banner.texture != null,
				"splash art visible")
			var want_tex := "res://assets/victory_banner.png" if win else "res://assets/defeat_banner.png"
			_check(hud.banner != null and hud.banner.texture != null
				and hud.banner.texture.resource_path == want_tex,
				"splash art is the %s banner" % ("victory" if win else "defeat"))
			_check(not hud.result_label.visible, "text headline replaced by the art")
			_check(hud.result_overlay.modulate.a > 0.97, "panel faded in")
			_check(main.stage_fit.camera_on(), "backdrop rides the camera")
			var p: Tank = main.player
			_check(p != null and p.mood == (1 if win else 2),
				"player mood = %d (want %d)" % [p.mood if p else -1, 1 if win else 2])
			if p:
				mood_y0 = p.body_sprite.position.y
				mood_rot0 = p.body_sprite.rotation
			var img2 := root.get_texture().get_image()
			img2.save_png(final_path)
			print("saved ", final_path)
			phase = 4
		4 when t - result_t > 2.55:
			# the mood must actually be MOVING (hop changes y, sway changes rotation)
			var p: Tank = main.player
			if p != null and win:
				_check(absf(p.body_sprite.position.y - mood_y0) > 0.5,
					"hull is hopping (dy=%.2f)" % absf(p.body_sprite.position.y - mood_y0))
			elif p != null:
				_check(absf(p.body_sprite.rotation - mood_rot0) > 0.004,
					"hull is swaying (drot=%.4f)" % absf(p.body_sprite.rotation - mood_rot0))
			print("RESULT_SHOT: ", "FAIL" if fails else "PASS")
			quit(1 if fails else 0)
			return false
	return false
