extends SceneTree
## E2E host half: create a room, write the code to the shared file, wait for
## the guest to connect, then report and quit.
##   godot --headless --path . --script res://tools/room_host.gd
## Env: ROOM_CODE_OUT (path for the code), IRONCLAD_NO_UPNP=1 (LAN only).

const CODE_OUT := "D:/temp/opencode/v5/room_code.txt"
const RESULT_OUT := "D:/temp/opencode/v5/room_host_result.txt"

var code_path := CODE_OUT
var result_path := RESULT_OUT
var lobby: OnlineLobby
var f := 0
var stage := 0
var done := false


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(CODE_OUT.get_base_dir())
	if not OS.get_environment("ROOM_CODE_OUT").is_empty():
		code_path = OS.get_environment("ROOM_CODE_OUT")
	if not OS.get_environment("ROOM_HOST_RESULT").is_empty():
		result_path = OS.get_environment("ROOM_HOST_RESULT")
	lobby = OnlineLobby.new()
	root.add_child(lobby)
	lobby.room_created.connect(_on_created)
	lobby.opponent_joined.connect(_on_joined)
	lobby.room_error.connect(func(r: String) -> void: _finish("ERROR " + r))
	lobby.room_closed.connect(func(r: String) -> void: _finish("CLOSED " + r))


func _on_created(code: String, lan_only: bool) -> void:
	# first emit is the LAN code, second (if UPnP works) the public one;
	# write only once so the guest never sees a mid-swap code
	if stage > 0:
		return
	stage = 1
	var fio := FileAccess.open(code_path, FileAccess.WRITE)
	if fio:
		fio.store_string(code)
		fio.close()
	print("HOST code=", code, " lan_only=", lan_only)


func _on_joined(_id: int) -> void:
	_finish("JOINED")


func _finish(msg: String) -> void:
	if done:
		return   # quit() tears the tree down -> leave_room emits room_closed
	done = true
	var fio := FileAccess.open(result_path, FileAccess.WRITE)
	if fio:
		fio.store_string(msg)
		fio.close()
	print("HOST ", msg)
	quit(0 if msg == "JOINED" else 1)


func _process(_delta: float) -> bool:
	f += 1
	if f == 1:
		lobby.create_room()
	elif f > 900:   # ~15s: no guest showed up
		_finish("TIMEOUT")
		return false
	return false
