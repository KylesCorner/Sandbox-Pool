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

const SHOT_INTERFACE_SCENE = preload("res://ui/shot_interface.tscn")
var shot_interface: PoolShotInterface
var shot_waiting := false
var shot_wait_time := 0.0
var local_shot_begin := false
var local_shot_finish := -1
var final_direction := Vector3.FORWARD
var final_power := 0.0
var preview_timer := 0.0
var last_preview_direction := Vector3.ZERO
var last_preview_power := -1.0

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
		set_process_input(false)
	else:
		camera.make_current()
		_setup_shot_interface()
		PoolNetwork.cue_shot_state.connect(_on_server_shot_state)

# Local HUD only: never create a UI for server-controlled characters.
func _setup_shot_interface() -> void:
	shot_interface = get_node_or_null("HUD/ShotInterface") as PoolShotInterface
	if shot_interface == null:
		shot_interface = SHOT_INTERFACE_SCENE.instantiate() as PoolShotInterface
		shot_interface.name = "ShotInterface"
		shot_interface.hide()
		$HUD.add_child(shot_interface)
	shot_interface.hide()
	shot_interface.shoot_requested.connect(_on_shoot)
	shot_interface.cancelled.connect(_on_shot_cancelled)


func _shot_open() -> bool:
	return is_instance_valid(shot_interface) and shot_interface.visible


func _request_shot() -> void:
	if _shot_open() or shot_waiting:
		return
	if _is_online():
		if not online_spawned or not online_holding:
			return
		shot_waiting = true
		shot_wait_time = 0.0
		# Flush current camera yaw/pitch before asking the server to raycast.
		online_timer = 1.0
		_update_online(0.0, Vector2.ZERO)
		_send_shot(0, Vector3.FORWARD, 0.0)
	elif allow_local_grab and grabber.has_held_object():
		local_shot_begin = true

func _send_shot(operation: int, direction: Vector3, power: float) -> void:
	if _is_online():
		PoolNetwork.request_cue_shot.rpc_id(1, str(PoolNetwork.current_room["code"]), operation, direction, power)

func _open_aim(heading: Vector3) -> void:
	online_toggle = false
	online_release = false
	online_rotation = Vector2.ZERO
	online_distance = 0.0
	last_preview_direction = Vector3.ZERO
	last_preview_power = -1.0
	preview_timer = 1.0
	shot_interface.open_shot(heading, 0.35)
	$HUD/Crosshair.hide()
	hint.hide()

func _close_aim() -> void:
	if _shot_open():
		shot_interface.close_shot()
	$HUD/Crosshair.show()
	hint.show()

func _on_server_shot_state(opened: bool, direction: Vector3, reason: String) -> void:
	if opened:
		if not shot_waiting or not _mouse_captured():
			_send_shot(3, Vector3.FORWARD, 0.0)
			shot_waiting = false
			return
		shot_waiting = false
		_open_aim(direction)
	else:
		shot_waiting = false
		_close_aim()
		if not reason.is_empty():
			print("[SHOT] ", reason)

func _on_shoot(direction: Vector3, power: float) -> void:
	_close_aim()
	if _is_online():
		_send_shot(2, direction, power)
	else:
		final_direction = direction
		final_power = power
		local_shot_finish = 2

func _on_shot_cancelled() -> void:
	_close_aim()
	if _is_online():
		_send_shot(3, Vector3.FORWARD, 0.0)
	else:
		local_shot_finish = 3

func _update_shot(delta: float) -> void:
	if shot_waiting:
		shot_wait_time += delta
		if shot_wait_time > 3.0:
			shot_waiting = false
			_send_shot(3, Vector3.FORWARD, 0.0)
			print("[SHOT] Aim request timed out.")
	if local_shot_begin:
		local_shot_begin = false
		if _mouse_captured() and grabber.begin_shot():
			_open_aim(grabber.cue_aim.direction)
	if local_shot_finish != -1:
		if local_shot_finish == 2:
			grabber.shoot_ball(final_direction, final_power)
		else:
			grabber.cancel_shot()
		local_shot_finish = -1
	if not _shot_open():
		return
	if not _is_online() and not grabber.is_aiming():
		_close_aim()
		return
	var direction := shot_interface.get_shot_direction()
	var power := shot_interface.get_shot_power()
	if _is_online():
		preview_timer += delta
		if preview_timer >= 1.0 / 30.0 and (not direction.is_equal_approx(last_preview_direction) or not is_equal_approx(power, last_preview_power)):
			preview_timer = 0.0
			last_preview_direction = direction
			last_preview_power = power
			_send_shot(1, direction, power)
	else:
		grabber.preview_shot(direction, power)


func _is_online() -> bool:
	return not allow_local_grab and PoolNetwork.is_connected_to_game() and not PoolNetwork.current_room.is_empty()

func _unhandled_input(event: InputEvent) -> void:
	if _shot_open():
		# GUI gets first chance to handle mouse/keyboard input.
		get_viewport().set_input_as_handled()
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_F5:
			if _is_online():
				PoolNetwork.request_reset.rpc_id(1, str(PoolNetwork.current_room["code"]))
			else:
				get_parent().call("reset_bodies")
			get_viewport().set_input_as_handled()
			return
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			shot_waiting = false
			local_shot_begin = false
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
		if event.button_index == MOUSE_BUTTON_LEFT and _mouse_captured():
			_request_shot()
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
	_update_shot(delta)
	var move := Vector2.ZERO
	if _mouse_captured() and not _shot_open() and not shot_waiting:
		move.x = float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A))
		move.y = float(Input.is_physical_key_pressed(KEY_S)) - float(Input.is_physical_key_pressed(KEY_W))
	if _is_online():
		if online_spawned:
			_update_online(delta, move)
	else:
		step_movement(move, Input.is_physical_key_pressed(KEY_SHIFT), delta)
	if allow_local_grab and (_mouse_captured() or _shot_open()):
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
	PoolNetwork.submit_input.rpc_id(1, str(PoolNetwork.current_room["code"]), move, Input.is_physical_key_pressed(KEY_SHIFT), rotation.y, head.rotation.x, online_toggle, online_release or (not _mouse_captured() and not _shot_open()), online_distance, online_rotation)
	online_toggle = false
	online_release = false
	online_distance = 0.0
	online_rotation = Vector2.ZERO

func _update_hint() -> void:
	if not _mouse_captured():
		hint.text = "Click to capture mouse | F5: Reset | F10: Leave"
	elif _is_online():
		hint.text = "E: Drop | Wheel: Distance | R + Mouse: Rotate | LMB: Aim at cue ball" if online_holding else "E: Grab | WASD: Move | F10: Leave"
	elif allow_local_grab and grabber.has_held_object():
		hint.text = "E: Drop | Wheel: Distance | R + Mouse: Rotate | LMB: Aim at cue ball"
	else:
		hint.text = "E: Grab | WASD: Move | Esc: Cursor"

func _mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED

func _exit_tree() -> void:
	if server_controlled:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
