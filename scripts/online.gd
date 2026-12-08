class_name OnlineLobby
extends Node
## Room lobby over ENet: the host creates a room and shares its code; a
## friend joins with that code.  The code is Crockford base32 over
## (IPv4, port), so no matchmaking server is needed - the address travels
## with the code.  The host runs UPnP off-thread to forward the UDP port
## and learn its public address; when UPnP can't (disabled, or the router
## refuses), the public address is fetched over HTTPS instead and the code
## works once the host forwards the UDP port by hand.  Networks behind
## (carrier) NAT stay honestly LAN-only - the UI says so.
##
## Rooms carry metadata for the room list (map, Public/Private, name) and
## a private room gates entry behind a PIN that main.gd checks over RPC.
## Seats (player vs spectator) are booked here so the advertised player
## count never counts a viewer as an opponent.

signal room_created(code: String, lan_only: bool)
signal room_joined(code: String)
signal room_error(reason: String)
signal opponent_joined(id: int)
signal opponent_left(id: int)
signal room_closed(reason: String)
signal rooms_refresh          # the LAN room list changed (scan results)
## The internet address settled after UPnP (mode: "manual" = a code that works
## after a manual port forward, "none" = this network can't be reached online).
signal net_status(mode: String, code: String, host_ip: String, port: int, reason: String)

enum St { IDLE, HOSTING, CONNECTING, JOINED }

const PORT_BASE := 24565
const PORT_TRIES := 10
const MAX_SPECTATORS := 5     # viewers per room (main.gd's room_auth enforces it)
## ENet connection cap: the guest + MAX_SPECTATORS viewers + headroom for peers that
## are still connecting / typing a PIN / about to be turned away (those hold a slot).
const MAX_PEERS := 16
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"  # Crockford base32
const DEFAULT_CONNECT_TIMEOUT := 8.0

# LAN room list: the host answers broadcast pings with its room info so the
# online screen can show a live list (like a server browser, no server).
const DISC_PORT := 24590
const DISC_SLOTS := 8             # rooms on one machine spread over these ports
const DISC_PING := "IC_PING"
const DISC_INFO := "IC_INFO"
const ROOM_TTL := 7.0         # seconds a listed room survives without an answer (3 missed pings)
const KEEP_EVERY := 2.0       # while the online screen is open, ping the LAN this often

var state: St = St.IDLE
var code := ""
var lan_code := ""            # LAN variant of the code (list replies use it)
var is_host := false
var lan_only := true          # no usable internet address (yet): LAN friends only
var net_manual := false       # the internet code still needs a manual port forward
var net_port := 0             # the port the internet code points at (0 = none)
var battle_running := false   # main.gd: a duel is in progress in this room
## True when the last room_closed came from the HOST dropping us (not from us leaving).
## main.gd uses it to let a seated player take the room over instead of being kicked out.
var host_dropped := false
var connect_timeout := DEFAULT_CONNECT_TIMEOUT
# ---- room metadata (advertised through the LAN discovery reply)
var room_map := 0             # index into MainMenu.MAPS
var room_type := "PUBLIC"     # PUBLIC | PRIVATE (private rooms need the PIN)
var room_name := ""           # display name shown in the room list
var room_hp := 200            # HP every tank starts with in this room (host's pick)
var room_pin := ""            # private-room PIN (host only, never advertised)
var seats: Dictionary = {}    # peer id -> seat: 1 = player, -1 = spectator

var _connect_t := 0.0
var _upnp_gen := 0
var _netip_gen := 0           # guards late HTTPS answers for a room we left
var _netip_port := 0
var _threads: Array[Thread] = []
var _disc: PacketPeerUDP      # host side of the room list
var _disc_port := -1          # slot this room answered on (DISC_PORT + n)
var _scan: PacketPeerUDP      # client side (scanner)
var _scan_t := 0.0
var _scan_gap := 0.0
var _scan_keep := false       # online screen open: keep scanning so the list stays live
var _keep_gap := 0.0
var _rooms: Dictionary = {}   # code -> {players, state, t}


func _ready() -> void:
	var t := OS.get_environment("IRONCLAD_CONNECT_TIMEOUT")
	if t.is_valid_float() and t.to_float() > 0.0:
		connect_timeout = t.to_float()
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func _exit_tree() -> void:
	leave_room()
	for t in _threads:
		t.wait_to_finish()
	_threads.clear()


func _process(delta: float) -> void:
	if state == St.CONNECTING:
		_connect_t += delta
		if _connect_t >= connect_timeout:
			state = St.IDLE
			_reset_peer()
			room_error.emit("Couldn't reach that room")
	_disc_poll()
	_scan_poll(delta)


# ------------------------------------------------------------------ actions

## Host: open an ENet server, map the port with UPnP and emit the code.
## opts (all optional): {"map": int, "type": "PUBLIC"|"PRIVATE",
## "name": String, "pin": String} - the room list advertises map/type/name,
## a PRIVATE room additionally requires the PIN before a peer gets a seat.
func create_room(opts: Dictionary = {}) -> void:
	if state != St.IDLE:
		return
	room_map = int(opts.get("map", 0))
	room_type = "PRIVATE" if String(opts.get("type", "PUBLIC")).to_upper() == "PRIVATE" \
		else "PUBLIC"
	room_name = sanitize_name(String(opts.get("name", "")))
	room_hp = int(opts.get("hp", 200))
	room_pin = normalize_pin(String(opts.get("pin", "")))
	if is_private() and room_pin.is_empty():
		room_pin = random_pin()   # the UI left it blank: mint one here
	seats.clear()
	host_dropped = false
	_netip_gen += 1   # any address lookup still running belongs to an old room
	var peer := ENetMultiplayerPeer.new()
	var port := -1
	for i in PORT_TRIES:
		if peer.create_server(PORT_BASE + i, MAX_PEERS) == OK:
			port = PORT_BASE + i
			break
	if port < 0:
		room_error.emit("Could not open a room (ports busy)")
		return
	multiplayer.multiplayer_peer = peer
	state = St.HOSTING
	is_host = true
	lan_only = true          # internet status is unknown until UPnP answers
	net_manual = false
	net_port = 0
	_upnp_start(port)
	# LAN code first so the UI is instant; upgraded when UPnP answers.
	lan_code = encode_address(lan_ip(), port)
	code = lan_code
	_disc_start()
	room_created.emit(code, true)


## Client: connect to the room carried by the code.
func join_room(raw: String) -> void:
	if state != St.IDLE:
		return
	var addr := decode_code(raw)
	if addr.is_empty():
		room_error.emit("Invalid room code")
		return
	var ip := String(addr.ip)
	host_dropped = false
	# a code that points at a public address means we're joining over the
	# internet; a private one means the host is on our network (or offline)
	lan_only = not _is_public_ip(ip)
	# joining on the same machine: talk to loopback instead of the LAN IP
	# (APIPA/virtual-adapter addresses often don't loop back at all)
	if _is_local_ip(ip):
		ip = "127.0.0.1"
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(ip, int(addr.port)) != OK:
		room_error.emit("Could not start connecting")
		return
	multiplayer.multiplayer_peer = peer
	state = St.CONNECTING
	is_host = false
	_connect_t = 0.0
	code = raw.strip_edges().to_upper()


## Close the peer and return to IDLE (silent for the local user).
func leave_room() -> void:
	if state == St.IDLE:
		return
	var was_host := is_host
	host_dropped = false
	state = St.IDLE
	is_host = false
	code = ""
	lan_code = ""
	lan_only = true
	net_manual = false
	net_port = 0
	room_map = 0
	room_type = "PUBLIC"
	room_name = ""
	room_hp = 200
	room_pin = ""
	seats.clear()
	_netip_gen += 1   # drop an address lookup still in flight for this room
	_disc_stop()
	_reset_peer(was_host)   # only a leaving HOST may poke the peer: on a client
	                        # that lost its host the ENet peer is already dead
	if was_host:
		room_closed.emit("Room closed")


## Close the peer and return to IDLE.  tell_peers: we are the HOST leaving on
## purpose - drop every client right now so a seated player notices at once
## (and can take the room over).
func _reset_peer(tell_peers := false) -> void:
	var p := multiplayer.multiplayer_peer
	if p:
		# Host leaving: tell every client right now (instead of letting them time out),
		# so a seated player notices at once and can take the room over.
		if tell_peers and p is ENetMultiplayerPeer and multiplayer.is_server():
			for id in multiplayer.get_peers():
				(p as ENetMultiplayerPeer).disconnect_peer(id, true)
		p.close()
		multiplayer.multiplayer_peer = null


# ------------------------------------------------------------------ UPnP

func _upnp_start(port: int) -> void:
	if OS.get_environment("IRONCLAD_NO_UPNP") == "1" or DisplayServer.get_name() == "headless":
		return   # tests / servers: stay on the LAN code
	_upnp_gen += 1
	var gen := _upnp_gen
	var th := Thread.new()
	_threads.append(th)
	th.start(_upnp_worker.bind(port, gen))


func _upnp_worker(port: int, gen: int) -> void:
	var ext := ""
	var mapped := false
	var upnp := UPNP.new()
	if upnp.discover(2500) == UPNP.UPNP_RESULT_SUCCESS:
		var gw := upnp.get_gateway()
		if gw and gw.is_valid_gateway():
			# ask for the WAN address FIRST: it is what reveals CGNAT /
			# double-NAT even when the mapping itself reports success
			ext = upnp.query_external_address()
			mapped = upnp.add_port_mapping(port, port, "IRONCLAD", "UDP") \
				== UPNP.UPNP_RESULT_SUCCESS
	_upnp_done.call_deferred(ext, mapped, port, gen)


func _upnp_done(ext: String, mapped: bool, port: int, gen: int) -> void:
	if gen != _upnp_gen or state != St.HOSTING:
		return   # room already left while UPnP was discovering
	if mapped and _is_public_ip(ext):
		# the router mapped the port and its WAN side is a real address:
		# the shared code is reachable from the internet right away
		lan_only = false
		net_manual = false
		code = encode_address(ext, port)
		room_created.emit(code, false)
		return
	if not ext.is_empty() and not _is_public_ip(ext):
		# the gateway answered but its WAN side is private / CGNAT: no
		# forward on THIS router can open a path to the room
		net_status.emit("none", "", lan_ip(), port,
			"cgnat" if ext.begins_with("100.") else "nat")
		return
	# UPnP is off (or refused the mapping): find the public address the
	# HTTPS way and hand the host a code that works after a port forward
	_netip_start(port, mapped)


# --------------------------------------------- public address over HTTPS

const NETIP_URLS := [
	"https://api.ipify.org",
	"https://icanhazip.com",
	"https://checkip.amazonaws.com",
]

## Ask a few echo services what address this machine reaches the internet
## from.  Only used when UPnP couldn't: the answer either becomes a code
## the host can use after forwarding the port by hand, or proof that this
## network can't be joined online at all.
func _netip_start(port: int, mapped: bool) -> void:
	if OS.get_environment("IRONCLAD_NO_NETIP") == "1":
		net_status.emit("none", "", lan_ip(), port, "unknown")
		return
	_netip_gen += 1
	_netip_port = port
	_netip_fetch(_netip_gen, mapped, 0)


func _netip_fetch(gen: int, mapped: bool, attempt: int) -> void:
	if attempt >= NETIP_URLS.size():
		net_status.emit("none", "", lan_ip(), _netip_port, "unknown")
		return
	var req := HTTPRequest.new()
	req.timeout = 6.0
	add_child(req)
	req.request_completed.connect(_on_netip_response.bind(req, gen, mapped, attempt))
	if req.request(NETIP_URLS[attempt]) != OK:
		req.queue_free()
		_netip_fetch(gen, mapped, attempt + 1)


func _on_netip_response(result: int, http_code: int, _headers: PackedStringArray,
		body: PackedByteArray, req: HTTPRequest, gen: int, mapped: bool,
		attempt: int) -> void:
	req.queue_free()
	if gen != _netip_gen or state != St.HOSTING:
		return   # the room changed or was left while we were asking
	var ip := body.get_string_from_utf8().strip_edges()
	if result == HTTPRequest.RESULT_SUCCESS and http_code == 200 \
			and ip.is_valid_ip_address():
		_netip_ok(ip, mapped, gen)
	else:
		_netip_fetch(gen, mapped, attempt + 1)   # try the next echo service


func _netip_ok(ip: String, mapped: bool, gen: int) -> void:
	if gen != _netip_gen or state != St.HOSTING:
		return
	if not _is_public_ip(ip):
		# the address our traffic leaves through is private / carrier NAT:
		# forwarding on this router cannot expose the room
		net_status.emit("none", "", lan_ip(), _netip_port,
			"cgnat" if ip.begins_with("100.") else "nat")
		return
	if mapped:
		# UPnP had mapped the port after all: full auto internet code
		lan_only = false
		net_manual = false
		code = encode_address(ip, _netip_port)
		room_created.emit(code, false)
		return
	lan_only = false
	net_manual = true
	net_port = _netip_port
	code = encode_address(ip, _netip_port)
	net_status.emit("manual", code, lan_ip(), _netip_port, "")


## The instruction line shown while the internet code still needs a manual
## port forward ("" when there is nothing to explain).
func net_hint() -> String:
	if not net_manual:
		return ""
	return ("Forward UDP %d to %s on your router, then internet friends " +
		"can join with this code. WiFi friends: use the room list.") \
		% [net_port, lan_ip()]


## A real, reachable-from-the-internet IPv4 (rejects private ranges,
## link-local, loopback and carrier-grade NAT 100.64/10).
static func _is_public_ip(ip: String) -> bool:
	if not ip.is_valid_ip_address() or ip.contains(":"):
		return false
	var p := ip.split(".")
	var a := int(p[0])
	var b := int(p[1])
	if a == 0 or a == 10 or a == 127 or a >= 224:
		return false
	if a == 100 and b >= 64 and b <= 127:
		return false   # carrier-grade NAT
	if a == 169 and b == 254:
		return false   # link-local / APIPA
	if a == 172 and b >= 16 and b <= 31:
		return false
	if a == 192 and b == 168:
		return false
	return true


# ------------------------------------------------------- LAN room list

## Host side: answer IC_PING broadcasts with the room's current info.
## Several rooms may live on one machine (test rigs, multiple windows), so
## the responder takes the first free slot of DISC_PORT..DISC_PORT_MAX and
## the scanner pings every slot — otherwise only the first room would ever
## answer and the list would show a single entry.
func _disc_start() -> void:
	if OS.get_environment("IRONCLAD_NO_DISC") == "1":
		return
	_disc = null
	_disc_port = -1
	for i in DISC_SLOTS:
		var s := PacketPeerUDP.new()
		if s.bind(DISC_PORT + i) == OK:
			_disc = s
			_disc_port = DISC_PORT + i
			break
	if _disc == null:
		return   # every slot on this machine is taken by other rooms
	if _disc.has_method("set_broadcast_enabled"):
		_disc.call("set_broadcast_enabled", true)


func _disc_stop() -> void:
	if _disc:
		_disc.close()
		_disc = null


func _disc_poll() -> void:
	if _disc == null:
		return
	var guard := 0
	while _disc.get_available_packet_count() > 0 and guard < 16:
		guard += 1
		var msg := _disc.get_packet().get_string_from_utf8()
		if not msg.begins_with(DISC_PING):
			continue
		var players := player_count() if state == St.HOSTING else 1
		var st := "BATTLE" if battle_running else "WAITING"
		# v2 reply: |map|type|name appended, v3: |spectators, v4: |hp (older clients ignore the tail)
		var reply := "%s|%s|%d|%s|%d|%s|%s|%d|%d" % [DISC_INFO,
			lan_code if not lan_code.is_empty() else code, players, st,
			room_map, room_type, sanitize_name(room_name), spectator_count(), room_hp]
		_disc.set_dest_address(_disc.get_packet_ip(), _disc.get_packet_port())
		_disc.put_packet(reply.to_utf8_buffer())


## Client side: ping the LAN for ~1.5s and collect room replies.
func start_scan() -> void:
	# a host may scan too (the room list shows its own room as well);
	# only peers that are mid-connect/join stay out of the list
	if state == St.CONNECTING or state == St.JOINED:
		return
	if _scan == null:
		_scan = PacketPeerUDP.new()
		if _scan.bind(0) != OK:
			_scan = null
			return
		if _scan.has_method("set_broadcast_enabled"):
			_scan.call("set_broadcast_enabled", true)
	_scan_t = 1.5
	_scan_gap = 0.0
	_keep_gap = KEEP_EVERY
	_disc_ping()


func is_scanning() -> bool:
	return _scan_t > 0.0


## The online screen opened (on) or closed (off).  While on, the LAN is pinged every
## KEEP_EVERY seconds, so rooms stay listed, new ones show up by themselves and a
## room only disappears once its host stops answering.  Also what REFRESH calls.
func watch_rooms(on: bool) -> void:
	_scan_keep = on
	if on:
		start_scan()   # an immediate burst, the list itself is never cleared


func _disc_ping() -> void:
	if _scan == null:
		return
	var payload := DISC_PING.to_utf8_buffer()
	# limited broadcast reaches the LAN; loopback covers same-machine tests.
	# every slot is pinged so rooms that had to take a higher port answer too.
	for i in DISC_SLOTS:
		var port := DISC_PORT + i
		_scan.set_dest_address("255.255.255.255", port)
		_scan.put_packet(payload)
		_scan.set_dest_address("127.0.0.1", port)
		_scan.put_packet(payload)


func _scan_poll(delta: float) -> void:
	if _scan == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var changed := false
	var burst := _scan_t > 0.0
	if burst:
		_scan_t -= delta
		_scan_gap -= delta
		if _scan_gap <= 0.0:
			_scan_gap = 0.4
			_disc_ping()
	elif _scan_keep:
		_keep_gap -= delta
		if _keep_gap <= 0.0:
			_keep_gap = KEEP_EVERY
			_disc_ping()
	if burst or _scan_keep:
		var guard := 0
		while _scan.get_available_packet_count() > 0 and guard < 16:
			guard += 1
			var msg := _scan.get_packet().get_string_from_utf8()
			if not msg.begins_with(DISC_INFO + "|"):
				continue
			var p := msg.split("|")
			if p.size() < 4 or String(p[1]).is_empty():
				continue
			_rooms[String(p[1])] = {
				"players": int(p[2]),
				"state": String(p[3]),
				"t": now,
				# v2 fields; .get() keeps old-format replies working
				"map": int(p[4]) if p.size() > 4 and String(p[4]).is_valid_int() else 0,
				"type": String(p[5]).to_upper() if p.size() > 5 else "PUBLIC",
				"name": String(p[6]) if p.size() > 6 else "",
				"spectators": int(p[7]) if p.size() > 7 and String(p[7]).is_valid_int() else 0,
				"hp": int(p[8]) if p.size() > 8 and String(p[8]).is_valid_int() else 0,
			}
			changed = true
		if burst and _scan_t <= 0.0:
			changed = true   # publish the final list of this scan pass
	# a room leaves the list only after its host stopped answering for ROOM_TTL
	for k in _rooms.keys():
		if now - float(_rooms[k]["t"]) > ROOM_TTL:
			_rooms.erase(k)
			changed = true
	if changed:
		rooms_refresh.emit()


## Rooms found by the last scan, waiting rooms first.
func get_rooms() -> Array:
	var out := []
	for k in _rooms:
		out.append({
			"code": String(k),
			"players": int(_rooms[k]["players"]),
			"state": String(_rooms[k]["state"]),
			"map": int(_rooms[k].get("map", 0)),
			"type": String(_rooms[k].get("type", "PUBLIC")),
			"name": String(_rooms[k].get("name", "")),
			"spectators": int(_rooms[k].get("spectators", 0)),
			"hp": int(_rooms[k].get("hp", 0)),
		})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if String(a["state"]) != String(b["state"]):
			return String(a["state"]) == "WAITING"
		return String(a["code"]) < String(b["code"]))
	return out


# ------------------------------------------------------- seats / room meta

## True when entry needs the room PIN (main.gd gates it over RPC).
func is_private() -> bool:
	return room_type == "PRIVATE"


## Players the room list advertises: the host plus a granted player seat.
## Spectators are deliberately left out so a full-looking room (2/2) means
## "both duel slots are taken", never "someone is watching".
func player_count() -> int:
	var n := 1   # the host always sits at seat 0
	for s in seats.values():
		if int(s) >= 0:
			n += 1
	return n


## Viewers currently seated (seat -1).
func spectator_count() -> int:
	var n := 0
	for s in seats.values():
		if int(s) < 0:
			n += 1
	return n


## True once the player seat (seat 1) has been handed out.
func seat1_taken() -> bool:
	for s in seats.values():
		if int(s) >= 0:
			return true
	return false


## Book a seat for a connected peer (1 = player, -1 = spectator).
func assign_seat(peer_id: int, seat: int) -> void:
	seats[peer_id] = seat


func free_seat(peer_id: int) -> void:
	seats.erase(peer_id)


func seat_of(peer_id: int) -> int:
	return int(seats.get(peer_id, -2))   # -2 = unknown peer


## Does this PIN open the room?  Public rooms accept anything.
func pin_ok(pin: String) -> bool:
	if not is_private():
		return true
	return normalize_pin(pin) == room_pin


## Strip formatting a human may type into the PIN field.
static func normalize_pin(raw: String) -> String:
	return raw.strip_edges().to_upper().replace("-", "").replace(" ", "")


## Mint a readable 6-char PIN from the room-code alphabet (no I/L/O/U).
static func random_pin() -> String:
	var s := ""
	for i in 6:
		s += ALPHABET[randi() % ALPHABET.length()]
	return s


## Room names travel in a "|" delimited packet: no pipes, no breaks, capped.
static func sanitize_name(raw: String) -> String:
	var s := raw.replace("|", "/").replace("\n", " ").replace("\r", " ").strip_edges()
	return s.substr(0, 24)


# ------------------------------------------------------------- multiplayer

func _on_connected() -> void:
	state = St.JOINED
	room_joined.emit(code)


func _on_connection_failed() -> void:
	state = St.IDLE
	is_host = false
	_reset_peer()
	room_error.emit("Couldn't reach that room")


func _on_server_disconnected() -> void:
	if state == St.IDLE:
		return
	var was_host := is_host
	state = St.IDLE
	is_host = false
	code = ""
	host_dropped = not was_host   # a client lost its host
	_reset_peer()
	room_closed.emit("Host closed the room" if was_host else "Host left the room")


func _on_peer_connected(id: int) -> void:
	if state == St.HOSTING and id != 1:
		opponent_joined.emit(id)


func _on_peer_disconnected(id: int) -> void:
	if state == St.HOSTING and id != 1:
		opponent_left.emit(id)


# ------------------------------------------------------------------- codec

## "a.b.c.d:port" -> "XXXX-XXXX" (Crockford base32, 32+16 bits + checksum).
static func encode_address(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4 or port < 1 or port > 65535:
		return ""
	var v := 0
	for p in parts:
		var n := int(p)
		if n < 0 or n > 255:
			return ""
		v = (v << 8) | n
	v = (v << 16) | port
	v = (v << 5) | _checksum(v)  # 48+5 = 53 bits -> 11 base32 chars (2 pad)
	var s := ""
	for i in range(11):
		s = ALPHABET[(v >> (5 * i)) & 31] + s
	# grouped 4-4-3 so the code is easy to read aloud; decode ignores dashes
	return s.substr(0, 4) + "-" + s.substr(4, 4) + "-" + s.substr(8)


## "XXXX-XXXX" -> {ip, port}; empty Dictionary when invalid.
static func decode_code(raw: String) -> Dictionary:
	var s := raw.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if s.length() != 11:
		return {}
	var v := 0
	for i in range(11):
		var d := ALPHABET.find(s[i])
		if d < 0:
			return {}
		v = (v << 5) | d
	if (v & 31) != _checksum(v >> 5):
		return {}
	var data := v >> 5           # strip the checksum char (last one)
	var port := data & 0xFFFF
	var ipn := (data >> 16) & 0xFFFFFFFF
	if port < 1:
		return {}
	var ip := "%d.%d.%d.%d" % [(ipn >> 24) & 255, (ipn >> 16) & 255,
		(ipn >> 8) & 255, ipn & 255]
	return {"ip": ip, "port": port}


static func _checksum(data: int) -> int:
	var cs := 0
	for i in range(10):
		cs = (cs + ((data >> (5 * i)) & 31)) % 32
	return cs


## First usable IPv4 of this machine (the LAN address).  Private ranges win
## over APIPA (169.254.x) so the shared code points at a real interface.
static func lan_ip() -> String:
	var apipa := ""
	for a in IP.get_local_addresses():
		if a.contains(":"):
			continue   # IPv6
		if a.begins_with("127."):
			continue
		if a.begins_with("169.254."):
			if apipa.is_empty():
				apipa = a
			continue
		return a   # 10./172.16-31./192.168. or public
	return apipa if not apipa.is_empty() else "127.0.0.1"


## True when the address belongs to this machine (same-machine join).
static func _is_local_ip(ip: String) -> bool:
	if ip.begins_with("127."):
		return true
	for a in IP.get_local_addresses():
		if a == ip:
			return true
	return false
