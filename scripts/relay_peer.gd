class_name RelayMultiplayerPeer
extends MultiplayerPeerExtension
## MultiplayerPeer implementation over a WebSocket room relay server.
##
## Text WebSocket frames carry JSON control messages (room creation, join,
## peer lifecycle, metadata updates).  Binary WebSocket frames carry raw
## Godot SceneMultiplayer RPC packets prefixed with a 6-byte header:
##   [int32 LE peer_id][uint8 transfer_mode][uint8 transfer_channel][payload]
##
## From SceneMultiplayer's perspective this behaves identically to
## ENetMultiplayerPeer (host = peer 1, clients = peer 2..N, star topology
## with server relay), so gameplay RPCs in main.gd work unchanged over
## HTTPS/WSS through any NAT / CGNAT / mobile network.

signal relay_room_created(code: String)
signal relay_room_joined(code: String, peer_id: int)
signal relay_error(message: String)
signal relay_closed(reason: String)

const HEADER_BYTES := 6
const MAX_PACKET_SIZE := 262144   # 256 KiB (matches relay server)
const KEEPALIVE_MS := 20000

var _ws: WebSocketPeer = null
var _status: ConnectionStatus = CONNECTION_DISCONNECTED
var _unique_id: int = 0
var _is_host: bool = false
var _room_code: String = ""
var _target_peer: int = TARGET_PEER_BROADCAST
var _transfer_mode: TransferMode = TRANSFER_MODE_RELIABLE
var _transfer_channel: int = 0
var _refusing: bool = false
var _pending_handshake: Dictionary = {}
var _handshake_sent: bool = false
var _incoming: Array[Dictionary] = []
var _peers: Dictionary = {}
var _last_ping_ms: int = 0
var _error_emitted: bool = false


## Open a new room on the relay server as host (peer_id = 1).
func create_room(ws_url: String, meta: Dictionary) -> Error:
	_close()
	var err := _connect_ws(ws_url)
	if err != OK:
		return err
	_is_host = true
	_unique_id = 1
	_room_code = ""
	_status = CONNECTION_CONNECTING
	_handshake_sent = false
	_error_emitted = false
	_last_ping_ms = Time.get_ticks_msec()
	_pending_handshake = {
		"type": "create_room",
		"map": int(meta.get("map", 0)),
		"room_type": String(meta.get("room_type", "PUBLIC")),
		"name": String(meta.get("name", "")),
		"hp": int(meta.get("hp", 200)),
		"max_peers": int(meta.get("max_peers", 16)),
	}
	return OK


## Join an existing room on the relay server by its short room code.
func join_room(ws_url: String, room_code: String) -> Error:
	_close()
	var err := _connect_ws(ws_url)
	if err != OK:
		return err
	_is_host = false
	_unique_id = 0
	_room_code = room_code
	_status = CONNECTION_CONNECTING
	_handshake_sent = false
	_error_emitted = false
	_last_ping_ms = Time.get_ticks_msec()
	_pending_handshake = {
		"type": "join_room",
		"code": room_code,
	}
	return OK


## Host only: push updated player/spectator/battle state to the relay room list.
func update_room_meta(meta: Dictionary) -> void:
	if not _is_host or _status != CONNECTION_CONNECTED:
		return
	var payload := meta.duplicate()
	payload["type"] = "update_room"
	_send_json(payload)


func get_room_code() -> String:
	return _room_code


func _connect_ws(ws_url: String) -> Error:
	var ws := WebSocketPeer.new()
	ws.inbound_buffer_size = 512 * 1024
	ws.outbound_buffer_size = 512 * 1024
	ws.max_queued_packets = 2048
	var err := ws.connect_to_url(ws_url)
	if err != OK:
		return err
	_ws = ws
	return OK


func _send_json(payload: Dictionary) -> void:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_ws.send_text(JSON.stringify(payload))


func _drain_ws() -> void:
	var guard := 0
	while _ws != null and _ws.get_available_packet_count() > 0 and guard < 256:
		guard += 1
		var pkt := _ws.get_packet()
		if _ws.was_string_packet():
			_handle_control(pkt.get_string_from_utf8())
		else:
			_handle_binary(pkt)


func _handle_control(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed
	match String(msg.get("type", "")):
		"room_created":
			_room_code = String(msg.get("code", ""))
			_unique_id = int(msg.get("peer_id", 1))
			_status = CONNECTION_CONNECTED
			relay_room_created.emit(_room_code)
		"room_joined":
			_room_code = String(msg.get("code", _room_code))
			_unique_id = int(msg.get("peer_id", 0))
			_status = CONNECTION_CONNECTED
			relay_room_joined.emit(_room_code, _unique_id)
			# Emitting peer_connected(1) tells SceneMultiplayer we connected to the host.
			peer_connected.emit(1)
		"peer_joined":
			if _is_host:
				var pid := int(msg.get("peer_id", 0))
				if pid > 1 and not _peers.has(pid):
					_peers[pid] = true
					peer_connected.emit(pid)
		"peer_left":
			if _is_host:
				var pid := int(msg.get("peer_id", 0))
				if _peers.has(pid):
					_peers.erase(pid)
					peer_disconnected.emit(pid)
		"room_closed":
			var reason := String(msg.get("reason", "Host left the room"))
			var was_connected := (_status == CONNECTION_CONNECTED)
			_status = CONNECTION_DISCONNECTED
			_peers.clear()
			if _ws != null:
				_ws.close(1000, "closed")
				_ws = null
			if not _is_host and was_connected:
				peer_disconnected.emit(1)
			relay_closed.emit(reason)
		"error":
			var err_msg := String(msg.get("message", "Relay server error"))
			_error_emitted = true
			_status = CONNECTION_DISCONNECTED
			_peers.clear()
			if _ws != null:
				_ws.close(1000, "error")
				_ws = null
			relay_error.emit(err_msg)
		"pong":
			pass


func _handle_binary(pkt: PackedByteArray) -> void:
	if pkt.size() < HEADER_BYTES:
		return
	var sender := pkt.decode_s32(0)
	var mode := pkt.decode_u8(4)
	var channel := pkt.decode_u8(5)
	var data := pkt.slice(HEADER_BYTES)
	_incoming.append({
		"peer": sender,
		"mode": mode,
		"channel": channel,
		"data": data,
	})


# ---------------------------------------------- MultiplayerPeerExtension API

func _poll() -> void:
	if _ws == null:
		return
	_ws.poll()
	var ws_state := _ws.get_ready_state()
	if ws_state == WebSocketPeer.STATE_OPEN:
		if not _handshake_sent:
			_ws.set_no_delay(true)
			_handshake_sent = true
			_send_json(_pending_handshake)
			_last_ping_ms = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - _last_ping_ms >= KEEPALIVE_MS:
			_last_ping_ms = Time.get_ticks_msec()
			_send_json({"type": "ping"})
		_drain_ws()
	elif ws_state == WebSocketPeer.STATE_CLOSING:
		_drain_ws()
	elif ws_state == WebSocketPeer.STATE_CLOSED:
		_drain_ws()
		if _status != CONNECTION_DISCONNECTED:
			var was_connected := (_status == CONNECTION_CONNECTED)
			_status = CONNECTION_DISCONNECTED
			_ws = null
			_peers.clear()
			if not _is_host and was_connected:
				peer_disconnected.emit(1)
			if not _error_emitted and not was_connected:
				_error_emitted = true
				relay_error.emit("Couldn't connect to server")


func _close() -> void:
	if _ws != null:
		if _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_send_json({"type": "leave_room"})
		_ws.close(1000, "closed")
		_ws = null
	_status = CONNECTION_DISCONNECTED
	_peers.clear()
	_incoming.clear()
	_handshake_sent = false


func _disconnect_peer(p_peer: int, p_force: bool) -> void:
	if _is_host and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send_json({
			"type": "disconnect_peer",
			"peer_id": p_peer,
			"force": p_force,
		})
	if _peers.has(p_peer):
		_peers.erase(p_peer)
		if not p_force:
			peer_disconnected.emit(p_peer)


func _get_available_packet_count() -> int:
	return _incoming.size()


func _get_packet_peer() -> int:
	if _incoming.is_empty():
		return 0
	return int(_incoming[0]["peer"])


func _get_packet_mode() -> TransferMode:
	if _incoming.is_empty():
		return TRANSFER_MODE_RELIABLE
	var m := int(_incoming[0]["mode"])
	match m:
		TRANSFER_MODE_UNRELIABLE:
			return TRANSFER_MODE_UNRELIABLE
		TRANSFER_MODE_UNRELIABLE_ORDERED:
			return TRANSFER_MODE_UNRELIABLE_ORDERED
		_:
			return TRANSFER_MODE_RELIABLE


func _get_packet_channel() -> int:
	if _incoming.is_empty():
		return 0
	return int(_incoming[0]["channel"])


func _get_packet_script() -> PackedByteArray:
	if _incoming.is_empty():
		return PackedByteArray()
	var item: Dictionary = _incoming.pop_front()
	return item["data"]


func _put_packet_script(p_buffer: PackedByteArray) -> Error:
	if _ws == null or _status != CONNECTION_CONNECTED \
			or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNCONFIGURED
	var out := PackedByteArray()
	out.resize(HEADER_BYTES)
	out.encode_s32(0, _target_peer)
	out.encode_u8(4, int(_transfer_mode))
	out.encode_u8(5, clampi(_transfer_channel, 0, 255))
	out.append_array(p_buffer)
	return _ws.send(out, WebSocketPeer.WRITE_MODE_BINARY)


func _get_max_packet_size() -> int:
	return MAX_PACKET_SIZE


func _get_connection_status() -> ConnectionStatus:
	return _status


func _get_unique_id() -> int:
	return _unique_id


func _is_server() -> bool:
	return _is_host


func _is_server_relay_supported() -> bool:
	return true


func _set_target_peer(p_peer: int) -> void:
	_target_peer = p_peer


func _set_transfer_channel(p_channel: int) -> void:
	_transfer_channel = p_channel


func _get_transfer_channel() -> int:
	return _transfer_channel


func _set_transfer_mode(p_mode: TransferMode) -> void:
	_transfer_mode = p_mode


func _get_transfer_mode() -> TransferMode:
	return _transfer_mode


func _set_refuse_new_connections(p_enable: bool) -> void:
	_refusing = p_enable
	if _is_host and _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_send_json({"type": "set_refuse_new", "enable": p_enable})


func _is_refusing_new_connections() -> bool:
	return _refusing
