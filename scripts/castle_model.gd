extends Node3D
## Default Stronghold-Crusader-inspired desert castle built with Sculta
## (models/castle/desert_castle.glb). Used for LAN player castles and as the
## main-menu backdrop on the old second clearing (hidden once gameplay starts).

const MODEL_PATH := "res://models/castle/desert_castle.glb"
const MODEL_DROP_Y := -0.75
const SPAWN_DISTANCE := 28.0
const DEFAULT_FLAG := Color(0.72, 0.16, 0.13)

var _model: Node3D
var _body: StaticBody3D
var _flag_color: Color = DEFAULT_FLAG
var _owner_name: String = ""
var _site_id: int = 0


func build(flag_color: Color = DEFAULT_FLAG, owner_name: String = "", site_id: int = 0, with_collider: bool = true) -> void:
	_flag_color = flag_color
	_owner_name = owner_name
	_site_id = site_id
	var packed := load(MODEL_PATH) as PackedScene
	if packed != null:
		_model = packed.instantiate() as Node3D
		_model.position = Vector3(0.0, MODEL_DROP_Y, 0.0)
		add_child(_model)
		_apply_materials(_model)
	else:
		_build_fallback()
	if with_collider:
		_build_collider()
	if owner_name != "" and site_id > 0:
		_add_label()


func _apply_materials(root: Node) -> void:
	var cache: Dictionary = {}
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.extra_cull_margin = 2.0
		var mat_count := maxi(1, mi.mesh.get_surface_count() if mi.mesh != null else 1)
		for s in mat_count:
			var src: BaseMaterial3D = null
			if mi.mesh != null:
				src = mi.get_active_material(s) as BaseMaterial3D
				if src == null:
					src = mi.mesh.surface_get_material(s) as BaseMaterial3D
			if src == null:
				continue
			var key := src.resource_name
			if key == "":
				key = "stone"
			var mat: StandardMaterial3D = cache.get(key, null)
			if mat == null:
				mat = src.duplicate() as StandardMaterial3D
				mat.metallic = 0.0
				mat.metallic_specular = 0.25
				mat.roughness = 0.93
				if key == "banner":
					mat.albedo_color = _flag_color
					mat.roughness = 0.82
				elif key == "lamp":
					mat.emission_enabled = true
					mat.emission = Color(1.0, 0.6, 0.22)
					mat.emission_energy_multiplier = 2.2
					mat.roughness = 0.4
				elif key == "ground":
					mat.roughness = 0.98
				cache[key] = mat
			if mi.mesh != null and mi.mesh.get_surface_count() > 1:
				mi.set_surface_override_material(s, mat)
			else:
				mi.material_override = mat


func _build_fallback() -> void:
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.78, 0.68, 0.52)
	stone.roughness = 0.93
	_model = Node3D.new()
	add_child(_model)
	for spec in [
		[Vector3(37, 0.75, 37), Vector3(0, 0.375, 0)],
		[Vector3(30, 9, 2.2), Vector3(0, 4.5, -14)],
		[Vector3(30, 9, 2.2), Vector3(0, 4.5, 14)],
		[Vector3(2.2, 9, 26), Vector3(-14, 4.5, 0)],
		[Vector3(2.2, 9, 26), Vector3(14, 4.5, 0)],
		[Vector3(10.2, 13.6, 10.2), Vector3(0, 6.8, -5.2)],
	]:
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = spec[0]
		mi.mesh = box
		mi.position = spec[1]
		mi.material_override = stone
		_model.add_child(mi)


func _add_box_shape(body: StaticBody3D, size: Vector3, center: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	cs.shape = box
	cs.position = center
	body.add_child(cs)


func _add_cyl_shape(body: StaticBody3D, radius: float, height: float, center: Vector3) -> void:
	var cs := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = height
	cs.shape = cyl
	cs.position = center
	body.add_child(cs)


func _build_collider() -> void:
	_body = StaticBody3D.new()
	_body.name = "CastleCollider"
	_body.collision_layer = 1
	_body.collision_mask = 0
	add_child(_body)
	var bottom := -0.4
	# Curtain walls (Godot Z = -Sculta Y; model shifted down by MODEL_DROP_Y).
	var wall_top := 8.9 + MODEL_DROP_Y
	var wall_h := wall_top - bottom
	_add_box_shape(_body, Vector3(30.2, wall_h, 2.5), Vector3(0.0, (wall_top + bottom) * 0.5, -14.0))
	_add_box_shape(_body, Vector3(9.6, wall_h, 2.5), Vector3(-9.4, (wall_top + bottom) * 0.5, 14.0))
	_add_box_shape(_body, Vector3(9.6, wall_h, 2.5), Vector3(9.4, (wall_top + bottom) * 0.5, 14.0))
	_add_box_shape(_body, Vector3(2.5, wall_h, 25.8), Vector3(-14.0, (wall_top + bottom) * 0.5, 0.0))
	_add_box_shape(_body, Vector3(2.5, wall_h, 25.8), Vector3(14.0, (wall_top + bottom) * 0.5, 0.0))
	# Corner towers.
	var tower_top := 14.2 + MODEL_DROP_Y
	for cx in [-14.0, 14.0]:
		for cz in [-14.0, 14.0]:
			_add_cyl_shape(_body, 4.0, tower_top - bottom, Vector3(cx, (tower_top + bottom) * 0.5, cz))
	# Gatehouse with an open 4.4 m passage so players can walk into the courtyard.
	var gate_top := 12.1 + MODEL_DROP_Y
	var gate_h := gate_top - bottom
	var gate_cy := (gate_top + bottom) * 0.5
	_add_box_shape(_body, Vector3(2.7, gate_h, 5.4), Vector3(-3.55, gate_cy, 14.0))
	_add_box_shape(_body, Vector3(2.7, gate_h, 5.4), Vector3(3.55, gate_cy, 14.0))
	var arch_top := 5.95 + MODEL_DROP_Y
	var lintel_h := gate_top - arch_top
	_add_box_shape(_body, Vector3(4.4, lintel_h, 5.4), Vector3(0.0, (gate_top + arch_top) * 0.5, 14.0))
	# Flanking gate turrets.
	var turret_top := 12.5 + MODEL_DROP_Y
	for tx in [-4.9, 4.9]:
		_add_cyl_shape(_body, 1.85, turret_top - bottom, Vector3(tx, (turret_top + bottom) * 0.5, 15.0))
	# Keep.
	var keep_top := 14.3 + MODEL_DROP_Y
	_add_box_shape(_body, Vector3(10.2, keep_top - bottom, 10.2), Vector3(0.0, (keep_top + bottom) * 0.5, -5.2))
	# Courtyard well.
	_add_cyl_shape(_body, 1.35, 1.0, Vector3(-5.4, 0.35, -8.4))


func _fa(value: String) -> String:
	var digits := {
		"0": "۰", "1": "۱", "2": "۲", "3": "۳", "4": "۴",
		"5": "۵", "6": "۶", "7": "۷", "8": "۸", "9": "۹",
	}
	var out := ""
	for ch in value:
		out += String(digits.get(ch, ch))
	return out


func _add_label() -> void:
	var label := Label3D.new()
	label.name = "OwnerLabel"
	label.text = "%s\nقلعه‌گاه %s" % [_owner_name, _fa(str(_site_id))]
	var font := load("res://fonts/Vazirmatn-Bold.ttf") as Font
	if font != null:
		label.font = font
	label.font_size = 56
	label.pixel_size = 0.026
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.modulate = Color(1.0, 0.88, 0.62)
	label.outline_modulate = Color(0.13, 0.08, 0.04)
	label.outline_size = 12
	label.no_depth_test = false
	label.position = Vector3(0.0, 17.8, 16.2)
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(label)


func get_owner_name() -> String:
	return _owner_name


func get_flag_color() -> Color:
	return _flag_color


func get_spawn_point_local() -> Vector3:
	return Vector3(0.0, 0.0, SPAWN_DISTANCE)
