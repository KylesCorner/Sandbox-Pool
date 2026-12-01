extends Node3D
class_name PoolRoom

enum Mode {
	SINGLEPLAYER,
	MULTIPLAYER_CLIENT,
	DEDICATED_SERVER
}

@export var mode: Mode = Mode.SINGLEPLAYER

@onready var camera: Camera3D = $Camera3D


func _ready() -> void:
	match mode:
		Mode.SINGLEPLAYER:
			setup_singleplayer()

		Mode.MULTIPLAYER_CLIENT:
			setup_multiplayer_client()

		Mode.DEDICATED_SERVER:
			setup_dedicated_server()


func setup_singleplayer() -> void:
	camera.make_current()
	print("Pool room: Singleplayer")


func setup_multiplayer_client() -> void:
	camera.make_current()
	freeze_physics(self)
	print("Pool room: Multiplayer client")


func setup_dedicated_server() -> void:
	camera.current = false
	camera.process_mode = Node.PROCESS_MODE_DISABLED
	print("Pool room: Dedicated server")


func freeze_physics(node: Node) -> void:
	if node is RigidBody3D:
		node.freeze = true

	for child in node.get_children():
		freeze_physics(child)


func has_physics_authority() -> bool:
	return mode != Mode.MULTIPLAYER_CLIENT
