extends CharacterBody3D
class_name BilliardsPlayer

@export var walk_speed: float = 2.5
@export var sprint_speed: float = 4.0
@export var mouse_sensitivity: float = 0.002
@export var object_rotation_sensitivity: float = 0.005
@export var allow_local_grab: bool = true
@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var grabber: BilliardsGrabber = $Head/Grabber
@onready var hint: Label = $HUD/Hint

var server_controlled := false
var online_spawned := false
var online_holding := false
var online_timer := 0.0
var online_toggle := false
var online_release := false
var online_distance := 0.0
var online_rotation := Vector2.ZERO

func _ready() -> void:
	grabber.ray.add_exception(self)
	if server_controlled:
		($HUD as CanvasLayer).visible = false
		set_physics_process(false)
		set_process_unhandled_input(false)
	else:
		camera.make_current()

func _is_online() -> bool:
	return not allow_local_grab and PoolNetwork.is_connected_to_game() and not PoolNetwork.current_room.is_empty()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F5:
			if _is_online():
				PoolNetwork.request_reset.rpc_id(1, str(PoolNetwork.current_room["code"]))
			else:
				get_parent().call("reset_bodies")
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			grabber.release()
			online_release = true
			online_toggle = false
			online_rotation = Vector2.ZERO
			online_distance = 0.0
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_E and _mouse_captured():
			if _is_online():
				online_toggle = not online_toggle
			elif allow_local_grab:
				grabber.request_toggle()
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and not _mouse_captured():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return
		if _mouse_captured():
			var amount := 0.0
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				amount = 0.15
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				amount = -0.15
			if _is_online():
				online_distance += amount
			elif allow_local_grab:
				grabber.adjust_distance(amount)
	if event is InputEventMouseMotion and _mouse_captured():
		var rotating := Input.is_physical_key_pressed(KEY_R)
		if _is_online() and online_holding and rotating:
			online_rotation += event.relative
		elif allow_local_grab and grabber.has_held_object() and rotating:
			grabber.rotate_held(event.relative, object_rotation_sensitivity)
		else:
			rotate_y(-event.relative.x * mouse_sensitivity)
			head.rotation.x = clampf(head.rotation.x - event.relative.y * mouse_sensitivity, deg_to_rad(-85), deg_to_rad(85))

func _physics_process(delta: float) -> void:
	var move := Vector2.ZERO
	if _mouse_captured():
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if _is_online():
		if online_spawned:
			_update_online(delta, move)
	else:
		step_movement(move, Input.is_physical_key_pressed(KEY_SHIFT), delta)
	if allow_local_grab and _mouse_captured():
		grabber.update_hold()
	else:
		grabber.release()
	_update_hint()

func step_movement(move: Vector2, sprint: bool, delta: float) -> void:
	var direction := global_basis * Vector3(move.x, 0.0, move.y).normalized()
	var speed := sprint_speed if sprint else walk_speed
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity += get_gravity() * delta
	else:
		velocity.y = 0.0
	move_and_slide()

func _update_online(delta: float, move: Vector2) -> void:
	online_timer += delta
	if online_timer < 1.0 / 30.0 and not online_toggle and not online_release:
		return
	online_timer = 0.0
	PoolNetwork.submit_input.rpc_id(1, str(PoolNetwork.current_room["code"]), move, Input.is_physical_key_pressed(KEY_SHIFT), rotation.y, head.rotation.x, online_toggle, online_release or not _mouse_captured(), online_distance, online_rotation)
	online_toggle = false
	online_release = false
	online_distance = 0.0
	online_rotation = Vector2.ZERO

func _update_hint() -> void:
	if not _mouse_captured():
		hint.text = "Click to capture mouse | F5: Reset | F10: Leave"
	elif _is_online():
		hint.text = "E: Drop | Wheel: Distance | R + Mouse: Rotate" if online_holding else "E: Grab | WASD: Move | F5: Reset | F10: Leave"
	elif allow_local_grab and grabber.has_held_object():
		hint.text = "E: Drop | Wheel: Distance | R + Mouse: Rotate"
	else:
		hint.text = "E: Grab | WASD: Move | Esc: Cursor"

func _mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	if server_controlled:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
