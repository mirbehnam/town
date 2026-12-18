class_name RemoteSoldier
extends CharacterBody3D
## Visual/physical replica of the other player's soldier in co-op.
## Driven purely by replicated transforms from NetSync (no local input/AI).

const MOUNTED_FOOT := 0
const MOUNTED_GUN := 1
const MOUNTED_HELI := 2
const MOUNTED_TANK := 3
const FOLLOW_SPEED := 14.0

var mounted_kind: int = MOUNTED_FOOT
var remote_peer_id: int = 0

var _rig: SoldierRig
var _target_position: Vector3 = Vector3.ZERO
var _target_rig_yaw: float = 0.0
var _target_speed: float = 0.0
var _has_target: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	collision_layer = 4 # NPC layer, same as villagers
	collision_mask = 14
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	floor_snap_length = 0.0
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = 1.72
	var shape := CollisionShape3D.new()
	shape.shape = capsule
	shape.position = Vector3(0.0, 0.86, 0.0)
	add_child(shape)
	_rig = SoldierRig.new()
	_rig.name = "SoldierRig"
	add_child(_rig)


func get_rig() -> SoldierRig:
	return _rig


func set_replicated_state(pos: Vector3, rig_yaw: float, locomotion_speed: float, kind: int) -> void:
	_target_position = pos
	_target_rig_yaw = rig_yaw
	_target_speed = locomotion_speed
	mounted_kind = kind
	if not _has_target:
		_has_target = true
		global_position = pos
		if _rig != null:
			_rig.rotation.y = rig_yaw
	_apply_visibility()


func _apply_visibility() -> void:
	if _rig != null:
		_rig.show_model(mounted_kind == MOUNTED_FOOT)


func _physics_process(delta: float) -> void:
	if not _has_target:
		return
	if mounted_kind != MOUNTED_FOOT:
		global_position = _target_position
		velocity = Vector3.ZERO
		return
	var to_target := _target_position - global_position
	var wanted := to_target / maxf(delta, 0.001)
	if wanted.length() > FOLLOW_SPEED:
		wanted = wanted.normalized() * FOLLOW_SPEED
	velocity = wanted
	move_and_slide()
	if _rig != null:
		_rig.rotation.y = lerp_angle(_rig.rotation.y, _target_rig_yaw, 1.0 - exp(-12.0 * delta))
		_rig.set_locomotion(_target_speed)
