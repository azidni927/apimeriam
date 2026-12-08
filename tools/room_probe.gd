extends SceneTree
## Connectivity probe: try ENet client connections to several targets and
## report which one completes a handshake with the room host.
##   IRONCLAD_PROBE_TARGET=127.0.0.1|::1|<lan-ip>  (default 127.0.0.1)
##   IRONCLAD_PROBE_PORT=24565

var peer: ENetMultiplayerPeer
var f := 0
var target := "127.0.0.1"
var port := 24565
var done := false


func _initialize() -> void:
	var t := OS.get_environment("IRONCLAD_PROBE_TARGET")
	if not t.is_empty():
		target = t
	var p := OS.get_environment("IRONCLAD_PROBE_PORT")
	if p.is_valid_int():
		port = p.to_int()


func _process(_delta: float) -> bool:
	f += 1
	if f == 2:
		# root.multiplayer is null during _initialize; wire on the first frame
		root.multiplayer.connected_to_server.connect(func() -> void: _finish("CONNECTED"))
		root.multiplayer.connection_failed.connect(func() -> void: _finish("FAILED"))
	elif f == 5:
		peer = ENetMultiplayerPeer.new()
		var err := peer.create_client(target, port)
		if err != OK:
			_finish("CREATE_ERR %d" % err)
			return false
		root.multiplayer.multiplayer_peer = peer
		print("PROBE target=", target, " port=", port, " created")
	elif f > 400:   # ~6.6s no answer
		_finish("TIMEOUT")
	return false


func _finish(msg: String) -> void:
	if done:
		return
	done = true
	print("PROBE ", target, ":", port, " -> ", msg)
	quit(0 if msg == "CONNECTED" else 1)
