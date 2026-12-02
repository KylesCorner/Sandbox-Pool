extends StaticBody3D
## Reusable world-space interaction button. Assign Action on each instance.

enum Action { RESET_TABLE, EXIT_ROOM }

@export var action: Action = Action.RESET_TABLE
@export_range(0.0, 10.0, 0.1) var cooldown: float = 1.0
var last_activation: int = -1000000

func _ready() -> void:
	add_to_group("interactable")
	collision_layer = 1
	collision_mask = 0
	var label := get_node_or_null("Label3D") as Label3D
	if label != null:
		label.text = "RESET TABLE" if action == Action.RESET_TABLE else "EXIT ROOM"

func activate(player: Node) -> void:
	var room := _find_room()
	if room == null or not is_instance_valid(player):
		return
	if not bool(room.call("has_physics_authority")):
		return
	if not room.is_ancestor_of(player):
		return
	if action == Action.RESET_TABLE:
		var now := Time.get_ticks_msec()
		if now - last_activation < cooldown * 1000.0:
			return
		last_activation = now
	# Defer so room membership and physics bodies are not modified while
	# the server is iterating over its players in _physics_process().
	if PoolNetwork.server_mode:
		PoolNetwork.call_deferred("activate_room_button", player, room, int(action))
	elif action == Action.RESET_TABLE:
		room.call_deferred("reset_bodies")
	elif action == Action.EXIT_ROOM:
		room.call_deferred("leave_room")

func _find_room() -> Node:
	var node := get_parent()
	while node != null:
		if node.has_method("reset_bodies") and node.has_method("has_physics_authority"):
			return node
		node = node.get_parent()
	return null
