class_name SoldierBackpack
extends Node3D
## Procedural canvas rucksack strapped to the soldier's upper back.
## Grows with the carried load and follows the torso so it stays seated on the back.

const BASE_POSITION := Vector3(0.0, 1.37, -0.05)

var _pack: Node3D
var _skeleton: Skeleton3D
var _rig: Node3D
var _bone_index: int = -1
var _rest_bone_origin: Vector3 = Vector3.ZERO
var _rest_bone_basis: Basis = Basis.IDENTITY
var _rest_captured: bool = false
var _fill: float = 0.0
var _model_visible: bool = true

var _mat_canvas: StandardMaterial3D
var _mat_canvas_dark: StandardMaterial3D
var _mat_webbing: StandardMaterial3D
var _mat_buckle: StandardMaterial3D
var _mat_blanket: StandardMaterial3D
var _mat_blanket_dark: StandardMaterial3D


func setup(rig: Node3D, skeleton: Skeleton3D, bone_name: String) -> void:
	_rig = rig
	_skeleton = skeleton
	_bone_index = skeleton.find_bone(bone_name)
	if _bone_index < 0:
		_bone_index = skeleton.find_bone("mixamorig_Hips")
	_make_materials()
	_build_pack()
	position = BASE_POSITION
	set_load(0.0)


func set_load(fill: float) -> void:
	var was_empty := _fill <= 0.001
	_fill = clampf(fill, 0.0, 1.0)
	if _pack == null:
		return
	if _fill <= 0.001 or was_empty:
		_pack.scale = _target_scale()
	visible = _model_visible and _fill > 0.001


func set_model_visible(value: bool) -> void:
	_model_visible = value
	visible = value and _fill > 0.001


func get_fill() -> float:
	return _fill


func get_pack_scale() -> Vector3:
	return _pack.scale if _pack != null else Vector3.ONE


func _target_scale() -> Vector3:
	return Vector3(
		lerpf(0.72, 1.0, _fill),
		lerpf(0.80, 1.0, _fill),
		lerpf(0.72, 1.08, _fill)
	)


func _process(delta: float) -> void:
	if _pack == null:
		return
	_pack.scale = _pack.scale.lerp(_target_scale(), 1.0 - exp(-7.0 * delta))
	_follow_torso()


func _follow_torso() -> void:
	if _skeleton == null or _rig == null or _bone_index < 0:
		return
	var world_pose := _skeleton.global_transform * _skeleton.get_bone_global_pose(_bone_index)
	var local_pose := _rig.global_transform.affine_inverse() * world_pose
	if not _rest_captured:
		_rest_bone_origin = local_pose.origin
		_rest_bone_basis = local_pose.basis.orthonormalized()
		_rest_captured = true
		return
	var sway := local_pose.origin - _rest_bone_origin
	position = BASE_POSITION + sway * 0.8
	# Inherit part of the torso lean so the pack stays pressed against the back.
	var delta := local_pose.basis.orthonormalized() * _rest_bone_basis.inverse()
	var lean := Quaternion.IDENTITY.slerp(delta.get_rotation_quaternion(), 0.5)
	basis = Basis(lean)


func _make_materials() -> void:
	_mat_canvas = _mat("#6d6349", 0.0, 0.95)
	_mat_canvas_dark = _mat("#544c39", 0.0, 0.98)
	_mat_webbing = _mat("#2f2c24", 0.0, 1.0)
	_mat_buckle = _mat("#9a9a8e", 0.7, 0.38)
	_mat_blanket = _mat("#8a6741", 0.0, 1.0)
	_mat_blanket_dark = _mat("#6b4f33", 0.0, 1.0)


func _mat(color: String, metallic: float, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.metallic = metallic
	mat.roughness = roughness
	return mat


func _build_pack() -> void:
	_pack = Node3D.new()
	_pack.name = "PackBody"
	add_child(_pack)

	# Main canvas body, top flap and a rolled blanket on top.
	_box(Vector3(0.31, 0.42, 0.17), Vector3(0.0, -0.225, -0.130), _mat_canvas)
	_box(Vector3(0.34, 0.10, 0.20), Vector3(0.0, -0.005, -0.135), _mat_canvas_dark)
	_cylinder(0.062, 0.38, Vector3(0.0, 0.060, -0.125), _mat_blanket, Vector3(0.0, 0.0, PI * 0.5))
	_cylinder(0.063, 0.05, Vector3(-0.115, 0.060, -0.125), _mat_blanket_dark, Vector3(0.0, 0.0, PI * 0.5))
	_cylinder(0.063, 0.05, Vector3(0.115, 0.060, -0.125), _mat_blanket_dark, Vector3(0.0, 0.0, PI * 0.5))

	# Side pockets and lower pouch.
	for side in [-1.0, 1.0]:
		var px: float = side * 0.19
		_box(Vector3(0.085, 0.19, 0.13), Vector3(px, -0.29, -0.12), _mat_canvas_dark)
		_box(Vector3(0.09, 0.045, 0.14), Vector3(px, -0.19, -0.12), _mat_canvas)
		_box(Vector3(0.03, 0.06, 0.02), Vector3(px, -0.25, -0.192), _mat_webbing)
		_box(Vector3(0.045, 0.03, 0.025), Vector3(px, -0.285, -0.195), _mat_buckle)
	_box(Vector3(0.20, 0.09, 0.085), Vector3(0.0, -0.455, -0.115), _mat_canvas_dark)

	# Vertical webbing straps with buckles on the outward face.
	for side in [-1.0, 1.0]:
		var sx: float = side * 0.087
		_box(Vector3(0.045, 0.335, 0.014), Vector3(sx, -0.22, -0.222), _mat_webbing)
		_box(Vector3(0.062, 0.05, 0.026), Vector3(sx, -0.335, -0.225), _mat_buckle)
		_box(Vector3(0.032, 0.09, 0.014), Vector3(side * 0.113, -0.04, -0.238), _mat_webbing)
		_box(Vector3(0.048, 0.038, 0.024), Vector3(side * 0.113, -0.088, -0.241), _mat_buckle)

	# Small grab handle tucked between the bedroll ties.
	_box(Vector3(0.11, 0.025, 0.04), Vector3(0.0, 0.032, -0.095), _mat_webbing)


func _box(size: Vector3, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_pack.add_child(mi)
	return mi


func _cylinder(radius: float, length: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 16
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_pack.add_child(mi)
	return mi
