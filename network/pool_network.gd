extends Node
## Shared RPC endpoint: keep the same autoload name on server and client.

signal connected
signal disconnected(reason: String)
signal room_list_changed(rooms: Array)
signal room_changed(room: Dictionary)
signal request_failed(message: String)

const PORT := 7000
const MAX_PLAYERS := 4
const MAX_ROOMS := 32
const MAX_CONNECTIONS := 128
const SERVER_ID := 1
# Change this to your public wss:// URL before exporting to itch.io.
const DEFAULT_URL := "ws://127.0.0.1:7000"

var socket: WebSocketMultiplayerPeer
var server_mode := false
var rooms: Dictionary = {} # code -> room dictionary (server only)
var membership: Dictionary = {} # peer ID -> room code (server only)
var last_mutation: Dictionary = {}
var current_room: Dictionary = {} # client copy
var public_rooms: Array = []

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func start_server(bind_address: String = "127.0.0.1", port: int = PORT) -> Error:
	var candidate := WebSocketMultiplayerPeer.new()
	var err := candidate.create_server(port, bind_address)
	if err != OK:
		return err
	server_mode = true
	socket = candidate
	# Clients only need to talk to peer 1, never directly to other clients.
	var api := multiplayer as SceneMultiplayer
	if api != null:
		api.server_relay = false
	multiplayer.multiplayer_peer = socket
	print("Pool server listening on %s:%d" % [bind_address, port])
	return OK

func connect_to_server(url: String) -> Error:
	if socket != null:
		return ERR_ALREADY_IN_USE
	var candidate := WebSocketMultiplayerPeer.new()
	var err := candidate.create_client(url.strip_edges())
	if err != OK:
		return err
	server_mode = false
	socket = candidate
	multiplayer.multiplayer_peer = socket
	return OK

func is_connected_to_game() -> bool:
	return socket != null and not server_mode and socket.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

func disconnect_from_server() -> void:
	if server_mode:
		return
	_clear_client("Disconnected.")

func _clear_client(reason: String) -> void:
	var old := socket
	socket = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old != null:
		old.close()
	current_room = {}
	public_rooms = []
	room_changed.emit(current_room)
	room_list_changed.emit(public_rooms)
	disconnected.emit(reason)

func _on_connected() -> void:
	connected.emit()
	refresh_rooms()

func _on_connection_failed() -> void:
	_clear_client("Connection failed.")

func _on_server_disconnected() -> void:
	_clear_client("Server disconnected.")

func _on_peer_connected(id: int) -> void:
	if server_mode and multiplayer.get_peers().size() > MAX_CONNECTIONS:
		socket.disconnect_peer(id)

func _on_peer_disconnected(id: int) -> void:
	if not server_mode:
		return
	last_mutation.erase(id)
	_remove_member(id)
	_broadcast_rooms()

# Client API ---------------------------------------------------------------
func refresh_rooms() -> void:
	if is_connected_to_game():
		request_rooms.rpc_id(SERVER_ID)

func create_room(room_name: String, player_name: String, unlisted: bool) -> void:
	if is_connected_to_game():
		request_create.rpc_id(SERVER_ID, room_name, player_name, unlisted)

func join_room(code: String, player_name: String) -> void:
	if is_connected_to_game():
		request_join.rpc_id(SERVER_ID, code, player_name)

func leave_room() -> void:
	if is_connected_to_game():
		request_leave.rpc_id(SERVER_ID)

# Server RPCs --------------------------------------------------------------
@rpc("any_peer", "call_remote", "reliable")
func request_rooms() -> void:
	if server_mode:
		_receive_rooms.rpc_id(multiplayer.get_remote_sender_id(), _public_list())

@rpc("any_peer", "call_remote", "reliable")
func request_create(room_name: String, player_name: String, unlisted: bool) -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _allow_mutation(id):
		return
	if membership.has(id):
		_fail(id, "Leave your current room first.")
		return
	if rooms.size() >= MAX_ROOMS:
		_fail(id, "Server room limit reached.")
		return
	room_name = room_name.strip_edges().substr(0, 48)
	if room_name.is_empty():
		_fail(id, "Enter a room name.")
		return
	var code := Crypto.new().generate_random_bytes(4).hex_encode().to_upper()
	while rooms.has(code):
		code = Crypto.new().generate_random_bytes(4).hex_encode().to_upper()
	rooms[code] = {"code": code, "name": room_name, "owner": id, "unlisted": unlisted, "members": {id: _clean_player_name(player_name)}}
	membership[id] = code
	# TODO: instantiate one isolated authoritative physics world here.
	print("Created room ", code)
	_send_room(code)
	_broadcast_rooms()

@rpc("any_peer", "call_remote", "reliable")
func request_join(code: String, player_name: String) -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _allow_mutation(id):
		return
	if membership.has(id):
		_fail(id, "Leave your current room first.")
		return
	code = code.strip_edges().to_upper()
	if not rooms.has(code):
		_fail(id, "Room not found.")
		return
	var members: Dictionary = rooms[code]["members"]
	if members.size() >= MAX_PLAYERS:
		_fail(id, "Room is full.")
		return
	members[id] = _clean_player_name(player_name)
	membership[id] = code
	_send_room(code)
	_broadcast_rooms()

@rpc("any_peer", "call_remote", "reliable")
func request_leave() -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _allow_mutation(id):
		return
	_remove_member(id)
	_receive_room.rpc_id(id, {})
	_broadcast_rooms()

func _allow_mutation(id: int) -> bool:
	if id <= SERVER_ID:
		return false
	var now := Time.get_ticks_msec()
	if last_mutation.has(id) and now - int(last_mutation[id]) < 350:
		_fail(id, "Please wait before trying again.")
		return false
	last_mutation[id] = now
	return true

func _clean_player_name(value: String) -> String:
	value = value.strip_edges().substr(0, 24)
	return "Player" if value.is_empty() else value

func _remove_member(id: int) -> void:
	if not membership.has(id):
		return
	var code: String = membership[id]
	membership.erase(id)
	var room: Dictionary = rooms[code]
	var members: Dictionary = room["members"]
	members.erase(id)
	if members.is_empty():
		# TODO: free this room's authoritative physics world here.
		rooms.erase(code)
		print("Deleted room ", code)
		return
	if room["owner"] == id:
		room["owner"] = members.keys()[0]
	_send_room(code)

func _public_list() -> Array:
	var result: Array = []
	for room in rooms.values():
		if not room["unlisted"]:
			result.append({"code": room["code"], "name": room["name"], "count": room["members"].size(), "capacity": MAX_PLAYERS})
	return result

func _broadcast_rooms() -> void:
	var data := _public_list()
	for id in multiplayer.get_peers():
		_receive_rooms.rpc_id(id, data)

func _send_room(code: String) -> void:
	var room: Dictionary = rooms[code]
	var snapshot := room.duplicate(true)
	snapshot["capacity"] = MAX_PLAYERS
	for id in room["members"].keys():
		_receive_room.rpc_id(id, snapshot)

func _fail(id: int, message: String) -> void:
	_receive_error.rpc_id(id, message)

# Client RPCs --------------------------------------------------------------
@rpc("authority", "call_remote", "reliable")
func _receive_rooms(data: Array) -> void:
	if not server_mode:
		public_rooms = data
		room_list_changed.emit(data)

@rpc("authority", "call_remote", "reliable")
func _receive_room(data: Dictionary) -> void:
	if not server_mode:
		current_room = data
		room_changed.emit(data)

@rpc("authority", "call_remote", "reliable")
func _receive_error(message: String) -> void:
	if not server_mode:
		request_failed.emit(message)
