class_name OnlineLobby
extends Node
## Online room lobby supporting two transports transparently:
##
## 1. WebSocket Relay Server (default for internet play, e.g. https://meriam.projectar.web.id):
##    Works behind any NAT / CGNAT / mobile data without UPnP or port-forwarding.
##    Rooms get a short 6-char Crockford base32 code (XXX-XXX) and appear in the
##    global room list fetched from GET /api/rooms.
##
## 2. Direct LAN / ENet fallback (used when IRONCLAD_LAN_ONLY=1, in headless tests
##    without an explicit server URL, or when joining a legacy 11-char XXXX-XXXX-XXX
##    LAN code).  LAN broadcast discovery still runs alongside the global list so
##    local WiFi rooms stay visible even offline.
##
## Rooms carry metadata for the room list (map, Public/Private, name, HP) and
## a private room gates entry behind a PIN that main.gd checks over RPC.
## Seats (player vs spectator) are booked here so the advertised player
## count never counts a viewer as an opponent.

signal room_created(code: String, lan_only: bool)
signal room_joined(code: String)
signal room_error(reason: String)
signal opponent_joined(id: int)
signal opponent_left(id: int)
signal room_closed(reason: String)
signal rooms_refresh          # the room list changed (relay and/or LAN scan)
## The internet address settled after UPnP (legacy ENet mode only).
signal net_status(mode: String, code: String, host_ip: String, port: int, reason: String)

enum St { IDLE, HOSTING, CONNECTING, JOINED }

const DEFAULT_RELAY_URL := "https://meriam.projectar.web.id"
const RELAY_POLL_EVERY := 2.5

const PORT_BASE := 24565
const PORT_TRIES := 10
const MAX_SPECTATORS := 5     # viewers per room (main.gd's room_auth enforces it)
## Connection cap: the guest + MAX_SPECTATORS viewers + headroom for peers that
## are still connecting / typing a PIN / about to be turned away (those hold a slot).
const MAX_PEERS := 16
const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"  # Crockford base32
const DEFAULT_CONNECT_TIMEOUT := 10.0

# LAN room list: the host answers broadcast pings with its room info so the
# online screen can show local WiFi rooms too.
const DISC_PORT := 24590
const DISC_SLOTS := 8             # rooms on one machine spread over these ports
const DISC_PING := "IC_PING"
const DISC_INFO := "IC_INFO"
const ROOM_TTL := 7.0         # seconds a listed LAN room survives without an answer
const KEEP_EVERY := 2.0       # while the online screen is open, ping/poll this often

var state: St = St.IDLE
var code := ""
var lan_code := ""            # LAN variant of the code (list replies use it)
var is_host := false
var lan_only := true          # false when hosted/joined via internet relay or public IP
var net_manual := false       # legacy ENet: internet code needs manual port forward
var net_port := 0             # legacy ENet: port the internet code points at (0 = none)
var battle_running := false:  # main.gd: a duel is in progress in this room
	set(v):
		if battle_running == v:
			return
		battle_running = v
		_relay_sync_meta()
## True when the last room_closed came from the HOST dropping us (not from us leaving).
## main.gd uses it to let a seated player take the room over instead of being kicked out.
var host_dropped := false
var connect_timeout := DEFAULT_CONNECT_TIMEOUT
var relay_url := DEFAULT_RELAY_URL
# ---- room metadata (advertised through the relay / LAN discovery)
var room_map := 0             # index into MainMenu.MAPS
var room_type := "PUBLIC"     # PUBLIC | PRIVATE (private rooms need the PIN)
var room_name := ""           # display name shown in the room list
var room_hp := 200            # HP every tank starts with in this room (host's pick)
var room_pin := ""            # private-room PIN (host only, never advertised)
var seats: Dictionary = {}    # peer id -> seat: 1 = player, -1 = spectator

var _force_lan_only := false
var _relay_peer: RelayMultiplayerPeer = null
var _relay_creating := false
var _relay_closed_reason := ""
var _relay_req: HTTPRequest = null
var _relay_req_busy := false
var _relay_poll_t := 0.0
var _relay_rooms: Array = []

var _connect_t := 0.0
var _upnp_gen := 0
var _netip_gen := 0           # guards late HTTPS answers for a room we left
var _netip_port := 0
var _threads: Array[Thread] = []
var _disc: PacketPeerUDP      # host side of the LAN room list
var _disc_port := -1          # slot this room answered on (DISC_PORT + n)
var _scan: PacketPeerUDP      # client side (LAN scanner)
var _scan_t := 0.0
var _scan_gap := 0.0
var _scan_keep := false       # online screen open: keep scanning so the list stays live
var _keep_gap := 0.0
var _rooms: Dictionary = {}   # LAN code -> {players, state, t, ...}


func _ready() -> void:
	var t := OS.get_environment("IRONCLAD_CONNECT_TIMEOUT")
	if t.is_valid_float() and t.to_float() > 0.0:
		connect_timeout = t.to_float()
	var env_url := OS.get_environment("MERIAM_SERVER_URL").strip_edges()
	if env_url.is_empty():
		env_url = OS.get_environment("IRONCLAD_SERVER_URL").strip_edges()
	if not env_url.is_empty():
		relay_url = env_url.trim_suffix("/")
	if OS.get_environment("IRONCLAD_LAN_ONLY") == "1" \
			or (DisplayServer.get_name() == "headless" and env_url.is_empty()):
		_force_lan_only = true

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
	if state == St.CONNECTING or _relay_creating:
		_connect_t += delta
		if _connect_t >= connect_timeout:
			var was_creating := _relay_creating
			_relay_creating = false
			state = St.IDLE
			is_host = false
			_reset_peer()
			room_error.emit("Couldn't reach the online server" if was_creating \
				else "Couldn't reach that room")
	_disc_poll()
	_scan_poll(delta)
	_relay_list_poll(delta)


# --------------------------------------------------------------- relay config

func use_relay() -> bool:
	return not _force_lan_only and not relay_url.is_empty()


func relay_http_url() -> String:
	var u := relay_url.strip_edges().trim_suffix("/")
	if u.begins_with("wss://"):
		return "https://" + u.substr(6)
	if u.begins_with("ws://"):
		return "http://" + u.substr(5)
	return u


func relay_ws_url() -> String:
	var u := relay_url.strip_edges().trim_suffix("/")
	if u.begins_with("https://"):
		u = "wss://" + u.substr(8)
	elif u.begins_with("http://"):
		u = "ws://" + u.substr(7)
	elif not u.begins_with("ws://") and not u.begins_with("wss://"):
		u = "wss://" + u
	if not u.ends_with("/ws"):
		u += "/ws"
	return u


static func is_relay_code(raw: String) -> bool:
	var s := raw.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if s.length() != 6:
		return false
	for i in range(6):
		if ALPHABET.find(s[i]) < 0:
			return false
	return true


static func format_relay_code(raw: String) -> String:
	var s := raw.strip_edges().to_upper().replace("-", "").replace(" ", "")
	if s.length() == 6:
		return s.substr(0, 3) + "-" + s.substr(3)
	return s


# ------------------------------------------------------------------ actions

## Host: open a room on the online relay server (or ENet LAN when LAN-only).
## opts (all optional): {"map": int, "type": "PUBLIC"|"PRIVATE",
## "name": String, "pin": String, "hp": int}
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
	_relay_closed_reason = ""
	_netip_gen += 1   # any address lookup still running belongs to an old room

	if use_relay():
		var rpeer := RelayMultiplayerPeer.new()
		rpeer.relay_room_created.connect(_on_relay_room_created)
		rpeer.relay_error.connect(_on_relay_error)
		rpeer.relay_closed.connect(_on_relay_closed)
		var meta := {
			"map": room_map,
			"room_type": room_type,
			"name": room_name,
			"hp": room_hp,
			"max_peers": MAX_PEERS,
		}
		if rpeer.create_room(relay_ws_url(), meta) != OK:
			room_error.emit("Could not connect to online server")
			return
		_relay_peer = rpeer
		multiplayer.multiplayer_peer = rpeer
		state = St.HOSTING
		is_host = true
		lan_only = false
		net_manual = false
		net_port = 0
		code = ""
		lan_code = ""
		_relay_creating = true
		_connect_t = 0.0
		return

	# Legacy LAN / ENet host path (headless tests or IRONCLAD_LAN_ONLY=1)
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


## Client: connect to the room carried by the code (relay short code or legacy LAN code).
func join_room(raw: String) -> void:
	if state != St.IDLE:
		return
	host_dropped = false
	_relay_closed_reason = ""

	# 1) Legacy 11-char ENet LAN/direct code (XXXX-XXXX-XXX)
	var addr := decode_code(raw)
	if not addr.is_empty():
		var ip := String(addr.ip)
		lan_only = not _is_public_ip(ip)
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
		return

	# 2) Online relay 6-char room code (XXX-XXX)
	if is_relay_code(raw):
		if relay_url.is_empty():
			room_error.emit("Online server is not configured")
			return
		var clean := format_relay_code(raw)
		var rpeer := RelayMultiplayerPeer.new()
		rpeer.relay_room_joined.connect(_on_relay_room_joined)
		rpeer.relay_error.connect(_on_relay_error)
		rpeer.relay_closed.connect(_on_relay_closed)
		if rpeer.join_room(relay_ws_url(), clean) != OK:
			room_error.emit("Could not connect to online server")
			return
		_relay_peer = rpeer
		multiplayer.multiplayer_peer = rpeer
		state = St.CONNECTING
		is_host = false
		lan_only = false
		_connect_t = 0.0
		code = clean
		return

	room_error.emit("Invalid room code")


## Close the peer and return to IDLE (silent for the local user).
func leave_room() -> void:
	if state == St.IDLE:
		return
	var was_host := is_host
	host_dropped = false
	state = St.IDLE
	is_host = false
	_relay_creating = false
	_relay_closed_reason = ""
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
	                        # that lost its host the peer is already dead
	if was_host:
		room_closed.emit("Room closed")


## Close the peer and return to IDLE.  tell_peers: we are the HOST leaving on
## purpose - drop every client right now so a seated player notices at once
## (and can take the room over).
func _reset_peer(tell_peers := false) -> void:
	var p := multiplayer.multiplayer_peer
	if p:
		if tell_peers and multiplayer.is_server():
			for id in multiplayer.get_peers():
				p.disconnect_peer(id, true)
		p.close()
		multiplayer.multiplayer_peer = null
	_relay_peer = null
	_relay_creating = false


# ----------------------------------------------------------- relay callbacks

func _on_relay_room_created(new_code: String) -> void:
	if state != St.HOSTING or not is_host:
		return
	_relay_creating = false
	code = new_code
	lan_only = false
	_relay_sync_meta()
	room_created.emit(code, false)


func _on_relay_room_joined(joined_code: String, _peer_id: int) -> void:
	if not joined_code.is_empty():
		code = joined_code


func _on_relay_error(message: String) -> void:
	if state == St.IDLE:
		return
	_relay_creating = false
	state = St.IDLE
	is_host = false
	code = ""
	_reset_peer(false)
	room_error.emit(message)


func _on_relay_closed(reason: String) -> void:
	_relay_closed_reason = reason
	if state == St.IDLE:
		return
	_finish_server_disconnect()


func _relay_sync_meta() -> void:
	if _relay_peer != null and is_host and state == St.HOSTING and not _relay_creating:
		_relay_peer.update_room_meta({
			"players": player_count(),
			"spectators": spectator_count(),
			"state": "BATTLE" if battle_running else "WAITING",
			"map": room_map,
			"room_type": room_type,
			"name": sanitize_name(room_name),
			"hp": room_hp,
		})


# ----------------------------------------------------- relay room list HTTP

func _relay_list_poll(delta: float) -> void:
	if not use_relay():
		return
	if not _scan_keep:
		return
	if state == St.CONNECTING or state == St.JOINED:
		return
	_relay_poll_t -= delta
	if _relay_poll_t <= 0.0:
		_relay_poll_t = RELAY_POLL_EVERY
		_relay_fetch_rooms()


func _relay_fetch_rooms() -> void:
	if not use_relay() or _relay_req_busy:
		return
	if _relay_req == null:
		_relay_req = HTTPRequest.new()
		_relay_req.timeout = 5.0
		add_child(_relay_req)
		_relay_req.request_completed.connect(_on_relay_rooms_response)
	var url := relay_http_url() + "/api/rooms"
	if _relay_req.request(url) == OK:
		_relay_req_busy = true


func _on_relay_rooms_response(result: int, http_code: int, _headers: PackedStringArray,
		body: PackedByteArray) -> void:
	_relay_req_busy = false
	if result != HTTPRequest.RESULT_SUCCESS or http_code != 200:
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (parsed is Dictionary):
		return
	var list_var: Variant = parsed.get("rooms", [])
	if not (list_var is Array):
		return
	var next_rooms: Array = []
	for item in list_var:
		if not (item is Dictionary):
			continue
		var r: Dictionary = item
		var rcode := String(r.get("code", ""))
		if rcode.is_empty():
			continue
		next_rooms.append({
			"code": rcode,
			"players": int(r.get("players", 1)),
			"state": String(r.get("state", "WAITING")),
			"map": int(r.get("map", 0)),
			"type": String(r.get("type", "PUBLIC")).to_upper(),
			"name": String(r.get("name", "")),
			"spectators": int(r.get("spectators", 0)),
			"hp": int(r.get("hp", 200)),
		})
	_relay_rooms = next_rooms
	rooms_refresh.emit()


# ------------------------------------------------------------------ UPnP (legacy LAN mode)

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
			ext = upnp.query_external_address()
			mapped = upnp.add_port_mapping(port, port, "IRONCLAD", "UDP") \
				== UPNP.UPNP_RESULT_SUCCESS
	_upnp_done.call_deferred(ext, mapped, port, gen)


func _upnp_done(ext: String, mapped: bool, port: int, gen: int) -> void:
	if gen != _upnp_gen or state != St.HOSTING:
		return   # room already left while UPnP was discovering
	if mapped and _is_public_ip(ext):
		lan_only = false
		net_manual = false
		code = encode_address(ext, port)
		room_created.emit(code, false)
		return
	if not ext.is_empty() and not _is_public_ip(ext):
		net_status.emit("none", "", lan_ip(), port,
			"cgnat" if ext.begins_with("100.") else "nat")
		return
	_netip_start(port, mapped)


# --------------------------------------------- public address over HTTPS (legacy LAN mode)

const NETIP_URLS := [
	"https://api.ipify.org",
	"https://icanhazip.com",
	"https://checkip.amazonaws.com",
]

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
		return
	var ip := body.get_string_from_utf8().strip_edges()
	if result == HTTPRequest.RESULT_SUCCESS and http_code == 200 \
			and ip.is_valid_ip_address():
		_netip_ok(ip, mapped, gen)
	else:
		_netip_fetch(gen, mapped, attempt + 1)


func _netip_ok(ip: String, mapped: bool, gen: int) -> void:
	if gen != _netip_gen or state != St.HOSTING:
		return
	if not _is_public_ip(ip):
		net_status.emit("none", "", lan_ip(), _netip_port,
			"cgnat" if ip.begins_with("100.") else "nat")
		return
	if mapped:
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


func net_hint() -> String:
	if not net_manual:
		return ""
	return ("Forward UDP %d to %s on your router, then internet friends " +
		"can join with this code. WiFi friends: use the room list.") \
		% [net_port, lan_ip()]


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
		return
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
		var reply := "%s|%s|%d|%s|%d|%s|%s|%d|%d" % [DISC_INFO,
			lan_code if not lan_code.is_empty() else code, players, st,
			room_map, room_type, sanitize_name(room_name), spectator_count(), room_hp]
		_disc.set_dest_address(_disc.get_packet_ip(), _disc.get_packet_port())
		_disc.put_packet(reply.to_utf8_buffer())


## Client side: fetch relay rooms and ping the LAN for ~1.5s.
func start_scan() -> void:
	if state == St.CONNECTING or state == St.JOINED:
		return
	if use_relay():
		_relay_poll_t = RELAY_POLL_EVERY
		_relay_fetch_rooms()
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
	return _scan_t > 0.0 or _relay_req_busy


## While the online screen is open, keep polling relay + LAN every ~2s.
func watch_rooms(on: bool) -> void:
	_scan_keep = on
	if on:
		start_scan()


func _disc_ping() -> void:
	if _scan == null:
		return
	var payload := DISC_PING.to_utf8_buffer()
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
				"map": int(p[4]) if p.size() > 4 and String(p[4]).is_valid_int() else 0,
				"type": String(p[5]).to_upper() if p.size() > 5 else "PUBLIC",
				"name": String(p[6]) if p.size() > 6 else "",
				"spectators": int(p[7]) if p.size() > 7 and String(p[7]).is_valid_int() else 0,
				"hp": int(p[8]) if p.size() > 8 and String(p[8]).is_valid_int() else 0,
			}
			changed = true
		if burst and _scan_t <= 0.0:
			changed = true
	for k in _rooms.keys():
		if now - float(_rooms[k]["t"]) > ROOM_TTL:
			_rooms.erase(k)
			changed = true
	if changed:
		rooms_refresh.emit()


## Rooms from relay server + LAN discovery, waiting rooms first.
func get_rooms() -> Array:
	var seen := {}
	var out := []
	for item in _relay_rooms:
		var r: Dictionary = item
		var c := String(r.get("code", ""))
		if c.is_empty() or seen.has(c):
			continue
		seen[c] = true
		out.append(r.duplicate())
	for k in _rooms:
		var c := String(k)
		if seen.has(c):
			continue
		seen[c] = true
		out.append({
			"code": c,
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

func is_private() -> bool:
	return room_type == "PRIVATE"


func player_count() -> int:
	var n := 1   # the host always sits at seat 0
	for s in seats.values():
		if int(s) >= 0:
			n += 1
	return n


func spectator_count() -> int:
	var n := 0
	for s in seats.values():
		if int(s) < 0:
			n += 1
	return n


func seat1_taken() -> bool:
	for s in seats.values():
		if int(s) >= 0:
			return true
	return false


func assign_seat(peer_id: int, seat: int) -> void:
	seats[peer_id] = seat
	_relay_sync_meta()


func free_seat(peer_id: int) -> void:
	seats.erase(peer_id)
	_relay_sync_meta()


func seat_of(peer_id: int) -> int:
	return int(seats.get(peer_id, -2))   # -2 = unknown peer


func pin_ok(pin: String) -> bool:
	if not is_private():
		return true
	return normalize_pin(pin) == room_pin


static func normalize_pin(raw: String) -> String:
	return raw.strip_edges().to_upper().replace("-", "").replace(" ", "")


static func random_pin() -> String:
	var s := ""
	for i in 6:
		s += ALPHABET[randi() % ALPHABET.length()]
	return s


static func sanitize_name(raw: String) -> String:
	var s := raw.replace("|", "/").replace("\n", " ").replace("\r", " ").strip_edges()
	return s.substr(0, 24)


# ------------------------------------------------------------- multiplayer

func _on_connected() -> void:
	state = St.JOINED
	room_joined.emit(code)


func _on_connection_failed() -> void:
	if state == St.IDLE:
		return
	var was_creating := _relay_creating
	_relay_creating = false
	state = St.IDLE
	is_host = false
	_reset_peer()
	room_error.emit("Couldn't reach the online server" if was_creating \
		else "Couldn't reach that room")


func _on_server_disconnected() -> void:
	if state == St.IDLE:
		return
	_finish_server_disconnect()


func _finish_server_disconnect() -> void:
	var was_host := is_host
	var custom_reason := _relay_closed_reason
	_relay_closed_reason = ""
	_relay_creating = false
	state = St.IDLE
	is_host = false
	code = ""
	host_dropped = not was_host   # a client lost its host
	_reset_peer()
	var msg := custom_reason if not custom_reason.is_empty() \
		else ("Disconnected from server" if was_host else "Host left the room")
	room_closed.emit(msg)


func _on_peer_connected(id: int) -> void:
	if state == St.HOSTING and id != 1:
		opponent_joined.emit(id)


func _on_peer_disconnected(id: int) -> void:
	if state == St.HOSTING and id != 1:
		opponent_left.emit(id)


# ------------------------------------------------------------------- codec

## "a.b.c.d:port" -> "XXXX-XXXX-XXX" (Crockford base32, 32+16 bits + checksum).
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
	return s.substr(0, 4) + "-" + s.substr(4, 4) + "-" + s.substr(8)


## "XXXX-XXXX-XXX" -> {ip, port}; empty Dictionary when invalid.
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


static func lan_ip() -> String:
	var apipa := ""
	for a in IP.get_local_addresses():
		if a.contains(":"):
			continue
		if a.begins_with("127."):
			continue
		if a.begins_with("169.254."):
			if apipa.is_empty():
				apipa = a
			continue
		return a
	return apipa if not apipa.is_empty() else "127.0.0.1"


static func _is_local_ip(ip: String) -> bool:
	if ip.begins_with("127."):
		return true
	for a in IP.get_local_addresses():
		if a == ip:
			return true
	return false
