extends StaticBody3D

const CREDITS_SCENE := "res://ui/credits.tscn"
@export var reach: float = 3.0

func _ready() -> void:
	add_to_group("interactable")
	collision_layer = 1
	collision_mask = 0
	var label := get_node_or_null("Label3D") as Label3D
	if label != null:
		label.text = "Credits"

func activate(_player: Node) -> void:
	if PoolNetwork.server_mode:
		return
	open_credits()

func open_credits() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().change_scene_to_file.call_deferred(CREDITS_SCENE)

func _input(event: InputEvent) -> void:
	if PoolNetwork.server_mode:
		return
	if not (PoolNetwork.is_connected_to_game() and not PoolNetwork.current_room.is_empty()):
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if (event as InputEventKey).physical_keycode != KEY_E:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var from := camera.global_position
	var to := from + -camera.global_basis.z * reach
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = 1
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit["collider"] != self:
		return
	get_viewport().set_input_as_handled()
	open_credits()
