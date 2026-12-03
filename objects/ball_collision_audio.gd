extends Node3D
class_name BallCollisionAudio
const SAMPLE_HZ := 44100.0
const BUFFER_LENGTH := 0.1
const DEFAULT_BALL_RADIUS := 0.028575

@export var voice_count: int = 8
@export var master_volume_db: float = 0.0
@export var min_impact_speed: float = 0.04
@export var full_impact_speed: float = 3.0
@export var max_hits_per_frame: int = 4
@export var debug_print: bool = false

var balls: Array[RigidBody3D] = []
var radii: PackedFloat32Array = PackedFloat32Array()
var last_pos: PackedVector3Array = PackedVector3Array()
var last_vel: PackedVector3Array = PackedVector3Array()
var touching: Dictionary = {}
var pair_cooldown: Dictionary = {}
var primed := false
var voices: Array[Dictionary] = []
var enabled := true

func _ready() -> void:
	if PoolNetwork.server_mode or DisplayServer.get_name() == "headless":
		enabled = false
		set_physics_process(false)
		set_process(false)
		return
	for i in range(voice_count):
		voices.append(_make_voice(i))
	_collect_balls.call_deferred()

func _make_voice(index: int) -> Dictionary:
	var player := AudioStreamPlayer3D.new()
	player.name = "ClackVoice%d" % index
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = SAMPLE_HZ
	generator.buffer_length = BUFFER_LENGTH
	player.stream = generator
	player.unit_size = 4.0
	player.max_db = 6.0
	player.volume_db = master_volume_db
	player.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
	add_child(player)
	return {
		"player": player,
		"playback": null,
		"active": false,
		"started": 0,
		"t": 0.0,
		"length": 0.0,
		"amp": 0.0,
		"freq": 2000.0,
		"tau": 0.03,
		"noise": 0.3,
		"noise_tau": 0.002,
		"bright": 1.0,
		"glide": 0.0,
		"phases": [0.0, 0.0, 0.0],
		"stop_at": -1,
	}

func _collect_balls() -> void:
	var root := get_parent()
	while root != null and not root.has_method("reset_bodies"):
		root = root.get_parent()
	if root == null:
		root = get_parent()
	_find_balls(root)
	radii.resize(balls.size())
	last_pos.resize(balls.size())
	last_vel.resize(balls.size())
	for i in range(balls.size()):
		radii[i] = _ball_radius(balls[i])
		last_pos[i] = balls[i].global_position
		last_vel[i] = Vector3.ZERO
	if debug_print:
		print("[BallAudio] Tracking ", balls.size(), " balls")

func _find_balls(node: Node) -> void:
	if node is RigidBody3D:
		var n := String(node.name)
		if n == "CueBall" or (n.begins_with("Ball") and n.substr(4).is_valid_int()):
			balls.append(node as RigidBody3D)
	for child in node.get_children():
		_find_balls(child)

func _ball_radius(ball: RigidBody3D) -> float:
	for child in ball.get_children():
		if child is CollisionShape3D:
			var shape := (child as CollisionShape3D).shape
			var s := ball.global_basis.get_scale().x
			if shape is CapsuleShape3D:
				return (shape as CapsuleShape3D).radius * s
			if shape is SphereShape3D:
				return (shape as SphereShape3D).radius * s
	return DEFAULT_BALL_RADIUS

func _physics_process(delta: float) -> void:
	if balls.is_empty() or delta <= 0.0:
		return
	var count := balls.size()
	var pos := PackedVector3Array()
	var vel := PackedVector3Array()
	var teleported := PackedByteArray()
	pos.resize(count)
	vel.resize(count)
	teleported.resize(count)
	for i in range(count):
		if not is_instance_valid(balls[i]):
			pos[i] = last_pos[i]
			vel[i] = Vector3.ZERO
			teleported[i] = 1
			continue
		pos[i] = balls[i].global_position
		var v := (pos[i] - last_pos[i]) / delta
		if v.length() > 15.0:
			v = Vector3.ZERO
			teleported[i] = 1
		vel[i] = v

	var hits: Array[Dictionary] = []
	var now := Time.get_ticks_msec()
	for i in range(count):
		for j in range(i + 1, count):
			var key := i * 64 + j
			var offset := pos[j] - pos[i]
			var dist := offset.length()
			var contact_dist := (radii[i] + radii[j]) * 1.04 + 0.0005
			var is_touching := dist < contact_dist
			var was_touching: bool = touching.get(key, true)
			touching[key] = is_touching
			if not primed or not is_touching or was_touching:
				continue
			if teleported[i] == 1 or teleported[j] == 1 or dist < 0.000001:
				continue
			if now - int(pair_cooldown.get(key, -100000)) < 60:
				continue
			var normal := offset / dist # from ball i toward ball j
			var rel_a := last_vel[i] - last_vel[j]
			var rel_b := vel[i] - vel[j]
			var rel := rel_a if rel_a.dot(normal) >= rel_b.dot(normal) else rel_b
			var normal_speed := rel.dot(normal)
			if normal_speed < min_impact_speed:
				continue
			var rel_speed := maxf(rel.length(), 0.0001)
			# 1.0 = dead-on hit, 0.0 = paper-thin graze.
			var directness := clampf(normal_speed / rel_speed, 0.0, 1.0)
			var angle_deg := rad_to_deg(acos(directness))
			pair_cooldown[key] = now
			hits.append({
				"pos": pos[i] + normal * radii[i],
				"speed": normal_speed,
				"tangent_speed": sqrt(maxf(rel_speed * rel_speed - normal_speed * normal_speed, 0.0)),
				"directness": directness,
				"angle": angle_deg,
				"names": "%s/%s" % [balls[i].name, balls[j].name],
			})

	if not hits.is_empty():
		hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["speed"] > b["speed"])
		for k in range(mini(hits.size(), max_hits_per_frame)):
			_play_hit(hits[k])

	for i in range(count):
		last_vel[i] = vel[i]
		last_pos[i] = pos[i]
	primed = true

func _play_hit(hit: Dictionary) -> void:
	var directness: float = hit["directness"]
	var strength := clampf(float(hit["speed"]) / full_impact_speed, 0.0, 1.0)
	var voice := _free_voice()
	var player: AudioStreamPlayer3D = voice["player"]
	player.global_position = hit["pos"]
	player.volume_db = master_volume_db
	player.stop()
	player.play()
	voice["playback"] = player.get_stream_playback()
	voice["active"] = true
	voice["started"] = Time.get_ticks_msec()
	voice["t"] = 0.0
	voice["phases"] = [0.0, 0.0, 0.0]
	voice["stop_at"] = -1

	var jitter := randf_range(0.96, 1.04)
	# Loudness: mostly from impact speed, a head-on hit is a bit louder.
	voice["amp"] = lerpf(0.05, 0.85, sqrt(strength)) * lerpf(0.55, 1.0, directness)
	# Pitch: head-on = bright & high, glancing = duller & lower.
	voice["freq"] = lerpf(1600.0, 3300.0, directness) * (1.0 + 0.15 * strength) * jitter
	# Decay: head-on = short snap, glancing = slightly longer ring.
	voice["tau"] = lerpf(0.050, 0.016, directness)
	# Click transient (white noise burst) is strongest on a square hit.
	voice["noise"] = lerpf(0.12, 0.65, directness)
	voice["noise_tau"] = lerpf(0.0045, 0.0014, directness)
	# Upper partials: more "crack" when direct.
	voice["bright"] = lerpf(0.25, 1.0, directness)
	# Glancing hits slide the pitch down a touch (a little "tsk").
	voice["glide"] = 0.10 * (1.0 - directness)
	voice["length"] = minf(float(voice["tau"]) * 7.0, 0.35)

	if debug_print:
		print("[BallAudio] %s angle=%.0f° speed=%.2f m/s" % [hit["names"], hit["angle"], hit["speed"]])
	fill_buffer(voice)

func _free_voice() -> Dictionary:
	var oldest: Dictionary = voices[0]
	for v in voices:
		if not v["active"]:
			return v
		if int(v["started"]) < int(oldest["started"]):
			oldest = v
	return oldest

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	for voice in voices:
		if voice["active"]:
			fill_buffer(voice)
		elif int(voice["stop_at"]) >= 0 and now >= int(voice["stop_at"]):
			(voice["player"] as AudioStreamPlayer3D).stop()
			voice["stop_at"] = -1

func fill_buffer(voice: Dictionary) -> void:
	var playback := voice["playback"] as AudioStreamGeneratorPlayback
	if playback == null:
		voice["active"] = false
		return
	var frames_available: int = playback.get_frames_available()
	var t: float = voice["t"]
	var length: float = voice["length"]
	var amp: float = voice["amp"]
	var f0: float = voice["freq"]
	var tau: float = voice["tau"]
	var noise: float = voice["noise"]
	var noise_tau: float = voice["noise_tau"]
	var bright: float = voice["bright"]
	var glide: float = voice["glide"]
	var phases: Array = voice["phases"]
	# Modal synthesis: a hard sphere rings at a few inharmonic partials.
	var ratios := [1.0, 2.76, 5.40]
	var gains := [1.0, 0.55 * bright, 0.30 * bright]
	var dt := 1.0 / SAMPLE_HZ
	for i in range(frames_available):
		if t >= length:
			break
		var freq := f0 * (1.0 - glide * (1.0 - exp(-t / 0.02)))
		var sample := 0.0
		for k in range(3):
			var env := exp(-t / (tau / (1.0 + 0.7 * k)))
			sample += float(gains[k]) * sin(float(phases[k]) * TAU) * env
			phases[k] = fmod(float(phases[k]) + freq * float(ratios[k]) * dt, 1.0)
		sample *= 0.55
		sample += noise * randf_range(-1.0, 1.0) * exp(-t / noise_tau)
		# 1 ms attack ramp avoids a DC pop at the very first sample.
		sample *= amp * minf(t / 0.001, 1.0)
		playback.push_frame(Vector2.ONE * clampf(sample, -1.0, 1.0)) # Stereo (left, right)
		t += dt
	voice["t"] = t
	voice["phases"] = phases
	if t >= length:
		voice["active"] = false
		# Let the already-queued samples drain, then stop the player.
		voice["stop_at"] = Time.get_ticks_msec() + int(BUFFER_LENGTH * 1000.0) + 50
