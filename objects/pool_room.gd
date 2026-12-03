extends Node3D
class_name PoolRoom

const Geometry = preload("res://objects/room_geometry.gd")
var initial: Dictionary = {}
var remote_players: Dictionary = {}
var player_targets: Dictionary = {}
const MENU_SCENE := "res://ui/main.tscn"
enum Mode { SINGLEPLAYER, MULTIPLAYER_CLIENT, DEDICATED_SERVER }
@export var mode: Mode = Mode.SINGLEPLAYER
var local_player: BilliardsPlayer
var bodies: Dictionary = {}
var targets: Dictionary = {}
var leaving := false

func _ready() -> void:
	$AudioStreamPlayer3D.play()
	if PoolNetwork.server_mode:
		mode = Mode.DEDICATED_SERVER
	elif PoolNetwork.is_connected_to_game() and not PoolNetwork.current_room.is_empty():
		mode = Mode.MULTIPLAYER_CLIENT
	else:
		mode = Mode.SINGLEPLAYER
	# Remove any manually placed players; the script owns spawning.
	for child in get_children():
		if child is BilliardsPlayer:
			remove_child(child)
			child.queue_free()
	if not has_node("PoolTable"):
		Geometry.build(self)
	# Repair only the two empty imported collision resources in the current scene.
	_repair_mesh_collider("PoolTable/CollisionShape3D", "PoolTable/table/table", false)
	_repair_mesh_collider("PoolQue/CollisionShape3D", "PoolQue/poolStick0/poolStick0", true)
	_collect_bodies(self)
	# Every rigid body in this room is a movable billiards accessory.
	for body in bodies.values():
		body.add_to_group("grabbable")
		body.collision_layer = 2 # Layer 2: movable accessories
		body.collision_mask = 3 # Layers 1 and 2: environment and accessories
	for path in bodies:
		initial[path] = bodies[path].global_transform
	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera != null:
		camera.current = false
		camera.process_mode = Node.PROCESS_MODE_DISABLED
	for body in bodies.values():
		body.freeze = mode == Mode.MULTIPLAYER_CLIENT
		if not body.freeze:
			body.sleeping = false
	if mode == Mode.DEDICATED_SERVER:
		return
	if mode == Mode.MULTIPLAYER_CLIENT:
		PoolNetwork.world_state_received.connect(_on_world_state)
		PoolNetwork.room_changed.connect(_on_room_changed)
		PoolNetwork.disconnected.connect(_on_disconnected)
		PoolNetwork.request_failed.connect(_on_error)
	spawn_player(mode == Mode.SINGLEPLAYER)
	if mode == Mode.MULTIPLAYER_CLIENT and not PoolNetwork.latest_players.is_empty():
		_on_world_state(PoolNetwork.latest_state, PoolNetwork.latest_players, PoolNetwork.latest_holding)

# Build missing shapes from the existing FBX mesh in body-local coordinates.
# Preserve valid custom colliders; do not touch meshes, materials or object transforms.
func _repair_mesh_collider(collider_path: String, mesh_path: String, convex: bool) -> void:
	var collider := get_node_or_null(collider_path) as CollisionShape3D
	if collider == null:
		return
	var empty := collider.shape == null
	if collider.shape is ConvexPolygonShape3D:
		empty = (collider.shape as ConvexPolygonShape3D).points.size() < 4
	elif collider.shape is ConcavePolygonShape3D:
		empty = (collider.shape as ConcavePolygonShape3D).get_faces().is_empty()
	if not empty:
		return
	var source := get_node_or_null(mesh_path) as MeshInstance3D
	if source == null or source.mesh == null:
		push_error("[PoolRoom] Missing source mesh for collider: " + collider_path)
		return
	var parent_body := collider.get_parent() as Node3D
	var relative := parent_body.global_transform.affine_inverse() * source.global_transform
	var vertices := PackedVector3Array()
	if convex:
		var hull := source.mesh.create_convex_shape()
		if hull != null:
			vertices = hull.points
	else:
		vertices = source.mesh.get_faces()
	if vertices.size() < (4 if convex else 3):
		push_error("[PoolRoom] Source mesh has insufficient geometry: " + mesh_path)
		return
	for i in range(vertices.size()):
		vertices[i] = relative * vertices[i]
	collider.transform = Transform3D.IDENTITY
	if convex:
		var shape := ConvexPolygonShape3D.new()
		shape.points = vertices
		collider.shape = shape
	else:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(vertices)
		collider.shape = shape
	print("[PoolRoom] Repaired collider: ", collider_path, " vertices=", vertices.size())

func _collect_bodies(node: Node) -> void:
	if node is RigidBody3D:
		bodies[str(get_path_to(node))] = node
	for child in node.get_children():
		_collect_bodies(child)

func get_body_map() -> Dictionary:
	return bodies

func has_physics_authority() -> bool:
	return mode != Mode.MULTIPLAYER_CLIENT

func spawn_player(allow_grab: bool) -> void:
	var scene := load("res://player/player.tscn") as PackedScene
	local_player = scene.instantiate() as BilliardsPlayer
	local_player.name = "LocalPlayer"
	local_player.allow_local_grab = allow_grab
	var marker := get_node_or_null("PlayerSpawn") as Marker3D
	local_player.transform = Transform3D(Basis.IDENTITY, Vector3(0, 0.05, 2.5))
	if marker != null:
		local_player.transform = global_transform.affine_inverse() * marker.global_transform
	add_child(local_player)
	local_player.camera.make_current()
	print("[PoolRoom] Player spawned: ", local_player.global_position)

func _on_world_state(state: Dictionary, players: Dictionary, holding: bool) -> void:
	if targets.is_empty():
		print("[CLIENT] Received bodies: ", state.keys())
		for path in state:
			if bodies.has(path):
				bodies[path].global_transform = state[path]
	targets = state
	player_targets = players
	var own_id := multiplayer.get_unique_id()
	if is_instance_valid(local_player) and players.has(own_id):
		local_player.online_holding = holding
		if not local_player.online_spawned:
			local_player.global_transform = players[own_id]["transform"]
			local_player.head.rotation.x = players[own_id]["pitch"]
			local_player.online_spawned = true
	for id in remote_players.keys():
		if not players.has(id):
			remote_players[id].queue_free()
			remote_players.erase(id)
	for id in players:
		if id == own_id or remote_players.has(id):
			continue
		var avatar := Node3D.new()
		avatar.name = "Remote_" + str(id)
		var mesh := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.24
		capsule.height = 1.65
		mesh.mesh = capsule
		mesh.position.y = 0.825
		mesh.material_override = Geometry.material(Color.from_hsv(float(id % 100) / 100.0, 0.55, 0.85))
		avatar.add_child(mesh)
		var face := MeshInstance3D.new()
		var marker_mesh := BoxMesh.new()
		marker_mesh.size = Vector3(0.15, 0.10, 0.08)
		face.name = "LookMarker"
		face.mesh = marker_mesh
		face.position = Vector3(0,1.48,-0.22)
		avatar.add_child(face)
		var label := Label3D.new()
		label.text = str(players[id]["name"])
		label.position.y = 1.95
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		avatar.add_child(label)
		add_child(avatar)
		avatar.global_transform = players[id]["transform"]
		remote_players[id] = avatar

func _physics_process(delta: float) -> void:
	if mode != Mode.MULTIPLAYER_CLIENT:
		return
	var weight := 1.0 - exp(-25.0 * delta)
	var own_id := multiplayer.get_unique_id()
	if is_instance_valid(local_player) and player_targets.has(own_id):
		var pose: Transform3D = player_targets[own_id]["transform"]
		local_player.global_position = local_player.global_position.lerp(pose.origin, weight)
	for id in remote_players:
		if player_targets.has(id):
			var avatar: Node3D = remote_players[id]
			avatar.global_transform = avatar.global_transform.interpolate_with(player_targets[id]["transform"], weight)
			var face := avatar.get_node_or_null("LookMarker") as Node3D
			if face != null:
				face.rotation.x = float(player_targets[id]["pitch"])
	for path in targets:
		if bodies.has(path):
			var body: RigidBody3D = bodies[path]
			body.global_transform = body.global_transform.interpolate_with(targets[path], weight)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F10:
		leave_room()
		get_viewport().set_input_as_handled()

func leave_room() -> void:
	if leaving:
		return
	leaving = true
	if mode == Mode.MULTIPLAYER_CLIENT and PoolNetwork.is_connected_to_game():
		PoolNetwork.leave_room()
	else:
		_return_to_menu()

func _on_room_changed(room: Dictionary) -> void:
	if room.is_empty():
		_return_to_menu()

func _on_disconnected(_reason: String) -> void:
	_return_to_menu()

func _on_error(message: String) -> void:
	leaving = false
	push_warning(message)

var returning := false
func _return_to_menu() -> void:
	if returning:
		return
	returning = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file.call_deferred(MENU_SCENE)

func reset_bodies() -> void:
	if mode == Mode.MULTIPLAYER_CLIENT:
		return
	if is_instance_valid(local_player):
		local_player.grabber.release()
	for path in initial:
		var body: RigidBody3D = bodies[path]
		body.global_transform = initial[path]
		body.linear_velocity = Vector3.ZERO
		body.angular_velocity = Vector3.ZERO
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, initial[path])
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
		PhysicsServer3D.body_set_state(body.get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
		body.sleeping = false
