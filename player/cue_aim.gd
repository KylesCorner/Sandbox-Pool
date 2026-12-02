extends RefCounted
## Actual held-cue preview. Runs only on the physics authority.
var cue: RigidBody3D
var ball: RigidBody3D
var direction := Vector3.FORWARD
var power := 0.35
var original_pose := Transform3D.IDENTITY
var original_layer: int
var original_mask: int
var original_freeze: bool
var local_tip := Vector3.ZERO
var local_axis := Vector3.FORWARD
var ball_radius := 0.028575

func active() -> bool:
	return is_instance_valid(cue) and is_instance_valid(ball)

func begin(held: RigidBody3D, target: RigidBody3D, heading: Vector3, tip_sign: int) -> bool:
	var vertices: Array[Vector3] = []
	_collect_vertices(held, held, vertices)
	if vertices.is_empty():
		_collect_collider_vertices(held, held, vertices)
	if vertices.is_empty():
		push_warning("[SHOT] Cue mesh/collider has no vertices for tip detection")
		return false
	var bounds := AABB(vertices[0], Vector3.ZERO)
	for point in vertices:
		bounds = bounds.expand(point)
	var axis_index := bounds.size.max_axis_index()
	if bounds.size[axis_index] < 0.1:
		return false
	var center := bounds.get_center()
	var lo := bounds.position[axis_index]
	var hi := bounds.end[axis_index]
	var low_width := 0.0
	var high_width := 0.0
	for point in vertices:
		var offset := point - center
		offset[axis_index] = 0.0
		if point[axis_index] < lo + (hi - lo) * 0.08:
			low_width = maxf(low_width, offset.length_squared())
		if point[axis_index] > hi - (hi - lo) * 0.08:
			high_width = maxf(high_width, offset.length_squared())
	var sign_value := tip_sign
	if sign_value == 0:
		sign_value = 1 if high_width <= low_width else -1
	local_axis = Vector3.ZERO
	local_axis[axis_index] = float(sign_value)
	local_tip = center
	local_tip[axis_index] = hi if sign_value > 0 else lo
	cue = held
	ball = target
	original_pose = cue.global_transform
	original_layer = cue.collision_layer
	original_mask = cue.collision_mask
	original_freeze = cue.freeze
	# Disable physical contacts during visual aiming. Only the shot impulse hits the ball.
	cue.freeze = true
	cue.collision_layer = 0
	cue.collision_mask = 0
	cue.linear_velocity = Vector3.ZERO
	cue.angular_velocity = Vector3.ZERO
	set_preview(heading, 0.35)
	return true

func _collect_vertices(root: Node3D, node: Node, out: Array[Vector3]) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var relative: Transform3D = root.global_transform.affine_inverse() * node.global_transform
		for i in range(node.mesh.get_surface_count()):
			var arrays: Array = node.mesh.surface_get_arrays(i)
			if arrays.size() > Mesh.ARRAY_VERTEX and arrays[Mesh.ARRAY_VERTEX] is PackedVector3Array:
				for vertex in arrays[Mesh.ARRAY_VERTEX]:
					out.append(relative * vertex)
	for child in node.get_children():
		_collect_vertices(root, child, out)

func _collect_collider_vertices(root: Node3D, node: Node, out: Array[Vector3]) -> void:
	if node is CollisionShape3D and node.shape is ConvexPolygonShape3D:
		var relative: Transform3D = root.global_transform.affine_inverse() * node.global_transform
		var convex := node.shape as ConvexPolygonShape3D
		for point in convex.points:
			out.append(relative * point)
	for child in node.get_children():
		_collect_collider_vertices(root, child, out)

func set_preview(heading: Vector3, strength: float) -> void:
	if not heading.is_finite() or not is_finite(strength):
		return
	var horizontal := Vector3(heading.x, 0.0, heading.z)
	if horizontal.length_squared() < 0.000001:
		return
	direction = horizontal.normalized()
	power = clampf(strength, 0.0, 1.0)
	update_pose()

func update_pose() -> void:
	if not active():
		return
	var aim_basis := Basis(Quaternion(local_axis, direction))
	var tip_target := ball.global_position - direction * (ball_radius + 0.012 + power * 0.25)
	cue.global_transform = Transform3D(aim_basis, tip_target - aim_basis * local_tip)

func restore() -> void:
	if is_instance_valid(cue):
		cue.global_transform = original_pose
		cue.collision_layer = original_layer
		cue.collision_mask = original_mask
		PhysicsServer3D.body_set_state(cue.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, original_pose)
		cue.freeze = original_freeze
		cue.linear_velocity = Vector3.ZERO
		cue.angular_velocity = Vector3.ZERO
		cue.sleeping = false
	cue = null
	ball = null
