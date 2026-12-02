extends RefCounted

static func material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	return m

static func box(parent: Node3D, label: String, pos: Vector3, size: Vector3, color: Color, angle: float = 0.0) -> void:
	var mesh := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mesh.mesh = b
	mesh.material_override = material(color)
	mesh.position = pos
	mesh.rotation.y = angle
	mesh.name = label + "Mesh"
	parent.add_child(mesh)
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	collider.position = pos
	collider.rotation.y = angle
	collider.name = label + "Shape"
	parent.add_child(collider)

static func static_body(root: Node3D, label: String) -> StaticBody3D:
	var b := StaticBody3D.new()
	b.name = label
	b.collision_layer = 1
	b.collision_mask = 7
	root.add_child(b)
	return b

static func rigid(root: Node3D, label: String, pos: Vector3, mass: float, bounce: float) -> RigidBody3D:
	var b := RigidBody3D.new()
	b.name = label
	b.position = pos
	b.mass = mass
	b.collision_layer = 2
	b.collision_mask = 3
	b.continuous_cd = true
	b.linear_damp = 0.12
	b.angular_damp = 0.12
	var mat := PhysicsMaterial.new()
	mat.friction = 0.2
	mat.bounce = bounce
	b.physics_material_override = mat
	b.add_to_group("grabbable")
	root.add_child(b)
	return b

static func ball(root: Node3D, label: String, pos: Vector3, color: Color) -> void:
	var b := rigid(root, label, pos, 0.17, 0.83)
	var mesh := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.028575
	sphere.height = 0.05715
	mesh.mesh = sphere
	mesh.material_override = material(color)
	b.add_child(mesh)
	var collider := CollisionShape3D.new()
	var shape := SphereShape3D.new()
	shape.radius = sphere.radius
	collider.shape = shape
	b.add_child(collider)

static func build(root: Node3D) -> void:
	var floor := static_body(root, "Floor")
	box(floor, "Floor", Vector3(0,-0.1,0), Vector3(6,0.2,6), Color("63584e"))
	var walls := static_body(root, "Walls")
	for side in [-1,1]:
		box(walls, "Side" + str(side), Vector3(side*3.05,1.5,0), Vector3(0.1,3,6.2), Color("9a9d96"))
		box(walls, "End" + str(side), Vector3(0,1.5,side*3.05), Vector3(6,3,0.1), Color("9a9d96"))
	var table := static_body(root, "PoolTable")
	var wood := Color("68412b")
	var felt := Color("247b51")
	# Segmented bed leaves corner and side pocket openings.
	box(table, "BedCenter", Vector3(0,0.75,0), Vector3(1.12,0.1,2.40), felt)
	for side in [-1,1]:
		for end in [-1,1]:
			box(table, "BedWing"+str(side)+str(end), Vector3(side*0.60,0.75,end*0.60), Vector3(0.08,0.1,1.04), felt)
			box(table, "LongRail"+str(side)+str(end), Vector3(side*0.67,0.84,end*0.63), Vector3(0.10,0.10,1.10), wood)
			box(table, "Leg"+str(side)+str(end), Vector3(side*0.47,0.35,end*0.94), Vector3(0.13,0.70,0.13), wood)
		box(table, "EndRail"+str(side), Vector3(0,0.84,side*1.25), Vector3(1.12,0.10,0.10), wood)
	ball(root, "CueBall", Vector3(0,0.835,0.75), Color.WHITE)
	var colors := [Color.GOLD, Color.BLUE, Color.RED, Color.PURPLE, Color.ORANGE, Color.GREEN, Color.MAROON, Color.BLACK]
	var n := 1
	for row in range(5):
		for col in range(row+1):
			ball(root, "Ball%02d" % n, Vector3((col-row*0.5)*0.060,0.835,-0.48-row*0.052), colors[(n-1)%colors.size()])
			n += 1
	var cue := rigid(root, "PoolQue", Vector3(-1.15,0.06,0.15), 0.55, 0.1)
	box(cue, "Cue", Vector3.ZERO, Vector3(0.025,0.025,1.45), Color("bd905a"))
	var chalk := rigid(root, "PoolChalk", Vector3(0.25,0.84,0.9),0.025,0.1)
	box(chalk, "Chalk", Vector3.ZERO, Vector3(0.025,0.025,0.025), Color.CORNFLOWER_BLUE)
	var rack := rigid(root, "PoolRack", Vector3(1.15,0.05,-0.8),0.2,0.1)
	box(rack,"Base",Vector3(0,0,0.13),Vector3(0.34,0.035,0.025),wood)
	box(rack,"Left",Vector3(-0.085,0,-0.015),Vector3(0.025,0.035,0.34),wood,-PI/6)
	box(rack,"Right",Vector3(0.085,0,-0.015),Vector3(0.025,0.035,0.34),wood,PI/6)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-65,-25,0)
	light.shadow_enabled = true
	root.add_child(light)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("424b55")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color.WHITE
	e.ambient_light_energy = 0.65
	env.environment = e
	root.add_child(env)
