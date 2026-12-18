class_name SoldierRig
extends Node3D
## Wraps the armored body, the human head and the Blender action clips, with simple locomotion crossfades.

const SCENE_PATH := "res://models/Soldier_human.glb"
const ACTIONS_PATH := "res://models/soldier_actions.glb"
const HEAD_PATH := "res://models/human_head.glb"
const CAMO_PATH := "res://models/soldier_camo.png"
const FaceRigScript := preload("res://scripts/face_rig.gd")
const HEAD_OFFSET := Vector3(0.0, -0.025, 0.0)
const LOOPING := ["Idle", "Walk", "Run", "GunnerSit", "GunnerMove", "GunnerFire"]
const LOWER_BODY_BONES := [
	"mixamorig_Hips",
	"mixamorig_LeftUpLeg", "mixamorig_LeftLeg", "mixamorig_LeftFoot", "mixamorig_LeftToeBase",
	"mixamorig_RightUpLeg", "mixamorig_RightLeg", "mixamorig_RightFoot", "mixamorig_RightToeBase",
]

var _model: Node3D
var _player: AnimationPlayer
var _current: String = ""
var _last_action: String = ""
var _action_speed: float = 1.0
var _axe: Node3D
var _hammer: Node3D
var _tool_pivot: Node3D
var _backpack: SoldierBackpack
var _human_head: Node3D
var _face: Node3D
var _head_skeleton: Skeleton3D
var _head_bone: int = -1
var _head_rest_origin: Vector3 = Vector3.ZERO
var _head_rest_basis: Basis = Basis.IDENTITY
var _head_rest_captured: bool = false


func _ready() -> void:
	var packed := load(SCENE_PATH) as PackedScene
	_model = packed.instantiate()
	# Soldier.glb faces -Z; player and ZPU-4 controllers use +Z as forward.
	_model.rotation.y = PI
	add_child(_model)
	_player = _model.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if _player == null:
		push_error("SoldierRig: AnimationPlayer missing")
		return

	var actions_scene := (load(ACTIONS_PATH) as PackedScene).instantiate()
	var actions_player := actions_scene.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if actions_player != null:
		var library := _player.get_animation_library("")
		if library == null:
			library = AnimationLibrary.new()
			_player.add_animation_library("", library)
		for anim_name in actions_player.get_animation_list():
			if _player.has_animation(anim_name):
				continue
			var anim := actions_player.get_animation(anim_name).duplicate()
			library.add_animation(anim_name, anim)
	actions_scene.free()

	for anim_name in _player.get_animation_list():
		if anim_name in LOOPING:
			_player.get_animation(anim_name).loop_mode = Animation.LOOP_LINEAR

	_attach_tools()
	_setup_body_material()
	_setup_backpack()
	_setup_human_head()
	_apply_shadow_flags(_model)
	_player.play("Idle", 0.0)
	_current = "Idle"


func _attach_tools() -> void:
	var skel := _find_skeleton(_model)
	if skel == null:
		return
	var right_bone := ""
	for i in skel.get_bone_count():
		var bn := skel.get_bone_name(i)
		if bn.ends_with("RightHand"):
			right_bone = bn
			break
	if right_bone == "":
		return

	var attach := BoneAttachment3D.new()
	attach.bone_name = right_bone
	skel.add_child(attach)

	_tool_pivot = Node3D.new()
	_tool_pivot.rotation_order = EULER_ORDER_XYZ
	_tool_pivot.scale = Vector3.ONE * 100.0
	_tool_pivot.position = Vector3(0.0, 7.5, 0.0)
	_tool_pivot.rotation = Vector3(-PI * 0.5, 0.0, PI)
	attach.add_child(_tool_pivot)

	var axe_packed := load("res://models/axe.glb") as PackedScene
	if axe_packed != null:
		_axe = axe_packed.instantiate()
		_axe.visible = false
		_tool_pivot.add_child(_axe)

	var hammer_packed := load("res://models/hammer.glb") as PackedScene
	if hammer_packed != null:
		_hammer = hammer_packed.instantiate()
		_hammer.visible = false
		_tool_pivot.add_child(_hammer)


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node as Skeleton3D
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found != null:
			return found
	return null


func _setup_body_material() -> void:
	var camo_texture := load(CAMO_PATH) as Texture2D
	if camo_texture == null:
		return
	for mi in _model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mi as MeshInstance3D
		if mesh_instance.name == "vanguard_visor":
			continue
		var mat := mesh_instance.get_active_material(0)
		if not mat is BaseMaterial3D:
			continue
		var military := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
		military.albedo_texture = camo_texture
		military.albedo_color = Color.WHITE
		military.metallic = 0.04
		military.roughness = 0.82
		mesh_instance.material_override = military
		break


func _setup_human_head() -> void:
	var visor := _model.find_child("vanguard_visor", true, false)
	if visor is MeshInstance3D:
		(visor as MeshInstance3D).visible = false
	var skel := _find_skeleton(_model)
	if skel == null:
		return
	var bone := skel.find_bone("mixamorig_Head")
	if bone < 0:
		return
	var packed := load(HEAD_PATH) as PackedScene
	if packed == null:
		push_error("SoldierRig: human head missing")
		return
	_head_skeleton = skel
	_head_bone = bone
	_human_head = Node3D.new()
	_human_head.name = "HumanHead"
	add_child(_human_head)
	var head_model := packed.instantiate()
	_human_head.add_child(head_model)
	for mi in head_model.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := mi as MeshInstance3D
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mesh_instance.extra_cull_margin = 4.0
		var mat := mesh_instance.get_active_material(0)
		if mat is BaseMaterial3D:
			var clean := (mat as BaseMaterial3D).duplicate() as BaseMaterial3D
			clean.cull_mode = BaseMaterial3D.CULL_BACK
			mesh_instance.material_override = clean
	# Procedural eyes, eyelids, saccades and blinking on the scanned head.
	_face = FaceRigScript.new()
	_face.name = "FaceRig"
	_human_head.add_child(_face)
	_face.setup(head_model)


func get_face():
	return _face


func _process(_delta: float) -> void:
	if _human_head == null or _head_skeleton == null or _head_bone < 0:
		return
	var world_pose := _head_skeleton.global_transform * _head_skeleton.get_bone_global_pose(_head_bone)
	var local_pose := global_transform.affine_inverse() * world_pose
	if not _head_rest_captured:
		_head_rest_origin = local_pose.origin
		_head_rest_basis = local_pose.basis.orthonormalized()
		_head_rest_captured = true
		_human_head.position = _head_rest_origin + HEAD_OFFSET
		return
	_human_head.position = local_pose.origin + HEAD_OFFSET
	var delta := local_pose.basis.orthonormalized() * _head_rest_basis.inverse()
	var head_basis := Basis(delta.get_rotation_quaternion())
	if _face != null:
		var off: Vector3 = _face.get_head_offset()
		# Positive gaze pitch means looking up; Godot +X rotation pitches down.
		head_basis = head_basis * Basis.from_euler(Vector3(-off.x, off.y, off.z))
	_human_head.basis = head_basis


func _setup_backpack() -> void:
	var skel := _find_skeleton(_model)
	if skel == null:
		return
	var bone_name := ""
	for wanted in ["mixamorig_Spine2", "mixamorig_Spine1", "mixamorig_Spine", "mixamorig_Hips"]:
		if skel.find_bone(wanted) >= 0:
			bone_name = wanted
			break
	if bone_name == "":
		return
	_backpack = SoldierBackpack.new()
	_backpack.name = "Backpack"
	add_child(_backpack)
	_backpack.setup(self, skel, bone_name)


func set_backpack_load(fill: float) -> void:
	if _backpack != null:
		_backpack.set_load(fill)


func set_tool(tool_name: String) -> void:
	if _axe != null:
		_axe.visible = tool_name == "axe"
	if _hammer != null:
		_hammer.visible = tool_name == "hammer"


func get_tool_tip_position() -> Vector3:
	if _tool_pivot != null:
		return _tool_pivot.to_global(Vector3(0.0, 0.38, 0.0))
	return global_position + Vector3(0.0, 1.2, 0.0)


func play_scrubbed(anim_name: String, normalized_phase: float) -> void:
	if _player == null or not _player.has_animation(anim_name):
		return
	var anim := _player.get_animation(anim_name)
	var dur := maxf(0.01, anim.length)
	if _current != anim_name:
		_current = anim_name
		_player.play(anim_name, 0.0)
		_player.pause()
	_player.speed_scale = 1.0
	var p := fposmod(normalized_phase, 1.0)
	_player.seek(p * dur, true)
	# The imported chop/repair clips have unstable hip/leg keys. Keep the
	# lower body planted while the torso and arms perform the action.
	if anim_name == "Chop" or anim_name == "Repair":
		_stabilize_lower_body()


func _stabilize_lower_body() -> void:
	var skel := _find_skeleton(_model)
	if skel == null:
		return
	for bone_name in LOWER_BODY_BONES:
		var bone := skel.find_bone(bone_name)
		if bone < 0:
			continue
		var rest := skel.get_bone_rest(bone)
		skel.set_bone_pose_position(bone, rest.origin)
		skel.set_bone_pose_rotation(bone, rest.basis.get_rotation_quaternion())
		skel.set_bone_pose_scale(bone, rest.basis.get_scale())


func set_locomotion(speed: float) -> void:
	if _player == null:
		return
	var wanted := "Idle"
	if speed > 3.4:
		wanted = "Run"
	elif speed > 0.25:
		wanted = "Walk"

	if wanted != _current:
		_current = wanted
		_player.play(wanted, 0.22)

	if wanted == "Run":
		_player.speed_scale = clampf(speed / 5.0, 1.0, 1.5)
	elif wanted == "Walk":
		_player.speed_scale = clampf(speed / 2.4, 0.8, 1.4)
	else:
		_player.speed_scale = 1.0


func play_loop(anim_name: String, speed_scale: float = 1.0) -> void:
	if _player == null or not _player.has_animation(anim_name):
		return
	_action_speed = speed_scale
	if _current != anim_name:
		_current = anim_name
		_player.play(anim_name, 0.16)
	_player.speed_scale = speed_scale


func play_once(anim_name: String, speed_scale: float = 1.0) -> void:
	if _player == null or not _player.has_animation(anim_name):
		return
	_current = anim_name
	_player.speed_scale = speed_scale
	_player.play(anim_name, 0.1)


func current_animation() -> String:
	return _current


func show_model(value: bool) -> void:
	if _model != null:
		_model.visible = value
	if _human_head != null:
		_human_head.visible = value
	if _backpack != null:
		_backpack.set_model_visible(value)


func _apply_shadow_flags(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mesh_instance.extra_cull_margin = 6.0
	for child in node.get_children():
		_apply_shadow_flags(child)
