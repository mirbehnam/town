class_name Animal
extends CharacterBody3D
## A wild animal that idles, grazes, wanders, sprints and can be hunted by villagers.

signal died(animal)

enum State { IDLE, EAT, WALK, RUN, DEAD }

var species: Dictionary = {}
var species_index: int = 0
var health: float = 100.0
var dead: bool = false
var hunter_id: int = -1

var _world: DesertWorld
var _manager
var _model: Node3D
var _anim: AnimationPlayer
var _state: int = State.IDLE
var _state_timer: float = 0.0
var _target := Vector3.ZERO
var _sprint_left: float = 0.0
var _sprint_cooldown: float = 0.0
var _threat_timer: float = 0.0
var _threat_pos := Vector3.INF
var _stuck_timer: float = 0.0
var _last_position := Vector3.ZERO
var _death_timer: float = 0.0
var _rng := RandomNumberGenerator.new()
var _last_anim: String = ""
var _yaw_offset: float = 0.0


func setup(world: DesertWorld, data: Dictionary, manager, spawn_position: Vector3, seed_value: int) -> void:
	_world = world
	species = data
	species_index = int(data.get("index", 0))
	_manager = manager
	_rng.seed = seed_value
	health = float(data.get("health", 100.0))
	_yaw_offset = float(data.get("yaw_offset", 0.0))
	collision_layer = 16
	collision_mask = 8
	add_to_group("animals")

	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.42
	capsule.height = 1.2
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = 0.6
	add_child(shape)

	var packed := load(String(data["model"])) as PackedScene
	if packed == null:
		push_error("Animal model missing: " + String(data["model"]))
		return
	_model = packed.instantiate() as Node3D
	_model.scale = Vector3.ONE * float(data.get("scale", 1.0))
	_model.rotation.y = _yaw_offset
	add_child(_model)
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null:
		for clip in ["Idle", "Idle_2", "Idle_Headlow", "Idle_2_HeadLow", "Walk", "Gallop", "Eating"]:
			if _anim.has_animation(clip):
				_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		if _anim.has_animation("Death"):
			_anim.get_animation("Death").loop_mode = Animation.LOOP_NONE
	global_position = spawn_position
	global_position.y = _height_at(global_position.x, global_position.z)
	_last_position = global_position
	_choose_idle(true)


func is_alive() -> bool:
	return not dead


func get_species_name() -> String:
	return String(species.get("name", "حیوان"))


func get_meat() -> int:
	return int(species.get("meat", 1))


func claim(npc_index: int) -> void:
	hunter_id = npc_index


func release(npc_index: int) -> void:
	if hunter_id == npc_index:
		hunter_id = -1


func take_hit(damage: float, from_position: Vector3) -> void:
	if dead:
		return
	health -= damage
	var away := global_position - from_position
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	_start_sprint(away.normalized(), 2.4, 4.6)
	if health <= 0.0:
		_die()


func _physics_process(delta: float) -> void:
	if dead:
		_death_timer -= delta
		if _death_timer <= 0.0:
			queue_free()
		return
	_sprint_cooldown = maxf(0.0, _sprint_cooldown - delta)
	_threat_timer -= delta
	if _threat_timer <= 0.0:
		_threat_timer = 0.3
		_threat_pos = Vector3.INF
		if _manager != null:
			_threat_pos = _manager.get_nearest_human(global_position, float(species.get("alert_radius", 20.0)))
	if _threat_pos != Vector3.INF:
		_handle_threat(delta)
	else:
		_handle_calm(delta)
	if _state == State.WALK or _state == State.RUN:
		_move_animal(delta)
	else:
		velocity = Vector3.ZERO


func _handle_threat(delta: float) -> void:
	var away := global_position - _threat_pos
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0))
	away = away.normalized()
	if _sprint_left > 0.0:
		_sprint_left -= delta
		_state = State.RUN
		_state_timer = 0.0
		_target = _clamp_target(global_position + away * 10.0)
	elif _sprint_cooldown <= 0.0:
		_start_sprint(away, 2.2, 5.5)
	else:
		# Out of breath: trot just enough to look alive, but let the hunter close in.
		_state = State.WALK
		_state_timer = 0.8
		_target = _clamp_target(global_position + away * 5.0)
		_set_anim("Walk")


func _handle_calm(delta: float) -> void:
	_state_timer -= delta
	if _state == State.RUN and _sprint_left > 0.0:
		_sprint_left -= delta
		if _sprint_left <= 0.0:
			_choose_idle(false)
			return
	if _state_timer <= 0.0:
		if _state == State.IDLE or _state == State.EAT:
			_choose_wander()
		else:
			_choose_idle(false)


func _start_sprint(away: Vector3, duration: float, cooldown: float) -> void:
	_sprint_left = duration
	_sprint_cooldown = duration + cooldown
	_state = State.RUN
	_state_timer = 0.0
	var side := Vector3(-away.z, 0.0, away.x) * _rng.randf_range(-0.25, 0.25)
	_target = _clamp_target(global_position + (away + side).normalized() * 22.0)
	_set_anim("Gallop")


func _choose_idle(initial: bool) -> void:
	_state = State.EAT if (initial or _rng.randf() < 0.5) else State.IDLE
	_state_timer = _rng.randf_range(2.2, 6.0)
	_set_anim("Eating" if _state == State.EAT else "Idle")
	velocity = Vector3.ZERO


func _choose_wander() -> void:
	var angle := _rng.randf_range(0.0, TAU)
	var distance := _rng.randf_range(7.0, 26.0)
	_target = _clamp_target(global_position + Vector3(cos(angle) * distance, 0.0, sin(angle) * distance))
	if _rng.randf() < 0.18:
		_state = State.RUN
		_state_timer = _rng.randf_range(1.2, 2.6)
		_sprint_left = 0.0
		_sprint_cooldown = maxf(_sprint_cooldown, _state_timer + 2.5)
		_set_anim("Gallop")
	else:
		_state = State.WALK
		_state_timer = _rng.randf_range(3.0, 7.0)
		_set_anim("Walk")


func _move_animal(delta: float) -> void:
	var flat := Vector2(_target.x - global_position.x, _target.z - global_position.z)
	if flat.length() < 0.8:
		_choose_idle(false)
		return
	var dir := Vector3(flat.x, 0.0, flat.y).normalized()
	var speed := float(species.get("walk_speed", 2.0))
	if _state == State.RUN:
		speed = float(species.get("run_speed", 7.0))
	var step := minf(speed * delta, 0.55)
	var motion := Vector3(dir.x * step, 0.0, dir.z * step)
	var collision := move_and_collide(motion, false, 0.01, true)
	if collision != null:
		var slide: Vector3 = motion.slide(collision.get_normal())
		slide.y = 0.0
		move_and_collide(slide, false, 0.01, true)
	global_position.y = _height_at(global_position.x, global_position.z)
	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-8.0 * delta))
	_stuck_timer += delta
	if _stuck_timer >= 1.5:
		_stuck_timer = 0.0
		if global_position.distance_to(_last_position) < 0.18:
			_target = _clamp_target(global_position + Vector3(_rng.randf_range(-1.0, 1.0), 0.0, _rng.randf_range(-1.0, 1.0)).normalized() * 12.0)
		_last_position = global_position


func _clamp_target(point: Vector3) -> Vector3:
	if _world == null:
		return point
	var limit := float(_world.SIZE) * 0.5 - 70.0
	point.x = clampf(point.x, -limit, limit)
	point.z = clampf(point.z, -limit, limit)
	point.y = _height_at(point.x, point.z)
	return point


func _height_at(x: float, z: float) -> float:
	return _world.height_at(x, z) if _world != null else 0.0


func _set_anim(anim_name: String, force: bool = false) -> void:
	if _anim == null or not _anim.has_animation(anim_name):
		return
	if force or _last_anim != anim_name:
		_anim.play(anim_name, 0.18)
		_last_anim = anim_name


func _die() -> void:
	if dead:
		return
	dead = true
	_state = State.DEAD
	velocity = Vector3.ZERO
	collision_layer = 0
	collision_mask = 0
	_death_timer = 7.0
	_set_anim("Death", true)
	died.emit(self)
