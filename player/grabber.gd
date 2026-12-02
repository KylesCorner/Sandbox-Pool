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
# 0 = detect the narrower end automatically; +/-1 overrides the tip direction.
@export_range(-1, 1, 1) var cue_tip_sign: int = 0
@export var max_shot_speed: float = 5.0
const CueAim = preload("res://player/cue_aim.gd")
var cue_aim = CueAim.new()
var shot_started := false

# Safe rack pickup, active only when the triangle is near a ball.
@export var rack_lift_height: float = 0.18
@export var rack_clear_radius: float = 0.36
@export var rack_carry_speed: float = 3.0
var rack_safe_hold := false
var rack_floor_y := 0.0
var rack_saved_layer := 0
var rack_saved_mask := 0
var rack_saved_freeze := false
var rack_level_basis := Basis.IDENTITY

@onready var ray: RayCast3D = $GrabRay
var held_body: RigidBody3D
var hold_distance: float = 1.2
var grab_offset := Vector3.ZERO
var desired_rotation := Quaternion.IDENTITY
var saved_gravity: float = 1.0
var saved_can_sleep := true
var toggle_pending := false

func _ready() -> void:
	ray.target_position = Vector3(0, 0, -reach)

func has_held_object() -> bool:
	return is_instance_valid(held_body) and not held_body.is_queued_for_deletion()

func request_toggle() -> void:
	toggle_pending = not toggle_pending

func adjust_distance(amount: float) -> void:
	if has_held_object():
		hold_distance = clampf(hold_distance + amount, min_hold_distance, reach)

func rotate_held(mouse_delta: Vector2, sensitivity: float) -> void:
	if rack_safe_hold or not has_held_object():
		return
	var camera_basis := global_basis.orthonormalized()
	var yaw := Quaternion(camera_basis.y, -mouse_delta.x * sensitivity)
	var pitch := Quaternion(camera_basis.x, -mouse_delta.y * sensitivity)
	desired_rotation = (yaw * pitch * desired_rotation).normalized()

func update_hold() -> void:
	if shot_started:
		if not _shot_target_valid():
			cancel_shot()
		else:
			cue_aim.update_pose()
		return
	if toggle_pending:
		toggle_pending = false
		if has_held_object():
			if rack_safe_hold and _rack_near_ball(held_body.global_position):
				print("[RACK] Move the rack away from the balls before dropping it.")
			else:
				release()
		else:
			_try_grab()
	if rack_safe_hold:
		if has_held_object():
			_update_rack_carry()
		else:
			rack_safe_hold = false
			held_body = null
		return
	if not has_held_object():
		held_body = null
		return
	var target_point := global_position - global_basis.z.normalized() * hold_distance
	var actual_point := held_body.to_global(grab_offset)
	if actual_point.distance_to(target_point) > break_distance:
		release()
		return
	var target_origin := target_point - Basis(desired_rotation) * grab_offset
	var acceleration := (target_origin - held_body.global_position) * position_strength
	acceleration -= held_body.linear_velocity * position_damping
	held_body.apply_central_force(acceleration.limit_length(max_acceleration) * held_body.mass)
	var current_rotation := held_body.global_basis.orthonormalized().get_rotation_quaternion()
	var error := (desired_rotation * current_rotation.inverse()).normalized()
	if error.w < 0.0:
		error = Quaternion(-error.x, -error.y, -error.z, -error.w)
	var angular_acceleration := Vector3(error.x, error.y, error.z) * 2.0 * rotation_strength
	angular_acceleration -= held_body.angular_velocity * rotation_damping
	var inverse_inertia := held_body.get_inverse_inertia_tensor()
	if inverse_inertia.determinant() > 0.0:
		held_body.apply_torque(inverse_inertia.inverse() * angular_acceleration.limit_length(120.0))

func _try_grab() -> void:
	ray.force_raycast_update()
	var hit := ray.get_collider()
	if hit == null:
		print("[GRAB] Ray missed (reach=", reach, ")")
		return
	# E interacts with a button before attempting a rigid body grab.
	var interactable := hit as Node
	if interactable != null and interactable.is_in_group("interactable"):
		if interactable.has_method("activate"):
			var player := get_parent().get_parent()
			interactable.call("activate", player)
		return
	var body := hit as RigidBody3D
	if not is_instance_valid(body):
		print("[GRAB] Blocked by: ", hit)
		return
	if body.freeze or not body.is_in_group("grabbable"):
		print("[GRAB] Rejected: ", body.name, " frozen=", body.freeze, " grabbable=", body.is_in_group("grabbable"))
		return
	if body.has_meta("billiards_grabber"):
		var owner_ref := body.get_meta("billiards_grabber") as WeakRef
		if owner_ref != null and is_instance_valid(owner_ref.get_ref()):
			print("[GRAB] Already held: ", body.name)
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
	if _is_rack(body) and _rack_near_ball(body.global_position):
		_begin_rack_carry()
	print("[GRAB] Acquired: ", body.name)

func release() -> void:
	cancel_shot()
	_end_rack_carry()
	toggle_pending = false
	if is_instance_valid(held_body) and not held_body.is_queued_for_deletion():
		held_body.gravity_scale = saved_gravity
		held_body.can_sleep = saved_can_sleep
		held_body.remove_meta("billiards_grabber")
	held_body = null

func _exit_tree() -> void:
	release()


# Safe rack manipulation runs on the same authority as regular grabbing.
func _is_rack(body: RigidBody3D) -> bool:
	return is_instance_valid(body) and (body.is_in_group("pool_rack") or String(body.name) in ["PoolRack", "Rack"])

func _rack_near_ball(position: Vector3) -> bool:
	# Each server room has a separate World3D. Never inspect another room's balls.
	var world := get_world_3d()
	for node in get_tree().get_nodes_in_group("grabbable"):
		var ball := node as RigidBody3D
		if not is_instance_valid(ball) or ball.is_queued_for_deletion() or ball == held_body:
			continue
		if ball.get_world_3d() != world:
			continue
		var ball_name := String(ball.name)
		if not (ball.is_in_group("pool_ball") or _is_cue_ball(ball) or ball_name.begins_with("Ball")):
			continue
		# Use the projected footprint, so E cannot drop the rack onto a ball.
		var separation := ball.global_position - position
		separation.y = 0.0
		if separation.length_squared() < rack_clear_radius * rack_clear_radius:
			return true
	return false

func _begin_rack_carry() -> void:
	var rack := held_body
	rack_saved_layer = rack.collision_layer
	rack_saved_mask = rack.collision_mask
	rack_saved_freeze = rack.freeze
	rack_safe_hold = true
	# Disable contacts BEFORE the lift; no lateral impulse is imparted to balls.
	rack.collision_layer = 0
	rack.collision_mask = 0
	rack.freeze = true
	rack.linear_velocity = Vector3.ZERO
	rack.angular_velocity = Vector3.ZERO
	var pose := rack.global_transform
	rack_floor_y = pose.origin.y + maxf(rack_lift_height, 0.10)
	pose.origin.y = rack_floor_y
	# Preserve heading, but keep the rack horizontal during protected carry.
	rack_level_basis = Basis(Vector3.UP, pose.basis.orthonormalized().get_euler().y)
	pose.basis = rack_level_basis
	rack.global_transform = pose
	PhysicsServer3D.body_set_state(rack.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, pose)
	grab_offset = Vector3.ZERO
	desired_rotation = rack_level_basis.get_rotation_quaternion()
	print("[RACK] Lifted. Move aside and press E to drop.")

func _update_rack_carry() -> void:
	var target := global_position - global_basis.z.normalized() * hold_distance
	target.y = maxf(target.y, rack_floor_y)
	var pose := held_body.global_transform
	pose.origin = pose.origin.move_toward(target, maxf(rack_carry_speed, 0.1) * get_physics_process_delta_time())
	pose.origin.y = maxf(pose.origin.y, rack_floor_y)
	pose.basis = rack_level_basis
	held_body.global_transform = pose
	PhysicsServer3D.body_set_state(held_body.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, pose)

func _end_rack_carry() -> void:
	if not rack_safe_hold:
		return
	rack_safe_hold = false
	if not is_instance_valid(held_body) or held_body.is_queued_for_deletion():
		return
	# All release paths (drop, reset, disconnect) restore the original physics.
	held_body.linear_velocity = Vector3.ZERO
	held_body.angular_velocity = Vector3.ZERO
	held_body.collision_layer = rack_saved_layer
	held_body.collision_mask = rack_saved_mask
	held_body.freeze = rack_saved_freeze
	held_body.sleeping = false

# Cue and ball identity are independent of their textures.
func _is_cue(body: RigidBody3D) -> bool:
	return is_instance_valid(body) and (body.is_in_group("pool_cue") or String(body.name) in ["PoolQue", "PoolCue", "CueStick"])

func _is_cue_ball(body: RigidBody3D) -> bool:
	return is_instance_valid(body) and (body.is_in_group("cue_ball") or String(body.name) in ["CueBall", "PoolBall"])

func is_aiming() -> bool:
	return shot_started

# Called from a physics tick, never by an arbitrary client transform.
func begin_shot() -> bool:
	if shot_started or not has_held_object() or not _is_cue(held_body):
		return false
	var excluded: Array[RID] = [held_body.get_rid()]
	var player := get_parent().get_parent() as CollisionObject3D
	if player != null:
		excluded.append(player.get_rid())
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position - global_basis.z.normalized() * reach, ray.collision_mask, excluded)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	var target := hit.get("collider") as RigidBody3D
	if not _is_cue_ball(target) or target.freeze or target.has_meta("billiards_grabber"):
		return false
	if target.linear_velocity.length() > 0.15:
		return false
	var heading := -global_basis.z
	heading.y = 0.0
	if heading.length_squared() < 0.000001:
		heading = Vector3.FORWARD
	shot_started = cue_aim.begin(held_body, target, heading.normalized(), cue_tip_sign)
	return shot_started

func _shot_target_valid() -> bool:
	if not shot_started or not cue_aim.active() or not has_held_object():
		return false
	var target: RigidBody3D = cue_aim.ball
	return held_body == cue_aim.cue and not target.freeze and not target.has_meta("billiards_grabber") and global_position.distance_to(target.global_position) <= reach + 0.15 and target.linear_velocity.length() <= 0.15

func preview_shot(direction: Vector3, power: float) -> void:
	if _shot_target_valid():
		cue_aim.set_preview(direction, power)

func shoot_ball(direction: Vector3, power: float) -> bool:
	if not _shot_target_valid() or not direction.is_finite() or not is_finite(power):
		cancel_shot()
		return false
	var horizontal := Vector3(direction.x, 0.0, direction.z)
	if horizontal.length_squared() < 0.000001 or power <= 0.0:
		cancel_shot()
		return false
	var target: RigidBody3D = cue_aim.ball
	cancel_shot()
	target.sleeping = false
	target.apply_central_impulse(horizontal.normalized() * clampf(power, 0.0, 1.0) * max_shot_speed * target.mass)
	return true

func cancel_shot() -> void:
	if not shot_started:
		return
	shot_started = false
	cue_aim.restore()
