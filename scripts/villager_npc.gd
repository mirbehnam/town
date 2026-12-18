class_name VillagerNPC
extends CharacterBody3D
## Downloaded Quaternius villager with wood/iron errands, at 1/5 the player's work speed.

const NpcBackpackScript := preload("res://scripts/npc_backpack.gd")
const NpcPathServiceScript := preload("res://scripts/npc_path_service.gd")
const StoneMineSystemScript := preload("res://scripts/stone_mine_system.gd")
const MODEL_SCALE := 0.38
const WALK_SPEED := 2.15
const RUN_SPEED := 4.8
const HUNT_ATTACK_RANGE := 2.6
const HUNT_ATTACK_INTERVAL := 1.15
const HUNT_DAMAGE := 34.0
const CHOP_WORK_TIME := 21.0   # player chop is 4.2 s -> 1/5 speed
const MINE_WORK_TIME := 40.0   # player mine tick is 8 s -> 1/5 speed
const STONE_WORK_TIME := 40.0  # player stone cut is 8 s -> 1/5 speed
const WORK_SHIFT_HOURS := 8.0
const REST_HOURS := 16.0
const ARRIVE_DIST := 1.15
const GRAVITY := 20.0

enum State { SITTING, STANDING, WALKING, CHOPPING, MINING, SIT_DOWN, INSIDE, STONE_CUTTING, WALL_WORKING, WAITING, HUNTING }

var task: String = "none"
var state: State = State.SITTING
var carry_type: int = -1
var carry_amount: int = 0

var _world: DesertWorld
var _warehouse: WarehouseSystem
var _mine: IronMineSystem
var _stone_mine
var _base
var _index: int = 0
var _npc_name: String = ""
var _phrase: String = ""
var _seat_position: Vector3 = Vector3.ZERO
var _seat_yaw: float = 0.0
var _inside_position: Vector3 = Vector3.ZERO
var _inside_yaw: float = 0.0
var _assigned_task: String = "none"
var _work_left_hours: float = 0.0
var _rest_left_hours: float = 0.0
var _resting: bool = false
var _shift_done: bool = false

var _model: Node3D
var _anim: AnimationPlayer
var _tool_root: Node3D
var _axe_tool: Node3D
var _pick_tool: Node3D
var _backpack
var _stone_carry: Node3D
var _bubble: Label3D
var _bubble_timer: float = 0.0
var _ambient_talking: bool = false

var _route: Array = []
var _purpose: String = ""
var _pending_task: String = "none"
var _target_tree: Dictionary = {}
var _target_warehouse: int = -1
var _warehouse_slot: int = -1
var _mine_slot: int = -1
var _stone_slot: int = -1
var _animal_manager
var _cold_storage
var _hunt_target
var _hunt_attack_timer: float = 0.0
var _hunt_hit_pending: bool = false
var _hunt_stuck_timer: float = 0.0
var _hunt_last_position := Vector3.ZERO
var _waiting_retry_cold: bool = false
var _wall_system
var _wall_project: int = -1
var _wall_slot: int = -1
var _wall_target := Vector3.ZERO
var _wait_timer: float = 0.0
var _waiting_retry_store: bool = false
var _work_timer: float = 0.0
var _stand_timer: float = 0.0
var _sit_timer: float = 0.0
var _stuck_timer: float = 0.0
var _stuck_repath_count: int = 0
var _route_blocked_timer: float = 0.0
var _route_blocked_attempts: int = 0
var _body_shape: CollisionShape3D
var _last_position: Vector3 = Vector3.ZERO


func setup(world: DesertWorld, warehouse: WarehouseSystem, mine: IronMineSystem, stone_mine, base, index: int, model_path: String, seat: Vector3, seat_yaw: float, npc_name: String, phrase: String, inside_position: Vector3 = Vector3.ZERO, inside_yaw: float = 0.0) -> void:
	_world = world
	_warehouse = warehouse
	_mine = mine
	_stone_mine = stone_mine
	_base = base
	_index = index
	_seat_position = seat
	_seat_yaw = seat_yaw
	_inside_position = inside_position
	_inside_yaw = inside_yaw
	_npc_name = npc_name
	_phrase = phrase
	process_mode = Node.PROCESS_MODE_PAUSABLE
	collision_layer = 4
	collision_mask = 14
	global_position = seat
	rotation.y = seat_yaw
	_last_position = global_position

	var capsule := CapsuleShape3D.new()
	capsule.radius = NpcPathServiceScript.NPC_CAPSULE_RADIUS
	capsule.height = 1.7
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position.y = 0.85
	add_child(shape)
	_body_shape = shape

	var packed := load(model_path) as PackedScene
	if packed == null:
		push_error("VillagerNPC: model missing " + model_path)
		return
	_model = packed.instantiate() as Node3D
	_model.scale = Vector3.ONE * MODEL_SCALE
	add_child(_model)
	_anim = _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim != null:
		for clip in ["Man_Idle", "Man_Walk", "Man_Run", "Man_SwordSlash"]:
			if _anim.has_animation(clip):
				_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_build_tool()
	_build_backpack()
	_build_stone_carry()
	_build_bubble()
	_sit_now()


func get_npc_name() -> String:
	return _npc_name


func set_animal_manager(manager) -> void:
	_animal_manager = manager


func set_cold_storage(storage) -> void:
	_cold_storage = storage


func is_seated() -> bool:
	return state == State.SITTING


func is_inside() -> bool:
	return state == State.INSIDE


func get_status_text() -> String:
	match state:
		State.SITTING:
			if _resting:
				return "استراحت در پایگاه"
			return "نشسته کنار آتش"
		State.STANDING:
			return "در حال بلند شدن"
		State.CHOPPING:
			return "در حال قطع درخت"
		State.MINING:
			return "در حال استخراج آهن"
		State.SIT_DOWN:
			return "در حال نشستن"
		State.INSIDE:
			return "داخل خانه"
		State.STONE_CUTTING:
			return "در حال تراش سنگ"
		State.WALL_WORKING:
			return "در حال ساخت دیوار"
		State.HUNTING:
			return "در حال شکار"
		State.WAITING:
			return "در انتظار محل کار"
		State.WALKING:
			match _purpose:
				"tree":
					return "در حال رفتن به درخت"
				"stone":
					return "در حال رفتن به معدن سنگ"
				"hunt_approach":
					return "در حال رفتن برای شکار"
				"wall":
					return "در حال رفتن به محل دیوار"
				"warehouse":
					return "در حال بردن منابع به انبار"
				"cold_storage":
					return "در حال بردن گوشت به سردخانه"
				"mine":
					return "در حال رفتن به معدن"
				"return":
					return "در حال برگشت به آتش"
				"rest":
					return "در حال برگشت برای استراحت"
				"exit":
					return "در حال خروج از پایگاه"
				"inside":
					return "در حال رفتن داخل خانه"
				"exit_inside":
					return "در حال خروج از خانه"
				"return_inside":
					return "در حال برگشت به آتش"
	return "در حال کار"


func get_shift_text() -> String:
	if _resting and _rest_left_hours > 0.0:
		return "استراحت: %.1f ساعت مانده" % _rest_left_hours
	if (task == "wood" or task == "iron" or task == "stone" or task == "hunt") and _work_left_hours > 0.0:
		return "شیفت کاری: %.1f ساعت مانده" % _work_left_hours
	return "بدون شیفت فعال"


func get_task() -> String:
	return task


func get_save_data() -> Dictionary:
	return {
		"task": task,
		"carry_type": carry_type,
		"carry_amount": carry_amount,
		"inside": state == State.INSIDE,
		"assigned_task": _assigned_task,
		"work_left": _work_left_hours,
		"rest_left": _rest_left_hours,
		"resting": _resting,
	}


func apply_save_data(data: Dictionary) -> void:
	var saved_task := String(data.get("task", "none"))
	_assigned_task = String(data.get("assigned_task", saved_task))
	_work_left_hours = float(data.get("work_left", WORK_SHIFT_HOURS))
	_rest_left_hours = float(data.get("rest_left", 0.0))
	_resting = bool(data.get("resting", false))
	_shift_done = false
	if bool(data.get("inside", false)):
		_place_inside()
		return
	if _resting and _rest_left_hours > 0.0:
		_sit_now()
		return
	if saved_task == "wall":
		_sit_now()
		return
	if int(data.get("carry_amount", 0)) > 0 and int(data.get("carry_type", -1)) == 3:
		task = "hunt"
		_assigned_task = "hunt"
		carry_type = 3
		carry_amount = int(data.get("carry_amount", 0))
		_work_left_hours = clampf(float(data.get("work_left", WORK_SHIFT_HOURS)), 0.0, WORK_SHIFT_HOURS)
		if _backpack != null:
			_backpack.set_carry(3, carry_amount)
		if _cold_storage != null and _cold_storage.is_built():
			_go_cold_storage()
		else:
			carry_amount = 0
			carry_type = -1
			if _backpack != null:
				_backpack.set_carry(-1, 0)
			_sit_now()
		return
	if saved_task == "wood":
		if command_wood():
			_work_left_hours = clampf(float(data.get("work_left", WORK_SHIFT_HOURS)), 0.0, WORK_SHIFT_HOURS)
			_assigned_task = "wood"
		else:
			_sit_now()
	elif saved_task == "iron":
		if command_iron():
			_work_left_hours = clampf(float(data.get("work_left", WORK_SHIFT_HOURS)), 0.0, WORK_SHIFT_HOURS)
			_assigned_task = "iron"
		else:
			_sit_now()
	elif saved_task == "stone":
		if command_stone():
			_work_left_hours = clampf(float(data.get("work_left", WORK_SHIFT_HOURS)), 0.0, WORK_SHIFT_HOURS)
			_assigned_task = "stone"
		else:
			_sit_now()
	elif saved_task == "hunt":
		if command_hunt():
			_work_left_hours = clampf(float(data.get("work_left", WORK_SHIFT_HOURS)), 0.0, WORK_SHIFT_HOURS)
			_assigned_task = "hunt"
		else:
			_sit_now()


func can_accept_wall_task() -> bool:
	if task != "none" or carry_amount > 0:
		return false
	if state == State.INSIDE or state == State.WALL_WORKING:
		return false
	if state == State.CHOPPING or state == State.MINING or state == State.STONE_CUTTING:
		return false
	return true


func command_wall(system, project_index: int, slot: int, target: Vector3, face: Vector3) -> bool:
	if not can_accept_wall_task():
		return false
	_release_claims()
	task = "wall"
	_pending_task = "none"
	_assigned_task = "none"
	_work_left_hours = 0.0
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	carry_amount = 0
	_target_tree = {}
	_wall_system = system
	_wall_project = project_index
	_wall_slot = slot
	_wall_target = target
	_set_stone_carry(false)
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	_begin_stand("wall")
	return true


func is_wall_contributing(project_index: int) -> bool:
	return task == "wall" and state == State.WALL_WORKING and _wall_project == project_index


func stop_wall_task() -> void:
	if task != "wall":
		return
	task = "none"
	_wall_project = -1
	_wall_slot = -1
	_set_tool("")
	_play("Man_Standing")
	if state == State.WALL_WORKING or state == State.WALKING:
		_return_to_fire("کار دیوار تمام شد؛ برمی‌گردم.")


func command_wood() -> bool:
	if _warehouse == null or _warehouse.get_free_capacity(0) <= 0:
		say("انبار چوب پر است؛ نمی‌توانم چیزی ذخیره کنم.")
		return false
	if state == State.INSIDE and _base != null and _base.is_door_locked():
		say("درب خانه قفل است؛ نمی‌توانم بیرون بروم.")
		return false
	if task == "wood" and state != State.SITTING:
		say("همین حالا مشغول چوب هستم.")
		return true
	task = "wood"
	_pending_task = "wood"
	carry_type = 0
	carry_amount = 0
	_target_tree = {}
	_assigned_task = "wood"
	_work_left_hours = WORK_SHIFT_HOURS
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if state == State.INSIDE:
		_queue_inside_exit("wood")
	elif state == State.SITTING or state == State.SIT_DOWN:
		_begin_stand("wood")
	else:
		_seek_task()
	return true


func command_iron() -> bool:
	if _mine == null or _mine.state != IronMineSystem.State.BUILT:
		say("اول باید معدن آهن ساخته شود.")
		return false
	if _warehouse == null or _warehouse.get_free_capacity(1) <= 0:
		say("انبار آهن پر است.")
		return false
	if state == State.INSIDE and _base != null and _base.is_door_locked():
		say("درب خانه قفل است؛ نمی‌توانم بیرون بروم.")
		return false
	if task == "iron" and state != State.SITTING:
		say("همین حالا مشغول آهن هستم.")
		return true
	task = "iron"
	_pending_task = "iron"
	carry_type = 1
	carry_amount = 0
	_assigned_task = "iron"
	_work_left_hours = WORK_SHIFT_HOURS
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if state == State.INSIDE:
		_queue_inside_exit("iron")
	elif state == State.SITTING or state == State.SIT_DOWN:
		_begin_stand("iron")
	else:
		_seek_task()
	return true


func command_stone() -> bool:
	if _stone_mine == null or _stone_mine.state != StoneMineSystemScript.State.BUILT:
		say("اول باید معدن سنگ ساخته شود.")
		return false
	if _warehouse == null or _warehouse.get_free_capacity(2) <= 0:
		say("انبار سنگ پر است.")
		return false
	if state == State.INSIDE and _base != null and _base.is_door_locked():
		say("درب خانه قفل است؛ نمی‌توانم بیرون بروم.")
		return false
	if task == "stone" and state != State.SITTING:
		say("همین حالا مشغول سنگ هستم.")
		return true
	task = "stone"
	_pending_task = "stone"
	carry_type = 2
	carry_amount = 0
	_assigned_task = "stone"
	_work_left_hours = WORK_SHIFT_HOURS
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	_target_tree = {}
	_set_stone_carry(false)
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if state == State.INSIDE:
		_queue_inside_exit("stone")
	elif state == State.SITTING or state == State.SIT_DOWN:
		_begin_stand("stone")
	else:
		_seek_task()
	return true


func command_hunt() -> bool:
	if _animal_manager == null:
		say("حیوانی برای شکار پیدا نمی‌شود.")
		return false
	if _cold_storage == null or not _cold_storage.is_built():
		say("اول باید سردخانه ساخته شود.")
		return false
	if _cold_storage.get_free_capacity() <= 0:
		say("سردخانه پر است؛ نمی‌توانم گوشت بیاورم.")
		return false
	if state == State.INSIDE and _base != null and _base.is_door_locked():
		say("درب خانه قفل است؛ نمی‌توانم بیرون بروم.")
		return false
	if carry_amount > 0:
		say("اول باید بارم را در انبار بگذارم.")
		return false
	if state == State.WALL_WORKING:
		say("اول کار دیوار را تمام می‌کنم.")
		return false
	if task == "hunt" and state != State.SITTING:
		say("همین حالا مشغول شکار هستم.")
		return true
	task = "hunt"
	_pending_task = "hunt"
	carry_type = -1
	carry_amount = 0
	_target_tree = {}
	_assigned_task = "hunt"
	_work_left_hours = WORK_SHIFT_HOURS
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	_set_tool("")
	_set_stone_carry(false)
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if state == State.INSIDE:
		_queue_inside_exit("hunt")
	elif state == State.SITTING or state == State.SIT_DOWN:
		_begin_stand("hunt")
	else:
		_seek_hunt()
	return true


func command_return() -> void:
	task = "none"
	_pending_task = "none"
	carry_amount = 0
	_target_tree = {}
	_assigned_task = "none"
	_work_left_hours = 0.0
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	_set_stone_carry(false)
	if state == State.SITTING:
		say("همین‌جا نشسته‌ام.")
		return
	if state == State.INSIDE:
		_go_inside_to_fire("باشه، برمی‌گردم کنار آتش.")
		return
	_return_to_fire("باشه، برمی‌گردم کنار آتش.")


func command_inside(silent: bool = false) -> bool:
	if _base == null or not _base.built:
		return false
	if _base.is_door_locked():
		if not silent:
			say("درب خانه قفل است.")
		return false
	if state == State.INSIDE:
		return true
	if carry_amount > 0:
		if not silent:
			say("اول باید بارم را در انبار بگذارم.")
		return false
	task = "none"
	_pending_task = "none"
	_assigned_task = "none"
	_work_left_hours = 0.0
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	_target_tree = {}
	_release_claims()
	_set_stone_carry(false)
	if state == State.SITTING or state == State.SIT_DOWN:
		_begin_stand("inside", silent)
		return true
	_route = _base.get_npc_inside_route(_index, global_position)
	if _route.is_empty():
		return false
	_purpose = "inside"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if not silent:
		say("می‌روم داخل خانه.")
	return true


func say(text: String, duration: float = 4.5) -> void:
	if _bubble == null:
		return
	_bubble.text = text
	_bubble.visible = true
	_bubble_timer = duration


func set_talking(active: bool) -> void:
	_ambient_talking = active
	if _bubble == null:
		return
	if state != State.SITTING or _bubble_timer > 0.0:
		return
	_bubble.visible = active
	if active:
		_bubble.text = _phrase


func _physics_process(delta: float) -> void:
	var game_hours: float = _base.game_hours_for(delta) if _base != null else delta / 60.0
	if _resting and state == State.SITTING and _rest_left_hours > 0.0:
		_rest_left_hours = maxf(0.0, _rest_left_hours - game_hours)
		if _rest_left_hours <= 0.0:
			_finish_rest()
			return
	if (state == State.CHOPPING or state == State.MINING or state == State.STONE_CUTTING or state == State.HUNTING) and _work_left_hours > 0.0:
		_work_left_hours = maxf(0.0, _work_left_hours - game_hours)
		if _work_left_hours <= 0.0 and not _shift_done:
			_shift_done = true
			say("شیفت ۸ ساعته تمام شد؛ بعد از تخلیه استراحت می‌کنم.", 5.0)
	if _bubble_timer > 0.0:
		_bubble_timer -= delta
		if _bubble_timer <= 0.0 and _bubble != null:
			_bubble.visible = _ambient_talking and state == State.SITTING
			if _bubble.visible:
				_bubble.text = _phrase
	if state == State.HUNTING:
		_update_hunt(delta)
		return
	if state == State.WALKING:
		_move_along_route(delta)
		return
	if state == State.STANDING:
		velocity.x = 0.0
		velocity.z = 0.0
		_stand_timer -= delta
		if _stand_timer <= 0.0:
			_queue_exit_route(_pending_task)
		return
	if state == State.SIT_DOWN:
		velocity.x = 0.0
		velocity.z = 0.0
		_sit_timer -= delta
		if _sit_timer <= 0.0:
			_sit_now()
		return
	if state == State.WAITING:
		velocity.x = 0.0
		velocity.z = 0.0
		_wait_timer -= delta
		if _wait_timer <= 0.0:
			if _waiting_retry_cold:
				_waiting_retry_cold = false
				_go_cold_storage()
			elif _waiting_retry_store:
				_waiting_retry_store = false
				_go_store()
			else:
				_seek_task()
		return
	if state == State.WALL_WORKING:
		velocity.x = 0.0
		velocity.z = 0.0
		return
	if state == State.CHOPPING or state == State.MINING or state == State.STONE_CUTTING:
		velocity.x = 0.0
		velocity.z = 0.0
		_work_timer -= delta
		if _work_timer <= 0.0:
			if state == State.CHOPPING:
				_finish_chop()
			elif state == State.MINING:
				_finish_mine()
			else:
				_finish_stone()
		return
	# Sitting.
	velocity.x = 0.0
	velocity.z = 0.0


func _move_along_route(delta: float) -> void:
	if _route.is_empty():
		_on_route_finished()
		return
	# If a wall was finished (or repaired) across the cached route, hold and
	# re-plan before taking a step into it — never push against the wall first.
	if _base != null and _base.has_method("is_npc_route_clear"):
		if not bool(_base.is_npc_route_clear(global_position, _route)):
			velocity = Vector3.ZERO
			_route_blocked_timer -= delta
			if _route_blocked_timer <= 0.0:
				_route_blocked_timer = 0.35
				_route_blocked_attempts += 1
				if _route_blocked_attempts >= 10:
					_route_blocked_attempts = 0
					if _purpose in ["tree", "warehouse", "mine", "stone", "hunt_approach"]:
						_wait_for_free_slot("مسیر به مقصد بسته است؛ منتظر می‌مانم.", _purpose == "warehouse")
					return
				_repath_from_stuck(false)
			return
		_route_blocked_attempts = 0
	var target: Vector3 = _route[0]
	var flat := Vector2(target.x - global_position.x, target.z - global_position.z)
	# Tight intermediate tolerance: cutting corners with a large radius brings
	# villagers too close to wall edges. The final waypoint keeps the wide one.
	var arrive_dist := ARRIVE_DIST if _route.size() <= 1 else 0.5
	if flat.length() < arrive_dist:
		_route.pop_front()
		if _route.is_empty():
			_on_route_finished()
		return
	var running := false
	if not _route.is_empty():
		var final: Vector3 = _route[_route.size() - 1]
		running = _purpose == "hunt_approach" or Vector2(final.x - global_position.x, final.z - global_position.z).length() > 9.0
	if running:
		if _anim != null and _anim.current_animation != "Man_Run":
			_play("Man_Run")
	else:
		if _anim != null and _anim.current_animation == "Man_Run":
			_play("Man_Walk")
	var speed := RUN_SPEED if running else WALK_SPEED
	var dir := Vector3(flat.x, 0.0, flat.y).normalized()
	if _base != null:
		var adjusted: Vector3 = _base.get_npc_avoidance(_index, global_position, dir)
		if adjusted.length_squared() > 0.001:
			adjusted = adjusted.normalized()
			if adjusted.distance_to(dir) > 0.01:
				var probe: Vector3 = global_position + adjusted * maxf(0.7, speed * delta * 2.0)
				var avoidance_clear := true
				if _base.has_method("is_npc_route_clear"):
					avoidance_clear = bool(_base.is_npc_route_clear(global_position, [probe]))
				if avoidance_clear:
					dir = adjusted
	var step := minf(speed * delta, 0.6)
	var motion := Vector3(dir.x * step, 0.0, dir.z * step)
	var collision := move_and_collide(motion, false, 0.01, true)
	if collision != null:
		var slide: Vector3 = motion.slide(collision.get_normal())
		slide.y = 0.0
		move_and_collide(slide, false, 0.01, true)
	if _base != null:
		global_position.y = _base.get_npc_ground_y(global_position)
	elif _world != null:
		global_position.y = _world.height_at(global_position.x, global_position.z)
	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-10.0 * delta))
	velocity = Vector3.ZERO

	# Detect a real deadlock (wall corner, two walls or a crowd) and re-path.
	_stuck_timer += delta
	if _stuck_timer >= 1.5:
		_stuck_timer = 0.0
		if global_position.distance_to(_last_position) < 0.2:
			_stuck_repath_count += 1
			if _stuck_repath_count <= 2:
				if not _repath_from_stuck():
					_try_sidestep_free()
			else:
				_try_sidestep_free()
		else:
			_stuck_repath_count = 0
		_last_position = global_position


func _repath_from_stuck(announce: bool = true) -> bool:
	var target := Vector3.ZERO
	if _purpose == "wall":
		target = _wall_target
	elif not _route.is_empty():
		target = _route[_route.size() - 1]
	if target == Vector3.ZERO or _base == null:
		return false
	var route: Array = _base.get_route_outside(global_position, target)
	if route.is_empty():
		# No safe path right now (e.g. target enclosed by walls). Keep holding
		# instead of walking straight into the wall.
		return false
	_route = route
	_last_position = global_position
	_route_blocked_timer = 0.0
	if announce:
		say("راه بسته شد؛ مسیر دیگری انتخاب می‌کنم.", 3.0)
	return true


func _try_sidestep_free() -> void:
	if _base == null:
		return
	var target: Vector3 = _wall_target if _purpose == "wall" else (_route[_route.size() - 1] if not _route.is_empty() else Vector3.ZERO)
	var forward: Vector3 = target - global_position
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = Vector3(0.0, 0.0, 1.0)
	forward = forward.normalized()
	var side: Vector3 = Vector3(-forward.z, 0.0, forward.x)
	for radius in [0.8, 1.4, 2.1]:
		for sign_value in [1.0, -1.0]:
			var candidate: Vector3 = global_position + side * float(radius) * float(sign_value) - forward * 0.35
			candidate.y = _base.get_npc_ground_y(candidate)
			if _is_body_position_free(candidate):
				global_position = candidate
				_last_position = candidate
				_stuck_repath_count = 0
				_repath_from_stuck()
				return
	# No free nearby point: wait briefly and keep trying instead of giving up.
	_wait_for_free_slot("راه خیلی تنگ است؛ کمی صبر می‌کنم.", false)


func _is_body_position_free(candidate: Vector3) -> bool:
	if _body_shape == null:
		return true
	var params := PhysicsShapeQueryParameters3D.new()
	params.shape = _body_shape.shape
	params.transform = Transform3D(global_transform.basis, candidate + global_transform.basis * _body_shape.position)
	params.collision_mask = 14
	params.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(params, 1).is_empty()


func _on_route_finished() -> void:
	match _purpose:
		"exit":
			_seek_task()
		"exit_inside":
			_seek_task()
		"tree":
			_start_chop()
		"mine":
			_start_mine()
		"stone":
			_start_stone()
		"hunt_approach":
			state = State.HUNTING
			_purpose = "hunt"
		"wall":
			_begin_wall_work()
		"warehouse":
			_deposit()
		"cold_storage":
			_deposit_cold_storage()
		"return":
			_begin_sit_down()
		"return_inside":
			_begin_sit_down()
		"rest":
			_begin_sit_down()
		"inside":
			_enter_inside()
		_:
			_idle_after_task()


func _seek_task() -> void:
	if task == "wood":
		_seek_tree()
	elif task == "iron":
		_seek_mine()
	elif task == "stone":
		_seek_stone()
	elif task == "hunt":
		_seek_hunt()
	else:
		_idle_after_task()


func _release_claims() -> void:
	_release_hunt_claim()
	if _base != null:
		_base.release_npc_claims(_index)
	if _stone_slot >= 0 and _base != null:
		_base.set_npc_stone_slot_active(_stone_slot, false)
	_stone_slot = -1
	_mine_slot = -1
	_warehouse_slot = -1


func _seek_tree() -> void:
	if _warehouse == null or _warehouse.get_free_capacity(0) <= 0:
		_return_to_fire("انبار چوب پر شد؛ برمی‌گردم کنار آتش.")
		return
	_release_claims()
	var tree: Dictionary = {}
	if _base != null:
		var claim: Dictionary = _base.claim_npc_tree(_index, global_position)
		if not claim.is_empty():
			tree = claim["entry"]
	else:
		tree = _world.find_nearest_standing_tree(global_position, 120.0)
	if tree.is_empty():
		_wait_for_free_slot("درخت آزادی نیست؛ منتظر می‌مانم.")
		return
	_target_tree = tree
	var tp: Vector3 = tree["pos"]
	var away := Vector2(global_position.x - tp.x, global_position.z - tp.z)
	if away.length_squared() < 0.01:
		away = Vector2(1.0, 0.0)
	# Same facing-side stand point the task board scored with the wall-aware
	# path cost, so the chosen tree has a reachable cutting spot.
	away = away.normalized()
	var stand := Vector3(tp.x + away.x * 1.5, tp.y, tp.z + away.y * 1.5)
	stand.y = _world.height_at(stand.x, stand.z)
	_route = _base.get_route_outside(global_position, stand) if _base != null else [stand]
	if _route.is_empty():
		_wait_for_free_slot("راه این درخت بسته است؛ درخت دیگری انتخاب می‌کنم.", false)
		return
	_purpose = "tree"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say("می‌روم چوب قطع کنم.")


func _begin_wall_work() -> void:
	if task != "wall":
		return
	state = State.WALL_WORKING
	velocity = Vector3.ZERO
	_play("Man_SwordSlash")
	_set_tool("pick")
	if _wall_system != null:
		var face: Vector3 = _wall_system.get_project_face_point(_wall_project, _wall_slot) if _wall_system.has_method("get_project_face_point") else Vector3.ZERO
		if face != Vector3.ZERO:
			rotation.y = atan2(face.x - global_position.x, face.z - global_position.z)


func _start_chop() -> void:
	if _target_tree.is_empty() or String(_target_tree.get("state", "")) != "standing":
		_seek_tree()
		return
	var tp: Vector3 = _target_tree["pos"]
	rotation.y = atan2(tp.x - global_position.x, tp.z - global_position.z)
	state = State.CHOPPING
	_work_timer = CHOP_WORK_TIME
	_play("Man_SwordSlash")
	_set_tool("axe")
	say("در حال قطع درخت...", 6.0)


func _finish_chop() -> void:
	if not _target_tree.is_empty():
		var tp: Vector3 = _target_tree["pos"]
		_world.topple_tree(_target_tree, global_position)
		carry_type = 0
		carry_amount = randi_range(28, 42)
		_target_tree = {}
		_release_claims()
		if _backpack != null:
			_backpack.set_carry(carry_type, carry_amount)
		say("درخت افتاد؛ چوب را به انبار می‌برم.", 5.0)
		_set_tool("")
		_go_store()
	else:
		_idle_after_task()


func _seek_mine() -> void:
	if _mine == null or _mine.state != IronMineSystem.State.BUILT:
		_return_to_fire("معدن آهن آماده نیست؛ برمی‌گردم.")
		return
	if _warehouse == null or _warehouse.get_free_capacity(1) <= 0:
		_return_to_fire("انبار آهن پر شد؛ برمی‌گردم کنار آتش.")
		return
	_release_claims()
	var slot: int = _base.claim_npc_mine_slot(_index) if _base != null else 0
	if slot < 0:
		_wait_for_free_slot("بخش‌های معدن مشغول‌اند؛ منتظر می‌مانم.")
		return
	_mine_slot = slot
	var target: Vector3 = _base.get_npc_mine_work_position(slot) if _base != null else _mine.get_work_position(slot)
	target.y = _world.height_at(target.x, target.z)
	_route = _base.get_route_outside(global_position, target) if _base != null else [target]
	if _route.is_empty():
		_wait_for_free_slot("راه معدن آهن بسته است؛ دوباره تلاش می‌کنم.", false)
		return
	_purpose = "mine"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say("می‌روم آهن استخراج کنم.")


func _start_mine() -> void:
	if _mine == null or _mine.state != IronMineSystem.State.BUILT:
		_return_to_fire("معدن آماده نیست.")
		return
	var entrance: Vector3 = _mine.get_entrance_point()
	rotation.y = atan2(entrance.x - global_position.x, entrance.z - global_position.z)
	state = State.MINING
	_work_timer = MINE_WORK_TIME
	_play("Man_SwordSlash")
	_set_tool("pick")
	say("در حال استخراج آهن...", 6.0)


func _finish_mine() -> void:
	carry_type = 1
	carry_amount = 1
	_release_claims()
	if _backpack != null:
		_backpack.set_carry(carry_type, carry_amount)
	_set_tool("")
	say("یک آهن استخراج شد؛ به انبار می‌برم.", 5.0)
	_go_store()


func _seek_stone() -> void:
	if _stone_mine == null or _stone_mine.state != StoneMineSystemScript.State.BUILT:
		_return_to_fire("معدن سنگ آماده نیست؛ برمی‌گردم.")
		return
	if _warehouse == null or _warehouse.get_free_capacity(2) <= 0:
		_return_to_fire("انبار سنگ پر شد؛ برمی‌گردم کنار آتش.")
		return
	_release_claims()
	var slot: int = _base.claim_npc_stone_slot(_index) if _base != null else 0
	if slot < 0:
		_wait_for_free_slot("بخش‌های معدن سنگ مشغول‌اند؛ منتظر می‌مانم.")
		return
	_stone_slot = slot
	var target: Vector3 = _base.get_npc_stone_work_position(slot) if _base != null else _stone_mine.get_work_position(slot)
	target.y = _world.height_at(target.x, target.z)
	_route = _base.get_route_outside(global_position, target) if _base != null else [target]
	if _route.is_empty():
		_wait_for_free_slot("راه معدن سنگ بسته است؛ دوباره تلاش می‌کنم.", false)
		return
	_purpose = "stone"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	_set_stone_carry(false)
	say("می‌روم سنگ بتراشم.", 4.0)


func _start_stone() -> void:
	if _stone_mine == null or _stone_mine.state != StoneMineSystemScript.State.BUILT:
		_return_to_fire("معدن سنگ آماده نیست.")
		return
	var face: Vector3 = _base.get_npc_stone_facing(_stone_slot) if _base != null else _stone_mine.get_work_facing(_stone_slot)
	if face != Vector3.ZERO:
		rotation.y = atan2(face.x - global_position.x, face.z - global_position.z)
	state = State.STONE_CUTTING
	_work_timer = STONE_WORK_TIME
	_play("Man_SwordSlash")
	_set_tool("pick")
	if _base != null:
		_base.set_npc_stone_slot_active(_stone_slot, true)
	say("در حال تراش سنگ...", 5.0)


func _finish_stone() -> void:
	carry_type = 2
	carry_amount = 1
	_release_claims()
	_set_tool("")
	_set_stone_carry(true)
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	say("یک بلوک سنگ تراشیدم؛ به انبار می‌برم.", 5.0)
	_go_store()


func _seek_hunt() -> void:
	if _animal_manager == null:
		_return_to_fire("شکارچی نداریم؛ برمی‌گردم.")
		return
	if _shift_done or _work_left_hours <= 0.0:
		_go_rest("شیفت کاری تمام شد؛ می‌روم استراحت.")
		return
	_release_claims()
	var target = _animal_manager.claim_animal(_index, global_position)
	if target == null:
		_wait_for_free_slot("حیوانی برای شکار نیست؛ کمی صبر می‌کنم.", false)
		return
	_hunt_target = target
	var animal_pos: Vector3 = target.global_position
	_route = _base.get_route_outside(global_position, animal_pos) if _base != null else [animal_pos]
	if _route.is_empty():
		_release_hunt_claim()
		_wait_for_free_slot("راه شکار بسته است؛ کمی صبر می‌کنم.", false)
		return
	_purpose = "hunt_approach"
	state = State.WALKING
	_play("Man_Run")
	_set_tool("")
	_hunt_attack_timer = 0.55
	_hunt_hit_pending = false
	_hunt_stuck_timer = 0.0
	_hunt_last_position = global_position
	say("حیوانی برای شکار پیدا کردم.", 3.0)


func _update_hunt(delta: float) -> void:
	if _hunt_target == null or not is_instance_valid(_hunt_target) or not _hunt_target.is_alive():
		var meat := 0
		if _hunt_target != null and is_instance_valid(_hunt_target):
			meat = int(_hunt_target.get_meat())
		_release_hunt_claim()
		if meat > 0 and _cold_storage != null and _cold_storage.is_built():
			carry_type = 3
			carry_amount = meat
			if _backpack != null:
				_backpack.set_carry(3, meat)
			_go_cold_storage()
			return
		if _shift_done or _work_left_hours <= 0.0:
			_go_rest("شیفت شکار تمام شد؛ می‌روم استراحت.")
		elif task == "hunt":
			_wait_for_free_slot("شکار انجام شد؛ دنبال حیوان بعدی می‌روم.", false)
		else:
			_idle_after_task()
		return
	if _shift_done or _work_left_hours <= 0.0:
		_release_hunt_claim()
		_go_rest("شیفت شکار تمام شد؛ می‌روم استراحت.")
		return
	var animal_pos: Vector3 = _hunt_target.global_position
	var flat := Vector2(animal_pos.x - global_position.x, animal_pos.z - global_position.z)
	var distance := flat.length()
	if _hunt_hit_pending:
		velocity = Vector3.ZERO
		if flat.length_squared() > 0.01:
			var face_yaw := atan2(flat.x, flat.y)
			rotation.y = lerp_angle(rotation.y, face_yaw, 1.0 - exp(-14.0 * delta))
		_hunt_attack_timer -= delta
		if _hunt_attack_timer <= HUNT_ATTACK_INTERVAL - 0.2:
			_hunt_hit_pending = false
			if distance <= HUNT_ATTACK_RANGE + 2.5:
				_hunt_target.take_hit(HUNT_DAMAGE, global_position)
		return
	if distance <= HUNT_ATTACK_RANGE:
		velocity = Vector3.ZERO
		if flat.length_squared() > 0.01:
			var face_yaw := atan2(flat.x, flat.y)
			rotation.y = lerp_angle(rotation.y, face_yaw, 1.0 - exp(-14.0 * delta))
		if _hunt_attack_timer <= 0.0:
			_hunt_attack_timer = HUNT_ATTACK_INTERVAL
			_hunt_hit_pending = true
			_play("Man_SwordSlash", true)
			_set_tool("axe")
		else:
			_hunt_attack_timer -= delta
		return
	_hunt_attack_timer = 0.0
	_hunt_hit_pending = false
	# Direct chase must not tunnel through a built wall: when the line to the
	# animal is blocked, fall back to a planned route around the wall.
	if _base != null and _base.has_method("is_npc_route_clear"):
		if not bool(_base.is_npc_route_clear(global_position, [animal_pos])):
			var detour_route: Array = _base.get_route_outside(global_position, animal_pos)
			if not detour_route.is_empty():
				_route = detour_route
				_purpose = "hunt_approach"
				state = State.WALKING
				_play("Man_Run", true)
				_hunt_last_position = global_position
			return
	var dir := Vector3(flat.x, 0.0, flat.y).normalized()
	var step := minf(RUN_SPEED * delta, 0.6)
	var motion := Vector3(dir.x * step, 0.0, dir.z * step)
	var collision := move_and_collide(motion, false, 0.01, true)
	if collision != null:
		var slide: Vector3 = motion.slide(collision.get_normal())
		slide.y = 0.0
		move_and_collide(slide, false, 0.01, true)
	if _base != null:
		global_position.y = _base.get_npc_ground_y(global_position)
	elif _world != null:
		global_position.y = _world.height_at(global_position.x, global_position.z)
	var target_yaw := atan2(dir.x, dir.z)
	rotation.y = lerp_angle(rotation.y, target_yaw, 1.0 - exp(-10.0 * delta))
	_play("Man_Run")
	_set_tool("")
	_hunt_stuck_timer += delta
	if _hunt_stuck_timer >= 1.5:
		_hunt_stuck_timer = 0.0
		if global_position.distance_to(_hunt_last_position) < 0.22:
			var route: Array = _base.get_route_outside(global_position, animal_pos) if _base != null else [animal_pos]
			if not route.is_empty():
				_route = route
				_purpose = "hunt_approach"
				state = State.WALKING
				_play("Man_Run", true)
				_hunt_last_position = global_position
				return
		_hunt_last_position = global_position


func _release_hunt_claim() -> void:
	if _hunt_target != null and is_instance_valid(_hunt_target) and _animal_manager != null:
		_animal_manager.release_animal(_hunt_target, _index)
	_hunt_target = null
	_hunt_hit_pending = false


func _go_cold_storage() -> void:
	if carry_amount <= 0:
		_idle_after_task()
		return
	if _cold_storage == null or not _cold_storage.is_built():
		_return_to_fire("سردخانه آماده نیست؛ برمی‌گردم.")
		return
	var target: Vector3 = _cold_storage.get_deposit_position(_index)
	_route = _base.get_route_outside(global_position, target) if _base != null else [target]
	if _route.is_empty():
		_wait_for_free_slot("راه سردخانه بسته است؛ کمی صبر می‌کنم.", false)
		_waiting_retry_cold = true
		return
	_purpose = "cold_storage"
	state = State.WALKING
	_play("Man_Run")
	_set_tool("")
	say("گوشت را به سردخانه می‌برم.", 4.0)


func _deposit_cold_storage() -> void:
	if _cold_storage == null or not _cold_storage.is_built():
		_wait_for_free_slot("سردخانه آماده نیست؛ کمی صبر می‌کنم.", false)
		return
	var accepted := int(_cold_storage.deposit_meat(carry_amount))
	carry_amount -= accepted
	if _backpack != null:
		_backpack.set_carry(3, carry_amount)
	if carry_amount > 0:
		_wait_for_free_slot("سردخانه پر است؛ کمی صبر می‌کنم.", false)
		_waiting_retry_cold = true
		return
	carry_type = -1
	_set_tool("")
	say("گوشت در سردخانه گذاشته شد.", 4.0)
	if _shift_done or _work_left_hours <= 0.0:
		_go_rest("شیفت شکار تمام شد؛ می‌روم استراحت.")
		return
	if task == "hunt":
		if _cold_storage == null or _cold_storage.get_free_capacity() <= 0:
			_return_to_fire("سردخانه پر شد؛ برمی‌گردم کنار آتش.")
		else:
			_seek_hunt()
	else:
		_idle_after_task()


func _wait_for_free_slot(reason: String, retry_store: bool = false) -> void:
	if state != State.WAITING:
		say(reason, 4.0)
	state = State.WAITING
	velocity = Vector3.ZERO
	_wait_timer = 1.4
	_waiting_retry_store = retry_store
	_waiting_retry_cold = false
	_route_blocked_attempts = 0
	_route_blocked_timer = 0.0
	_play("Man_Idle")
	_set_tool("")


func _go_store() -> void:
	if carry_amount <= 0:
		_idle_after_task()
		return
	_release_claims()
	var claim: Dictionary = _base.claim_npc_warehouse(_index, carry_type, global_position) if _base != null else {}
	if claim.is_empty():
		_wait_for_free_slot("سمت تحویل انبار آزاد نیست؛ منتظر می‌مانم.", true)
		return
	_target_warehouse = int(claim["index"])
	_warehouse_slot = int(claim["slot"])
	var target: Vector3 = _base.get_npc_warehouse_deposit_position(_target_warehouse, _warehouse_slot)
	target.y = _world.height_at(target.x, target.z)
	_route = _base.get_route_outside(global_position, target) if _base != null else [target]
	if _route.is_empty():
		_wait_for_free_slot("راه انبار بسته است؛ کمی صبر می‌کنم.", true)
		return
	_purpose = "warehouse"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say("منابع را به انبار می‌برم.")


func _deposit() -> void:
	if _warehouse == null:
		_return_to_fire("انباری وجود ندارد.")
		return
	var index := _target_warehouse
	if index < 0 or index >= _warehouse.get_count() or _warehouse.get_free_capacity_in(index, carry_type) <= 0:
		_release_claims()
		_go_store()
		return
	var accepted := _warehouse.deposit_resource(index, carry_type, carry_amount)
	carry_amount -= accepted
	if _backpack != null:
		_backpack.set_carry(carry_type, carry_amount)
	if carry_amount > 0:
		_release_claims()
		_go_store()
		return
	_release_claims()
	_set_stone_carry(false)
	say("منابع در انبار گذاشته شد.", 4.0)
	if _shift_done:
		_go_rest("شیفت کاری تمام شد؛ می‌روم استراحت.")
		return
	if task == "wood":
		if _warehouse.get_free_capacity(0) <= 0:
			_return_to_fire("انبار چوب پر شد؛ برمی‌گردم کنار آتش.")
		else:
			_seek_tree()
	elif task == "iron":
		if _mine == null or _mine.state != IronMineSystem.State.BUILT:
			_return_to_fire("معدن آماده نیست.")
		elif _warehouse.get_free_capacity(1) <= 0:
			_return_to_fire("انبار آهن پر شد؛ برمی‌گردم کنار آتش.")
		else:
			_seek_mine()
	elif task == "stone":
		if _stone_mine == null or _stone_mine.state != StoneMineSystemScript.State.BUILT:
			_return_to_fire("معدن سنگ آماده نیست.")
		elif _warehouse.get_free_capacity(2) <= 0:
			_return_to_fire("انبار سنگ پر شد؛ برمی‌گردم کنار آتش.")
		else:
			_seek_stone()
	else:
		_idle_after_task()


func _begin_stand(next_task: String, silent: bool = false) -> void:
	_pending_task = next_task
	state = State.STANDING
	_stand_timer = 0.85
	_play("Man_Standing")
	_set_tool("")
	if not silent:
		say("باشه، می‌روم.", 3.0)


func _queue_exit_route(next_task: String) -> void:
	_pending_task = next_task
	if _base == null:
		_seek_task()
		return
	if next_task == "wall":
		_route = _base.get_route_outside(global_position, _wall_target)
		_purpose = "wall"
		if _route.is_empty():
			_route = [_wall_target]
		state = State.WALKING
		_play("Man_Walk")
		_set_tool("")
		return
	if next_task == "inside":
		_route = _base.get_npc_inside_route(_index, global_position)
		_purpose = "inside"
		if _route.is_empty():
			_seek_task()
			return
		state = State.WALKING
		_play("Man_Walk")
		_set_tool("")
		return
	_route = _trim_route_to_clear(_base.get_npc_exit_route(_index))
	if _route.is_empty():
		_seek_task()
		return
	_purpose = "exit"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")


## Keeps the longest wall-clear prefix of a base-local route. If player walls
## cross the ramp or patio edge, the NPC still walks to the last reachable
## waypoint (e.g. the patio front) and the state machine seeks a fresh wall-safe
## route from there instead of freezing at the seat.
func _trim_route_to_clear(route: Array) -> Array:
	if route.is_empty() or _base == null or not _base.has_method("is_npc_route_clear"):
		return route
	var out: Array = []
	var cursor := global_position
	for point in route:
		var p: Vector3 = point
		if bool(_base.is_npc_route_clear(cursor, [p])):
			out.append(p)
			cursor = p
		else:
			break
	return out


func _return_to_fire(reason: String) -> void:
	task = "none"
	_pending_task = "none"
	carry_amount = 0
	_target_tree = {}
	_release_claims()
	_set_stone_carry(false)
	_assigned_task = "none"
	_work_left_hours = 0.0
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	_wait_timer = 0.0
	_waiting_retry_store = false
	_waiting_retry_cold = false
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if _base == null:
		_begin_sit_down()
		return
	var back: Array = _base.get_npc_return_route(_index)
	if back.is_empty():
		_begin_sit_down()
		return
	var approach: Array = _base.get_route_outside(global_position, back[0])
	_route = approach
	for i in range(1, back.size()):
		_route.append(back[i])
	# A wall may cut the regular ramp/patio approach; in that case walk to the
	# seat itself via a direct wall-safe path (patio edges are walkable).
	if not _base.is_npc_route_clear(global_position, _route):
		var seat_target: Vector3 = back[back.size() - 1]
		var seat_route: Array = _base.get_route_outside(global_position, seat_target)
		if not seat_route.is_empty():
			if seat_route[seat_route.size() - 1].distance_to(seat_target) > 0.2:
				seat_route.append(seat_target)
			_route = seat_route
	_purpose = "return"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say(reason, 5.0)


func _go_rest(reason: String) -> void:
	task = "none"
	_pending_task = "none"
	carry_amount = 0
	_target_tree = {}
	_release_claims()
	_set_stone_carry(false)
	_resting = true
	_rest_left_hours = REST_HOURS
	_work_left_hours = 0.0
	_shift_done = false
	if _backpack != null:
		_backpack.set_carry(-1, 0)
	if _base == null:
		_sit_now()
		return
	var back: Array = _base.get_npc_return_route(_index)
	if back.is_empty():
		_sit_now()
		return
	var approach: Array = _base.get_route_outside(global_position, back[0])
	_route = approach
	for i in range(1, back.size()):
		_route.append(back[i])
	if not _base.is_npc_route_clear(global_position, _route):
		var seat_target: Vector3 = back[back.size() - 1]
		var seat_route: Array = _base.get_route_outside(global_position, seat_target)
		if not seat_route.is_empty():
			if seat_route[seat_route.size() - 1].distance_to(seat_target) > 0.2:
				seat_route.append(seat_target)
			_route = seat_route
	_purpose = "rest"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say(reason, 5.0)


func _finish_rest() -> void:
	_resting = false
	_rest_left_hours = 0.0
	if _assigned_task == "wood" and _warehouse != null and _warehouse.get_free_capacity(0) > 0:
		command_wood()
		return
	if _assigned_task == "iron" and _warehouse != null and _warehouse.get_free_capacity(1) > 0 and _mine != null and _mine.state == IronMineSystem.State.BUILT:
		command_iron()
		return
	if _assigned_task == "stone" and _warehouse != null and _warehouse.get_free_capacity(2) > 0 and _stone_mine != null and _stone_mine.state == StoneMineSystemScript.State.BUILT:
		command_stone()
		return
	if _assigned_task == "hunt" and _animal_manager != null:
		command_hunt()
		return
	_assigned_task = "none"
	say("استراحت تمام شد؛ آماده‌ی فرمان جدید هستم.", 4.0)


func _queue_inside_exit(next_task: String) -> void:
	_pending_task = next_task
	if _base == null:
		_seek_task()
		return
	_route = _trim_route_to_clear(_base.get_npc_inside_exit_route(_index))
	if _route.is_empty():
		_seek_task()
		return
	_purpose = "exit_inside"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")


func _go_inside_to_fire(reason: String) -> void:
	_release_claims()
	_set_stone_carry(false)
	if _base == null:
		_begin_sit_down()
		return
	_route = _base.get_npc_inside_to_fire_route(_index)
	if _route.is_empty():
		_begin_sit_down()
		return
	_purpose = "return_inside"
	state = State.WALKING
	_play("Man_Walk")
	_set_tool("")
	say(reason, 4.0)


func _enter_inside() -> void:
	_place_inside()
	say("رسیدم داخل خانه.", 3.0)


func _place_inside() -> void:
	task = "none"
	_pending_task = "none"
	_target_tree = {}
	_release_claims()
	_set_stone_carry(false)
	state = State.INSIDE
	global_position = _inside_position
	rotation.y = _inside_yaw
	_play("Man_Idle", true)
	_set_tool("")
	if _backpack != null:
		_backpack.set_carry(-1, 0)


func _begin_sit_down() -> void:
	state = State.SIT_DOWN
	_sit_timer = 2.0
	global_position = _seat_position
	rotation.y = _seat_yaw
	_play("Man_Sitting", true)
	if _anim != null:
		_anim.seek(0.0, true)
	_set_tool("")


func _sit_now() -> void:
	state = State.SITTING
	global_position = _seat_position
	rotation.y = _seat_yaw
	_play("Man_Sitting")
	if _anim != null:
		_anim.seek(2.0, true)
		_anim.pause()
	_set_tool("")
	if _backpack != null:
		_backpack.set_carry(-1, 0)


func _idle_after_task() -> void:
	task = "none"
	_pending_task = "none"
	_release_claims()
	_set_stone_carry(false)
	_assigned_task = "none"
	_work_left_hours = 0.0
	_rest_left_hours = 0.0
	_resting = false
	_shift_done = false
	if _base != null:
		_return_to_fire("کار تمام شد؛ برمی‌گردم کنار آتش.")
	else:
		_sit_now()


func _play(anim_name: String, force_restart: bool = false) -> void:
	if _anim == null or not _anim.has_animation(anim_name):
		return
	if force_restart or _anim.assigned_animation != anim_name:
		_anim.play(anim_name, 0.18)
	if anim_name != "Man_Sitting" and _anim.is_playing() == false:
		_anim.play(anim_name, 0.18)


func _set_tool(which: String) -> void:
	if _axe_tool != null:
		_axe_tool.visible = which == "axe"
	if _pick_tool != null:
		_pick_tool.visible = which == "pick"


func _build_tool() -> void:
	var skel := _find_skeleton(_model)
	if skel == null:
		return
	var hand := skel.find_bone("Palm.R")
	if hand < 0:
		hand = skel.find_bone("MiddleHand.R")
	if hand < 0:
		return
	var attach := BoneAttachment3D.new()
	attach.bone_name = skel.get_bone_name(hand)
	skel.add_child(attach)
	_tool_root = Node3D.new()
	_tool_root.name = "NPCTool"
	_tool_root.scale = Vector3.ONE * 2.2
	_tool_root.rotation = Vector3(0.0, 0.0, PI * 0.5)
	attach.add_child(_tool_root)
	_axe_tool = _make_tool(true)
	_pick_tool = _make_tool(false)
	_tool_root.add_child(_axe_tool)
	_tool_root.add_child(_pick_tool)
	_axe_tool.visible = false
	_pick_tool.visible = false


func _make_tool(axe: bool) -> Node3D:
	var root := Node3D.new()
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color.html("#6b4a2b")
	wood.roughness = 0.9
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color.html("#8c9196")
	metal.metallic = 0.65
	metal.roughness = 0.4
	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.035
	shaft.bottom_radius = 0.04
	shaft.height = 1.15
	var shaft_mi := MeshInstance3D.new()
	shaft_mi.mesh = shaft
	shaft_mi.material_override = wood
	shaft_mi.position = Vector3(0.0, 0.5, 0.0)
	shaft_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(shaft_mi)
	var head := BoxMesh.new()
	head.size = Vector3(0.42, 0.14, 0.055) if not axe else Vector3(0.30, 0.18, 0.05)
	var head_mi := MeshInstance3D.new()
	head_mi.mesh = head
	head_mi.material_override = metal
	head_mi.position = Vector3(0.0, 1.08, 0.0)
	head_mi.rotation.z = PI * 0.5 if axe else 0.0
	head_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(head_mi)
	if not axe:
		var spike := BoxMesh.new()
		spike.size = Vector3(0.06, 0.30, 0.06)
		var spike_mi := MeshInstance3D.new()
		spike_mi.mesh = spike
		spike_mi.material_override = metal
		spike_mi.position = Vector3(0.0, 1.08, 0.0)
		root.add_child(spike_mi)
	return root


func _build_backpack() -> void:
	_backpack = NpcBackpackScript.new()
	_backpack.name = "VillagerBackpack"
	_backpack.position = Vector3(0.0, 3.30, -0.75)
	_model.add_child(_backpack)
	_backpack.set_carry(-1, 0)


func _build_stone_carry() -> void:
	_stone_carry = Node3D.new()
	_stone_carry.name = "StoneCarry"
	_stone_carry.position = Vector3(0.78, 3.45, 0.05)
	_stone_carry.rotation = Vector3(0.0, 0.2, -0.14)
	_model.add_child(_stone_carry)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html("#9f9079")
	mat.roughness = 0.96
	var block := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.28, 0.72, 0.82)
	block.mesh = mesh
	block.material_override = mat
	block.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_stone_carry.add_child(block)
	var strap := MeshInstance3D.new()
	var strap_mesh := CylinderMesh.new()
	strap_mesh.top_radius = 0.035
	strap_mesh.bottom_radius = 0.035
	strap_mesh.height = 1.25
	strap_mesh.radial_segments = 8
	strap.mesh = strap_mesh
	var strap_mat := StandardMaterial3D.new()
	strap_mat.albedo_color = Color.html("#5a4a35")
	strap_mat.roughness = 0.98
	strap.material_override = strap_mat
	strap.position = Vector3(0.0, 0.05, 0.0)
	strap.rotation.z = 0.55
	_stone_carry.add_child(strap)
	_stone_carry.visible = false


func _set_stone_carry(value: bool) -> void:
	if _stone_carry != null:
		_stone_carry.visible = value


func _build_bubble() -> void:
	_bubble = Label3D.new()
	_bubble.font = load("res://fonts/Vazirmatn-Bold.ttf") as Font
	_bubble.font_size = 44
	_bubble.pixel_size = 0.0048
	_bubble.modulate = Color.html("#fff0cd")
	_bubble.outline_modulate = Color.html("#21170e")
	_bubble.outline_size = 10
	_bubble.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_bubble.no_depth_test = false
	_bubble.position = Vector3(0.0, 2.0, 0.06)
	_bubble.visible = false
	add_child(_bubble)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null
