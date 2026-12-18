class_name NpcBackpack
extends Node3D
## Large canvas rucksack shown on a villager while carrying wood or iron.

var _pack: Node3D
var _wood_cargo: Node3D
var _iron_cargo: Node3D
var _meat_cargo: Node3D


func _ready() -> void:
	_build()
	visible = false


func set_carry(type_idx: int, amount: int) -> void:
	if type_idx == 2 or amount <= 0:
		visible = false
		return
	visible = true
	var fill := clampf(float(amount) / 42.0, 0.15, 1.0) if type_idx == 0 else clampf(float(amount) / 10.0, 0.15, 1.0)
	if type_idx == 3:
		fill = clampf(float(amount) / 6.0, 0.15, 1.0)
	if _pack != null:
		_pack.scale = Vector3(0.82, 0.84, 0.80).lerp(Vector3.ONE, fill)
	if _wood_cargo != null:
		_wood_cargo.visible = type_idx == 0
	if _iron_cargo != null:
		_iron_cargo.visible = type_idx == 1
	if _meat_cargo != null:
		_meat_cargo.visible = type_idx == 3


func _build() -> void:
	_pack = Node3D.new()
	_pack.name = "VillagerPack"
	add_child(_pack)

	var canvas := _mat("#6d6349", 0.95, 0.0)
	var canvas_dark := _mat("#514936", 0.98, 0.0)
	var webbing := _mat("#2c2921", 1.0, 0.0)
	var metal := _mat("#9a9a8e", 0.38, 0.7)
	var blanket := _mat("#8a6741", 1.0, 0.0)
	var blanket_dark := _mat("#684c30", 1.0, 0.0)

	_box(Vector3(1.12, 1.15, 0.55), Vector3(0.0, -0.53, 0.0), canvas)
	_box(Vector3(1.19, 0.19, 0.59), Vector3(0.0, -0.02, 0.0), canvas_dark)
	_cyl(0.14, 1.18, Vector3(0.0, 0.10, 0.02), blanket, Vector3(0.0, 0.0, PI * 0.5))
	for side in [-1.0, 1.0]:
		_box(Vector3(0.22, 0.50, 0.34), Vector3(side * 0.63, -0.60, 0.02), canvas_dark)
		_box(Vector3(0.24, 0.08, 0.36), Vector3(side * 0.63, -0.34, 0.02), canvas)
		_box(Vector3(0.10, 0.30, 0.05), Vector3(side * 0.27, -0.58, -0.30), webbing)
		_box(Vector3(0.14, 0.10, 0.06), Vector3(side * 0.27, -0.72, -0.32), metal)
		_box(Vector3(0.10, 0.25, 0.05), Vector3(side * 0.25, -0.16, -0.31), webbing)
		_box(Vector3(0.14, 0.09, 0.06), Vector3(side * 0.25, -0.28, -0.33), metal)
	_box(Vector3(0.22, 0.06, 0.08), Vector3(0.0, 0.15, 0.08), webbing)
	_box(Vector3(0.82, 0.15, 0.38), Vector3(0.0, -1.13, 0.0), canvas_dark)

	_wood_cargo = Node3D.new()
	_wood_cargo.position = Vector3(0.0, 0.20, 0.02)
	_pack.add_child(_wood_cargo)
	for i in 3:
		_cyl(0.085, 0.9 - float(i) * 0.12, Vector3(0.0, float(i) * 0.10, -0.10 + float(i) * 0.10), blanket_dark if i % 2 == 0 else blanket, Vector3(0.0, 0.0, PI * 0.5))

	_iron_cargo = Node3D.new()
	_iron_cargo.position = Vector3(0.0, 0.18, 0.0)
	_pack.add_child(_iron_cargo)
	for i in 2:
		_box(Vector3(0.5, 0.16, 0.24), Vector3(-0.15 + float(i) * 0.3, float(i) * 0.16, 0.0), metal)
	var meat := _mat("#a83a32", 0.72, 0.0)
	_meat_cargo = Node3D.new()
	_meat_cargo.position = Vector3(0.0, 0.2, 0.0)
	_pack.add_child(_meat_cargo)
	for i in 3:
		_box(Vector3(0.42, 0.24, 0.3), Vector3(-0.3 + float(i) * 0.3, float(i) * 0.1, 0.0), meat)
	_wood_cargo.visible = false
	_iron_cargo.visible = false
	_meat_cargo.visible = false


func _box(size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(mesh, mat, pos)


func _cyl(radius: float, length: float, pos: Vector3, mat: Material, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 10
	return _mesh(mesh, mat, pos, rot)


func _mesh(mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_pack.add_child(mi)
	return mi


func _mat(color: String, rough: float, metal: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.html(color)
	mat.roughness = rough
	mat.metallic = metal
	return mat
