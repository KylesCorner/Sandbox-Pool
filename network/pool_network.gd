extends Node

signal connected
signal disconnected(reason: String)
signal room_list_changed(rooms: Array)
signal room_changed(room: Dictionary)
signal request_failed(message: String)
signal world_state_received(state: Dictionary, players: Dictionary, holding: bool)
signal cue_shot_state(opened: bool, direction: Vector3, reason: String)
var shot_commands: Dictionary = {}
var shot_previews: Dictionary = {}
var shot_active: Dictionary = {}
var latest_state: Dictionary = {}
var latest_players: Dictionary = {}
var latest_holding := false
var movement: Dictionary = {}

const PORT := 7000
const MAX_PLAYERS := 4
const MAX_ROOMS := 32
const MAX_CONNECTIONS := 128
const SERVER_ID := 1
const DEFAULT_URL := "ws://127.0.0.1:7000"
const ROOM_PATH := "res://objects/pool_room.tscn"
const SNAPSHOT_INTERVAL := 0.05

var socket: WebSocketMultiplayerPeer
var server_mode := false
var rooms: Dictionary = {}
var membership: Dictionary = {}
var last_mutation: Dictionary = {}
var room_worlds: Dictionary = {}
var current_room: Dictionary = {}
var public_rooms: Array = []
var snapshot_timer := 0.0
var last_input: Dictionary = {}
var pending_input: Dictionary = {}

func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): _clear_client("Connection failed."))
	multiplayer.server_disconnected.connect(func(): _clear_client("Server disconnected."))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

func start_server(bind_address: String = "0.0.0.0", port: int = PORT) -> Error:
	var candidate := WebSocketMultiplayerPeer.new()
	var err := candidate.create_server(port, bind_address)
	if err != OK:
		return err
	server_mode = true
	socket = candidate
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
	if not server_mode:
		_clear_client("Disconnected.")

func _clear_client(reason: String) -> void:
	var old := socket
	socket = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if old != null:
		old.close()
	current_room = {}
	latest_state.clear()
	latest_players.clear()
	public_rooms = []
	room_changed.emit(current_room)
	room_list_changed.emit(public_rooms)
	disconnected.emit(reason)

func _on_connected() -> void:
	connected.emit()
	refresh_rooms()

func _on_peer_connected(id: int) -> void:
	if server_mode and multiplayer.get_peers().size() > MAX_CONNECTIONS:
		socket.disconnect_peer(id)

func _on_peer_disconnected(id: int) -> void:
	if server_mode:
		last_mutation.erase(id)
		_remove_member(id)
		_broadcast_rooms()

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
	if not _create_room_world(code):
		_fail(id, "Physics room initialization failed. Check server log.")
		return
	rooms[code] = {"code": code, "name": room_name, "owner": id, "unlisted": unlisted, "members": {id: _clean_player_name(player_name)}}
	membership[id] = code
	_spawn_server_player(id, code)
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
	_spawn_server_player(id, code)
	_send_room(code)
	_broadcast_rooms()

@rpc("any_peer", "call_remote", "reliable")
func request_leave() -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	_remove_member(id)
	_receive_room.rpc_id(id, {})
	_broadcast_rooms()

func _allow_mutation(id: int) -> bool:
	var now := Time.get_ticks_msec()
	if id <= SERVER_ID:
		return false
	if last_mutation.has(id) and now - int(last_mutation[id]) < 350:
		_fail(id, "Please wait before trying again.")
		return false
	last_mutation[id] = now
	return true

func _clean_player_name(value: String) -> String:
	value = value.strip_edges().substr(0, 24)
	return "Player" if value.is_empty() else value

func _remove_member(id: int) -> void:
	shot_commands.erase(id)
	shot_previews.erase(id)
	shot_active.erase(id)
	pending_input.erase(id)
	last_input.erase(id)
	movement.erase(id)
	if not membership.has(id):
		return
	var code: String = membership[id]
	var grabbers: Dictionary = room_worlds[code]["grabbers"]
	if grabbers.has(id):
		var grabber: BilliardsGrabber = grabbers[id]
		grabber.release()
		grabbers.erase(id)
	var players: Dictionary = room_worlds[code]["players"]
	if players.has(id):
		players[id].queue_free()
		players.erase(id)
	membership.erase(id)
	var room: Dictionary = rooms[code]
	var members: Dictionary = room["members"]
	members.erase(id)
	if members.is_empty():
		var viewport: SubViewport = room_worlds[code]["viewport"]
		viewport.queue_free()
		room_worlds.erase(code)
		rooms.erase(code)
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

@rpc("authority", "call_remote", "reliable")
func _receive_rooms(data: Array) -> void:
	if not server_mode:
		public_rooms = data
		room_list_changed.emit(data)

@rpc("authority", "call_remote", "reliable")
func _receive_room(data: Dictionary) -> void:
	if not server_mode:
		if current_room.get("code", "") != data.get("code", ""):
			latest_state.clear()
			latest_players.clear()
			latest_holding = false
		current_room = data
		room_changed.emit(data)

@rpc("authority", "call_remote", "reliable")
func _receive_error(message: String) -> void:
	if not server_mode:
		request_failed.emit(message)

# Independent physics space per room. Load dynamically to avoid cyclic preloads.
func _create_room_world(code: String) -> bool:
	var scene := load(ROOM_PATH) as PackedScene
	if scene == null:
		return false
	var world := scene.instantiate() as Node3D
	if world == null:
		return false
	if not world.has_method("get_body_map"):
		push_error("Attach the replacement pool_room.gd to PoolRoom.")
		world.free()
		return false
	var viewport := SubViewport.new()
	viewport.name = "Room_" + code
	viewport.own_world_3d = true
	viewport.size = Vector2i(2, 2)
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	viewport.add_child(world)
	var bodies: Dictionary = world.call("get_body_map")
	if bodies.is_empty():
		push_error("No RigidBody3D nodes in pool room.")
		viewport.queue_free()
		return false
	room_worlds[code] = {"viewport": viewport, "world": world, "bodies": bodies, "grabbers": {}, "players": {}, "initial": {}}
	for path in bodies:
		room_worlds[code]["initial"][path] = bodies[path].global_transform
	print("[SERVER] Room %s physics bodies: %s" % [code, str(bodies.keys())])
	return true

func _spawn_server_player(id: int, code: String) -> void:
	var data: Dictionary = room_worlds[code]
	var scene := load("res://player/player.tscn") as PackedScene
	var player := scene.instantiate() as BilliardsPlayer
	player.name = "ServerPlayer_" + str(id)
	player.server_controlled = true
	player.allow_local_grab = false
	var slot := 0
	var used: Array = []
	for other in data["players"].values():
		used.append(other.get_meta("slot"))
	while slot in used:
		slot += 1
	player.set_meta("slot", slot)
	# The committed room floor is centered at Y=0 and is 0.3959961 m thick.
	# Use the actual top of its BoxShape3D instead of spawning inside it.
	var floor_y := 0.0
	var floor_collider := data["world"].get_node_or_null("CollisionShape3D") as CollisionShape3D
	if floor_collider != null and floor_collider.shape is BoxShape3D:
		var floor_box := floor_collider.shape as BoxShape3D
		floor_y = floor_collider.to_global(Vector3(0, floor_box.size.y * 0.5, 0)).y
	var y := floor_y + 0.03
	var spawn_points := [Vector3(0,y,2.4), Vector3(0,y,-2.4), Vector3(2.4,y,0), Vector3(-2.4,y,0)]
	player.position = spawn_points[slot % 4]
	player.rotation.y = [0.0, PI, PI/2, -PI/2][slot % 4]
	data["world"].add_child(player)
	data["players"][id] = player
	data["grabbers"][id] = player.grabber
	movement[id] = {"move": Vector2.ZERO, "sprint": false, "yaw": player.rotation.y, "pitch": 0.0}

@rpc("any_peer", "call_remote", "reliable")
func submit_input(code: String, move: Vector2, sprint: bool, yaw: float, pitch: float, toggle: bool, release: bool, distance: float, rotation_delta: Vector2) -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if membership.get(id, "") != code or not room_worlds.has(code):
		return
	if not move.is_finite() or not is_finite(yaw) or not is_finite(pitch) or not is_finite(distance) or not rotation_delta.is_finite():
		return
	movement[id] = {"move": move.limit_length(1.0), "sprint": sprint, "yaw": wrapf(yaw, -PI, PI), "pitch": clampf(pitch, -1.48, 1.48)}
	var old: Dictionary = pending_input.get(id, {})
	pending_input[id] = {"toggle": bool(old.get("toggle", false)) != toggle, "release": bool(old.get("release", false)) or release, "distance": clampf(float(old.get("distance", 0.0)) + distance, -0.6, 0.6), "rotation": (old.get("rotation", Vector2.ZERO) + rotation_delta).limit_length(100.0)}
	last_input[id] = Time.get_ticks_msec()

@rpc("any_peer", "call_remote", "reliable")
func request_reset(code: String) -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if membership.get(id, "") != code or not rooms.has(code):
		return
	if not _allow_mutation(id):
		return
	_reset_room(code)

# Called locally on the authoritative server by a raycast-activated button.
# Not an RPC: clients cannot directly invoke this method over the network.
func activate_room_button(player: Node, room: Node, action: int) -> void:
	if not server_mode or not is_instance_valid(player) or not is_instance_valid(room):
		return
	for id in membership.keys():
		var code: String = membership[id]
		if not room_worlds.has(code):
			continue
		var data: Dictionary = room_worlds[code]
		if data["world"] != room or data["players"].get(id) != player:
			continue
		if action == 0: # RESET_TABLE
			if _allow_mutation(id):
				_reset_room(code)
		elif action == 1: # EXIT_ROOM
			_remove_member(id)
			_receive_room.rpc_id(id, {})
			_broadcast_rooms()
		return

# Shared by F5 and physical reset buttons.
func _reset_room(code: String) -> void:
	if not server_mode or not room_worlds.has(code):
		return
	var data: Dictionary = room_worlds[code]
	for grabber in data["grabbers"].values():
		grabber.release()
	for member in data["players"]:
		pending_input.erase(member)
		shot_commands.erase(member)
		shot_previews.erase(member)
	data["world"].call("reset_bodies")

func _physics_process(delta: float) -> void:
	if not server_mode:
		return
	for code in room_worlds:
		var data: Dictionary = room_worlds[code]
		for id in data["players"]:
			var player: BilliardsPlayer = data["players"][id]
			var grabber: BilliardsGrabber = player.grabber
			var stale := Time.get_ticks_msec() - int(last_input.get(id, 0)) > 1000
			var input: Dictionary = movement.get(id, {})
			player.rotation.y = float(input.get("yaw", player.rotation.y))
			player.head.rotation.x = float(input.get("pitch", 0.0))
			player.step_movement(Vector2.ZERO if stale or grabber.is_aiming() else input.get("move", Vector2.ZERO), bool(input.get("sprint", false)), delta)
			var action: Dictionary = pending_input.get(id, {})
			if stale or action.get("release", false):
				grabber.release()
				shot_commands.erase(id)
				shot_previews.erase(id)
			else:
				_process_cue_shot(id, code, grabber)
				if action.get("toggle", false) and not grabber.is_aiming():
					grabber.request_toggle()
				if not grabber.is_aiming():
					grabber.adjust_distance(float(action.get("distance", 0.0)))
					grabber.rotate_held(action.get("rotation", Vector2.ZERO), 0.005)
				grabber.update_hold()
			if shot_active.has(id) and not grabber.is_aiming():
				shot_active.erase(id)
				_receive_cue_shot_state.rpc_id(id, code, false, Vector3.FORWARD, "Shot ended.")
	pending_input.clear()
	snapshot_timer += delta
	if snapshot_timer >= SNAPSHOT_INTERVAL:
		snapshot_timer = fmod(snapshot_timer, SNAPSHOT_INTERVAL)
		for code in room_worlds:
			_broadcast_world_state(code)

func _broadcast_world_state(code: String) -> void:
	var data: Dictionary = room_worlds[code]
	var state: Dictionary = {}
	var players: Dictionary = {}
	for path in data["bodies"]:
		var body: RigidBody3D = data["bodies"][path]
		if is_instance_valid(body):
			state[path] = body.global_transform
	for id in data["players"]:
		var player: BilliardsPlayer = data["players"][id]
		players[id] = {"transform": player.global_transform, "pitch": player.head.rotation.x, "name": rooms[code]["members"][id]}
	for id in rooms[code]["members"]:
		var holding: bool = data["grabbers"][id].has_held_object()
		_receive_world_state.rpc_id(id, code, state, players, holding)

@rpc("authority", "call_remote", "reliable")
func _receive_world_state(code: String, state: Dictionary, players: Dictionary, holding: bool) -> void:
	if not server_mode and current_room.get("code", "") == code:
		latest_state = state
		latest_players = players
		latest_holding = holding
		world_state_received.emit(state, players, holding)

# Existing movement input remains unchanged. Shot RPCs are queued until the next physics tick.
@rpc("any_peer", "call_remote", "reliable")
func request_cue_shot(code: String, operation: int, direction: Vector3, power: float) -> void:
	if not server_mode:
		return
	var id := multiplayer.get_remote_sender_id()
	if membership.get(id, "") != code or not room_worlds.has(code):
		return
	if operation < 0 or operation > 3 or not direction.is_finite() or not is_finite(power):
		return
	if operation == 1:
		# Coalesce slider movement; only the latest preview is needed.
		if shot_active.has(id):
			shot_previews[id] = {"direction": direction, "power": clampf(power, 0.0, 1.0)}
	else:
		shot_commands[id] = {"op": operation, "direction": direction, "power": clampf(power, 0.0, 1.0)}

func _process_cue_shot(id: int, code: String, grabber: BilliardsGrabber) -> void:
	var command: Dictionary = shot_commands.get(id, {})
	shot_commands.erase(id)
	if not command.is_empty():
		match int(command["op"]):
			0: # Begin; server raycast validates held cue and visible cue ball.
				if not grabber.is_aiming():
					if grabber.begin_shot():
						shot_active[id] = true
						_receive_cue_shot_state.rpc_id(id, code, true, grabber.cue_aim.direction, "")
					else:
						_receive_cue_shot_state.rpc_id(id, code, false, Vector3.FORWARD, "Hold the cue and aim at a stationary white ball.")
			2: # Shoot using the final UI direction and power, not a stale preview.
				if grabber.is_aiming():
					var success := grabber.shoot_ball(command["direction"], command["power"])
					shot_active.erase(id)
					_receive_cue_shot_state.rpc_id(id, code, false, Vector3.FORWARD, "Shot taken." if success else "Shot cancelled: target no longer valid.")
			3:
				grabber.cancel_shot()
				shot_active.erase(id)
				_receive_cue_shot_state.rpc_id(id, code, false, Vector3.FORWARD, "Shot cancelled.")
	var preview: Dictionary = shot_previews.get(id, {})
	shot_previews.erase(id)
	if not preview.is_empty() and grabber.is_aiming():
		grabber.preview_shot(preview["direction"], preview["power"])

@rpc("authority", "call_remote", "reliable")
func _receive_cue_shot_state(code: String, opened: bool, direction: Vector3, reason: String) -> void:
	if not server_mode and current_room.get("code", "") == code:
		cue_shot_state.emit(opened, direction, reason)
