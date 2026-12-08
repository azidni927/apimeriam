extends SceneTree
## E2E guest half: wait for the host's code file, join the room, report.
##   godot --headless --path . --script res://tools/room_join.gd
## Env: ROOM_CODE_IN (path to read the code from), ROOM_JOIN_RESULT (output).

const CODE_IN := "D:/temp/opencode/v5/room_code.txt"
const RESULT_OUT := "D:/temp/opencode/v5/room_join_result.txt"

var code_path := CODE_IN
var result_path := RESULT_OUT
var lobby: OnlineLobby
var f := 0
var join_f := -1   # frame at which join_room() was called
var joined_f := -1 # frame at which room_joined fired (linger so the host can see us)
var done := false


func _initialize() -> void:
	if not OS.get_environment("ROOM_CODE_IN").is_empty():
		code_path = OS.get_environment("ROOM_CODE_IN")
	if not OS.get_environment("ROOM_JOIN_RESULT").is_empty():
		result_path = OS.get_environment("ROOM_JOIN_RESULT")
	lobby = OnlineLobby.new()
	root.add_child(lobby)
	lobby.room_joined.connect(func(_c: String) -> void:
		joined_f = f   # don't quit yet: give the host time to register us
		_finish("JOINED"))   # writes the result now; process lingers below
	lobby.room_error.connect(func(r: String) -> void: _finish("ERROR " + r))
	lobby.room_closed.connect(func(r: String) -> void: _finish("CLOSED " + r))


func _process(_delta: float) -> bool:
	f += 1
	if join_f < 0:
		# host publishes the code within a frame or two of creating the room
		if f >= 30 and f % 10 == 0:
			if not FileAccess.file_exists(code_path):
				if f >= 150:
					_finish("NO_CODE")   # host never published
					return false
				return false
			var fio := FileAccess.open(code_path, FileAccess.READ)
			var code := ""
			if fio:
				code = fio.get_as_text().strip_edges()
				fio.close()
			if code.length() == 13:
				print("JOIN code=", code)
				lobby.join_room(code)
				join_f = f
	elif joined_f >= 0:
		if f - joined_f > 300:   # linger ~5s so the host's signals can fire
			quit(0)   # result already written on join; don't let CLOSED overwrite it
			return false
	elif f - join_f > 1200:   # ~20s for the handshake (8s timeout + slack)
		_finish("TIMEOUT")
		return false
	return false


func _finish(msg: String) -> void:
	if done:
		return   # quit() tears the tree down; ignore late signals
	done = true
	var fio := FileAccess.open(result_path, FileAccess.WRITE)
	if fio:
		fio.store_string(msg)
		fio.close()
	print("JOIN ", msg)
	if joined_f >= 0 and msg == "JOINED":
		return   # stay alive briefly so the host can register us
	quit(0 if msg == "JOINED" else 1)
