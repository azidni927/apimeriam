extends SceneTree
## Two rooms living on one machine must BOTH answer the LAN ping, so the
## online list shows more than one entry (each responder takes its own
## DISC_PORT slot instead of the first one locking the rest out):
##   godot --headless --path . --script res://tools/multiroom_check.gd

var fails := 0
var room_a: OnlineLobby
var room_b: OnlineLobby
var scanner: OnlineLobby
var stage := 0
var f := 0


func _initialize() -> void:
	room_a = OnlineLobby.new()
	room_b = OnlineLobby.new()
	scanner = OnlineLobby.new()
	root.add_child(room_a)
	root.add_child(room_b)
	root.add_child(scanner)


func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  ok: " + msg)
	else:
		fails += 1
		print("FAIL: " + msg)


func _process(_delta: float) -> bool:
	f += 1
	match stage:
		0 when f == 3:
			room_a.create_room()
			room_b.create_room()
			stage = 1
		1 when f == 10:
			_check(room_a.state == OnlineLobby.St.HOSTING,
				"room A hosting (%s)" % room_a.code)
			_check(room_b.state == OnlineLobby.St.HOSTING,
				"room B hosting (%s)" % room_b.code)
			_check(not room_a.code.is_empty() and room_a.code != room_b.code,
				"rooms have different codes (%s / %s)" % [room_a.code, room_b.code])
			scanner.start_scan()
			stage = 2
		2:
			var codes := []
			for r in scanner.get_rooms():
				codes.append(String(r["code"]))
			if codes.has(room_a.code) and codes.has(room_b.code):
				_check(true, "both rooms listed (%s)" % str(codes))
				room_a.leave_room()
				room_b.leave_room()
				print("MULTIROOM_CHECK: PASS")
				return true
			elif f > 6000:
				_check(false, "only %d room(s) found: %s (want %s + %s)" % [
					codes.size(), str(codes), room_a.code, room_b.code])
				room_a.leave_room()
				room_b.leave_room()
				print("MULTIROOM_CHECK: FAIL")
				return true
	return false
