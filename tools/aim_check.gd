extends SceneTree
## Touch-aim regression test:
##   godot --headless --path . --script res://tools/aim_check.gd
## Drives a real battle and pushes raw input events through the pipeline:
##   - a tap on the battlefield must NOT start a shot (no click-to-fire)
##   - dragging a finger rotates the barrel by TOUCH_AIM_DEG per pixel
##   - huge drags clamp at 0 / 90 degrees
##   - the emulated mouse motion from the same touch must not fight the drag
##   - releasing the finger (and orphan drags) stop aiming
##   - with touch_ui off, the desktop mouse-aim path still works

const MS := preload("res://scripts/main.gd")

var m: Node
var fails := 0
var checks := 0
var step := 0
var frames := 0
var seen_play := false


func _process(_delta: float) -> bool:
	frames += 1
	match step:
		0:
			var sc := load("res://scenes/main.tscn") as PackedScene
			m = sc.instantiate()
			root.add_child(m)
			step = 1
		1:
			if frames < 3:
				return false
			m.touch_ui = true          # pretend we run on a phone
			m._start_battle()
			step = 2
		2:
			if m.state == MS.S.PLAY and m.player != null:
				seen_play = true
				m.player.angle_deg = 45.0
				m.hud.set_angle(45.0)
				_tap(600, 300)
				step = 3
			elif frames > 600:
				_fail("battle never reached PLAY (state=%s)" % m.state)
				return _finish()
		3:
			if _wait(2):
				return false
			_check("touch press is tracked", m._aim_touch == 7)
			_check("tap on the field does not start a shot", not m.charging)
			_check("still in PLAY after the tap", m.state == MS.S.PLAY)
			# the emulated mouse click of a touch must be refused too
			var mpress := InputEventMouseButton.new()
			mpress.button_index = MOUSE_BUTTON_LEFT
			mpress.pressed = true
			mpress.position = Vector2(600, 300)
			m._unhandled_input(mpress)
			_check("emulated click does not charge on touch", not m.charging)
			_drag(7, 600, 250, Vector2(0, -50))
			step = 4
		4:
			if _wait(2):
				return false
			_check("drag up 50px raises the barrel by 22.5deg (%.1f)" % m.player.angle_deg,
					absf(m.player.angle_deg - 67.5) < 0.5)
			_drag(7, 600, 2250, Vector2(0, 2000))
			step = 5
		5:
			if _wait(2):
				return false
			_check("huge drag down clamps at 0 (%.1f)" % m.player.angle_deg,
					m.player.angle_deg <= 0.01)
			_drag(7, 600, -1750, Vector2(0, -2000))
			step = 6
		6:
			if _wait(2):
				return false
			_check("huge drag up clamps at 90 (%.1f)" % m.player.angle_deg,
					m.player.angle_deg >= 89.99)
			# emulated mouse motion from the touch must not re-aim the barrel
			var mm := InputEventMouseMotion.new()
			mm.position = Vector2(600, 250)
			m._unhandled_input(mm)
			step = 7
		7:
			if _wait(1):
				return false
			_check("mouse motion is ignored while touch aiming (angle %.1f)" % m.player.angle_deg,
					absf(m.player.angle_deg - 90.0) < 0.5)
			_tap_up(7, 600, 250)
			step = 8
		8:
			if _wait(2):
				return false
			_check("finger lift clears the aim touch", m._aim_touch == -1)
			_drag(7, 600, 200, Vector2(0, -400))
			step = 9
		9:
			if _wait(2):
				return false
			_check("orphan drag after release is ignored (angle %.1f)" % m.player.angle_deg,
					absf(m.player.angle_deg - 90.0) < 0.5)
			m.touch_ui = false         # back to desktop behaviour
			var mm2 := InputEventMouseMotion.new()
			mm2.position = Vector2(10, 10)
			m._unhandled_input(mm2)
			step = 10
		10:
			if _wait(1):
				return false
			_check("desktop mouse-aim still works (angle %.1f)" % m.player.angle_deg,
					m.player.angle_deg < 45.0)
			return _finish()
	return false


var _wait_c := 0


func _wait(n: int) -> bool:
	## True = keep waiting this frame; false = waited enough, proceed.
	## The counter resets when the wait completes, so it restarts per step.
	_wait_c += 1
	if _wait_c < n:
		return true
	_wait_c = 0
	return false


func _tap(x: float, y: float) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = 7
	ev.position = Vector2(x, y)
	ev.pressed = true
	Input.parse_input_event(ev)


func _tap_up(idx: int, x: float, y: float) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = idx
	ev.position = Vector2(x, y)
	ev.pressed = false
	Input.parse_input_event(ev)


func _drag(idx: int, x: float, y: float, rel: Vector2) -> void:
	## Delivered straight to the handler: headless has a 0x0 window, so the
	## viewport would scale the relative (real devices scale window->canvas).
	var ev := InputEventScreenDrag.new()
	ev.index = idx
	ev.position = Vector2(x, y)
	ev.relative = rel
	m._unhandled_input(ev)


func _check(what: String, ok: bool) -> void:
	checks += 1
	if ok:
		print("  ok: ", what)
	else:
		_fail(what)


func _fail(what: String) -> void:
	fails += 1
	print("FAIL: ", what)


func _finish() -> bool:
	print("AIM_CHECK: %s (%d checks, %d failed)" % [
			"PASS" if fails == 0 else "FAIL", checks, fails])
	quit(1 if fails > 0 else 0)
	return true
