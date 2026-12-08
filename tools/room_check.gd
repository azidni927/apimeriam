extends SceneTree
## Headless check for the room-code codec + lobby lifecycle:
##   godot --headless --path . --script res://tools/room_check.gd
## Verifies: encode/decode roundtrip, checksum catches typos, bad input is
## rejected, and create_room/leave_room move the lobby through its states.
## The codec half runs in _initialize; the lobby half needs the tree to be
## running (Node.multiplayer is null before the first frame).

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

var fails := 0
var lobby: OnlineLobby
var stage := 0
var f := 0
var created_code := ""
var created_lan := true
var err := ""


func _initialize() -> void:
	# ---------------------------------------------------------- codec shape
	var ips := ["192.168.1.42", "10.0.0.1", "255.255.255.255", "8.8.8.8",
		"127.0.0.1", "0.0.0.1"]
	var ports := [1, 24565, 65535, 24574]
	for ip in ips:
		for p in ports:
			var code := OnlineLobby.encode_address(ip, p)
			if code.is_empty():
				_check(false, "encode empty for %s:%d" % [ip, p])
				continue
			_check(code.length() == 13 and code.count("-") == 2,
				"code format %s" % code)
			for ch in code:
				if ch != "-" and ALPHABET.find(ch) < 0:
					_check(false, "bad char '%s' in %s" % [ch, code])
			var back := OnlineLobby.decode_code(code)
			_check(back.get("ip", "") == ip and int(back.get("port", 0)) == p,
				"roundtrip %s:%d -> %s" % [ip, p, code])
	# dashes/spaces/lowercase must not matter (human transcription)
	var c0 := OnlineLobby.encode_address("192.168.1.42", 24565)
	var messy := "  " + c0.to_lower().replace("-", " - ") + " "
	_check(OnlineLobby.decode_code(messy).get("ip", "") == "192.168.1.42",
		"messy transcription accepted")

	# ------------------------------------------------------------ rejections
	for b in ["", "ABC", "0000-0000-000", "!!!!!!!!!!!", "ZZZZ-ZZZZ-ZZZ"]:
		_check(OnlineLobby.decode_code(b).is_empty(), "reject '%s'" % b)
	# valid alphabet but wrong checksum: flip one char
	var flipped := c0.substr(0, 1)
	flipped += "0" if c0.substr(1, 1) != "0" else "1"
	flipped += c0.substr(2)
	_check(OnlineLobby.decode_code(flipped).is_empty(), "checksum catches '%s'" % flipped)

	# -------------------------------------------------- internet reachability
	# gates whether a host may advertise an internet code at all
	for pub in ["8.8.8.8", "1.1.1.1", "203.0.113.7", "100.63.0.1", "172.15.0.1"]:
		_check(OnlineLobby._is_public_ip(pub), "public accepted '%s'" % pub)
	for priv in ["10.0.0.1", "192.168.1.42", "172.16.0.1", "172.31.255.255",
			"127.0.0.1", "169.254.1.2", "100.64.0.1", "100.127.255.254",
			"0.0.0.0", "224.0.0.1", "255.255.255.255", "not-an-ip", ""]:
		_check(not OnlineLobby._is_public_ip(priv), "private rejected '%s'" % priv)

	# -------------------------------------------------------- lobby lifecycle
	lobby = OnlineLobby.new()
	root.add_child(lobby)
	lobby.room_created.connect(func(c: String, lan: bool) -> void:
		created_code = c
		created_lan = lan)
	lobby.room_error.connect(func(r: String) -> void: err = r)


func _process(_delta: float) -> bool:
	f += 1
	match stage:
		0 when f == 3:
			_check(lobby.state == OnlineLobby.St.IDLE, "lobby idle at start")
			lobby.create_room()
			stage = 1
		1 when f == 5:
			_check(lobby.state == OnlineLobby.St.HOSTING and lobby.is_host,
				"create_room hosts (state=%d)" % lobby.state)
			_check(not created_code.is_empty() and created_code == lobby.code,
				"room_created emitted code %s" % created_code)
			var addr := OnlineLobby.decode_code(lobby.code)
			_check(int(addr.get("port", 0)) >= OnlineLobby.PORT_BASE,
				"code carries live port (%s)" % str(addr))
			# second create while hosting must be a no-op
			lobby.create_room()
			_check(lobby.state == OnlineLobby.St.HOSTING, "double create is a no-op")
			if OS.get_environment("IRONCLAD_NO_DISC") == "1":
				lobby.leave_room()
				_check(lobby.state == OnlineLobby.St.IDLE and not lobby.is_host
					and lobby.code.is_empty(), "leave_room resets")
				lobby.leave_room()   # twice is harmless
				stage = 2
			else:
				# scan the LAN: our own room must show up in the list
				lobby.start_scan()
				stage = 3
		3:
			var found := lobby.get_rooms()
			if not found.is_empty():
				_check(String(found[0]["code"]) == lobby.code,
					"discovery lists our room (%s)" % str(found[0]))
				_check(int(found[0]["players"]) == 1 and String(found[0]["state"]) == "WAITING",
					"list shows1 player / WAITING (%s)" % str(found[0]))
				lobby.leave_room()
				_check(lobby.state == OnlineLobby.St.IDLE and not lobby.is_host
					and lobby.code.is_empty(), "leave_room resets")
				lobby.leave_room()   # twice is harmless
				stage = 2
			elif f > 6000:
				_check(false, "discovery found nothing on this machine")
				lobby.leave_room()
				stage = 2
			elif not lobby.is_scanning():
				lobby.start_scan()   # no reply yet: ping again
		2:
			# joining with garbage must error and stay IDLE
			err = ""
			lobby.join_room("not-a-code")
			_check(err.contains("Invalid") and lobby.state == OnlineLobby.St.IDLE,
				"bad join rejected (err='%s' state=%d)" % [err, lobby.state])
			# a second host on the same machine must take the next free port
			var lobby2 := OnlineLobby.new()
			root.add_child(lobby2)
			var err2 := ""
			lobby2.room_error.connect(func(r: String) -> void: err2 = r)
			lobby2.create_room()
			_check(lobby2.state == OnlineLobby.St.HOSTING or not err2.is_empty(),
				"second host hosted or errored (state=%d err='%s')" % [lobby2.state, err2])
			lobby2.leave_room()
			lobby2.free()
			print("ROOM_CHECK: ", "FAIL" if fails else "PASS")
			quit(1 if fails else 0)
			return false
	return false


func _check(cond: bool, what: String) -> void:
	if cond:
		print("  ok: ", what)
	else:
		print("FAIL: ", what)
		fails += 1
