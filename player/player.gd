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

func _ready() -> void:
	grabber.ray.add_exception(self)
	camera.make_current()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			grabber.release()
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_E and _mouse_captured() and allow_local_grab:
			grabber.request_toggle()
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and not _mouse_captured():
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
			return
		if _mouse_captured() and allow_local_grab:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				grabber.adjust_distance(0.15)
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				grabber.adjust_distance(-0.15)

	if event is InputEventMouseMotion and _mouse_captured():
		if allow_local_grab and grabber.has_held_object() and Input.is_physical_key_pressed(KEY_R):
			grabber.rotate_held(event.relative, object_rotation_sensitivity)
		else:
			rotate_y(-event.relative.x * mouse_sensitivity)
			head.rotation.x = clampf(head.rotation.x - event.relative.y * mouse_sensitivity, deg_to_rad(-85), deg_to_rad(85))

func _physics_process(delta: float) -> void:
	var move := Vector2.ZERO
	if _mouse_captured():
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	var direction := global_basis * Vector3(move.x, 0.0, move.y).normalized()
	var speed := sprint_speed if Input.is_physical_key_pressed(KEY_SHIFT) else walk_speed
	velocity.x = direction.x * speed
	velocity.z = direction.z * speed
	if not is_on_floor():
		velocity += get_gravity() * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	if not _mouse_captured() or not allow_local_grab:
		if grabber.has_held_object():
			grabber.release()
	else:
		grabber.update_hold()

	_update_hint()

func _update_hint() -> void:
	if not _mouse_captured():
		hint.text = "Click to capture mouse"
	elif not allow_local_grab:
		hint.text = "Online grabbing not connected yet | Esc: cursor"
	elif grabber.has_held_object():
		hint.text = "E: Drop | Wheel: Distance | Hold R + mouse: Rotate"
	else:
		hint.text = "E: Grab | WASD: Move | Esc: Cursor"

func _mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
