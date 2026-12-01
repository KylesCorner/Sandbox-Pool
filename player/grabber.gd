extends Node3D
class_name BilliardsGrabber

@export var reach: float = 3.0
@export var min_hold_distance: float = 0.65
@export var position_strength: float = 90.0
@export var position_damping: float = 18.0
@export var rotation_strength: float = 75.0
@export var rotation_damping: float = 16.0
@export var max_acceleration: float = 65.0
@export var break_distance: float = 1.5

@onready var ray: RayCast3D = $GrabRay

var held_body: RigidBody3D
var hold_distance: float = 1.2
var grab_offset: Vector3 = Vector3.ZERO
var desired_rotation: Quaternion = Quaternion.IDENTITY
var saved_gravity: float = 1.0
var saved_can_sleep: bool = true
var toggle_pending: bool = false

func _ready() -> void:
    ray.target_position = Vector3(0, 0, -reach)

func has_held_object() -> bool:
    return is_instance_valid(held_body) and not held_body.is_queued_for_deletion()

func request_toggle() -> void:
    toggle_pending = true

func adjust_distance(amount: float) -> void:
    if has_held_object():
        hold_distance = clampf(hold_distance + amount, min_hold_distance, reach)

func rotate_held(mouse_delta: Vector2, sensitivity: float) -> void:
    if not has_held_object():
        return
    var camera_basis := global_basis.orthonormalized()
    var yaw := Quaternion(camera_basis.y, -mouse_delta.x * sensitivity)
    var pitch := Quaternion(camera_basis.x, -mouse_delta.y * sensitivity)
    desired_rotation = (yaw * pitch * desired_rotation).normalized()

# Called once per physics tick by the local player. A future dedicated
# server must validate and execute equivalent actions for online players.
func update_hold() -> void:
    if toggle_pending:
        toggle_pending = false
        if has_held_object():
            release()
        else:
            _try_grab()

    if not has_held_object():
        held_body = null
        return

    var target_point := global_position - global_basis.z.normalized() * hold_distance
    var actual_point := held_body.to_global(grab_offset)
    if actual_point.distance_to(target_point) > break_distance:
        release()
        return

    # Keep the clicked point near the camera ray, even on long cues.
    var target_origin := target_point - Basis(desired_rotation) * grab_offset
    var acceleration := (target_origin - held_body.global_position) * position_strength
    acceleration -= held_body.linear_velocity * position_damping
    held_body.apply_central_force(acceleration.limit_length(max_acceleration) * held_body.mass)

    # Quaternion PD controller. Use world-space inertia to scale torque.
    var current_rotation := held_body.global_basis.orthonormalized().get_rotation_quaternion()
    var error := (desired_rotation * current_rotation.inverse()).normalized()
    if error.w < 0.0:
        error = Quaternion(-error.x, -error.y, -error.z, -error.w)
    var angular_error := Vector3(error.x, error.y, error.z) * 2.0
    var angular_acceleration := angular_error * rotation_strength
    angular_acceleration -= held_body.angular_velocity * rotation_damping
    var inverse_inertia := held_body.get_inverse_inertia_tensor()
    if inverse_inertia.determinant() > 0.0:
        held_body.apply_torque(inverse_inertia.inverse() * angular_acceleration.limit_length(120.0))

func _try_grab() -> void:
    ray.force_raycast_update()
    var body := ray.get_collider() as RigidBody3D
    if not is_instance_valid(body) or body.freeze or not body.is_in_group("grabbable"):
        return
    # Prevent two local grabbers from claiming the same object.
    if body.has_meta("billiards_grabber"):
        var owner_ref := body.get_meta("billiards_grabber") as WeakRef
        if owner_ref != null and is_instance_valid(owner_ref.get_ref()):
            return
    body.set_meta("billiards_grabber", weakref(self))
    held_body = body
    saved_gravity = body.gravity_scale
    saved_can_sleep = body.can_sleep
    grab_offset = body.to_local(ray.get_collision_point())
    hold_distance = clampf(global_position.distance_to(ray.get_collision_point()), min_hold_distance, reach)
    desired_rotation = body.global_basis.orthonormalized().get_rotation_quaternion()
    body.gravity_scale = 0.0
    body.can_sleep = false
    body.sleeping = false

func release() -> void:
    toggle_pending = false
    if is_instance_valid(held_body) and not held_body.is_queued_for_deletion():
        held_body.gravity_scale = saved_gravity
        held_body.can_sleep = saved_can_sleep
        held_body.remove_meta("billiards_grabber")
    held_body = null

func _exit_tree() -> void:
    release()
