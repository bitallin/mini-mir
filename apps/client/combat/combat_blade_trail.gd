extends MeshInstance3D

# Real blade-path ribbon. Every frame while an attack clip is playing the
# weapon's actual tip and base world positions are sampled; the ribbon mesh is
# rebuilt from those samples with age-based fade. No authored arcs, so the
# trail always matches the blade regardless of weapon length, attack speed or
# facing direction.

const SHADER = preload("res://combat/combat_blade_trail.gdshader")
const MAX_SAMPLES := 26
const MIN_SAMPLE_DISTANCE := 0.02
const MIN_TIP_SPEED := 2.4

var weapon_node: Node3D
var local_tip := Vector3(0.0, 1.0, 0.0)
var local_base := Vector3(0.0, 0.3, 0.0)
var life := 0.2
var low_quality := false
var manual_mode := false
var _samples: Array[Dictionary] = []
var _delay_left := 0.0
var _emit_left := 0.0
var _material: ShaderMaterial
var _mesh: ImmediateMesh
var _last_tip := Vector3.ZERO
var _has_last := false


func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh = ImmediateMesh.new()
	mesh = _mesh
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material_override = _material
	visible = false


func configure(weapon: Node3D, tip_local: Vector3, base_local: Vector3, use_low_quality: bool) -> void:
	weapon_node = weapon
	local_tip = tip_local
	local_base = base_local
	low_quality = use_low_quality
	if _material != null:
		_material.set_shader_parameter("low_quality", 1.0 if low_quality else 0.0)


# Starts sampling after `delay` for `duration` seconds. Colors are
# [tint_a, tint_b, accent].
func begin(colors: Array, duration: float, intensity := 1.0, sample_life := 0.2, delay := 0.0) -> void:
	if _material == null or weapon_node == null or not is_instance_valid(weapon_node):
		return
	if colors.size() >= 3:
		_material.set_shader_parameter("tint_a", colors[0])
		_material.set_shader_parameter("tint_b", colors[1])
		_material.set_shader_parameter("accent", colors[2])
	_material.set_shader_parameter("low_quality", 1.0 if low_quality else 0.0)
	_material.set_shader_parameter("intensity", intensity)
	life = maxf(0.06, sample_life)
	_delay_left = maxf(0.0, delay)
	_emit_left = maxf(0.0, duration)
	_samples.clear()
	# Seed the last tip with the current pose so the first ribbon segment
	# starts when the blade actually accelerates, not from a stale idle pose.
	if weapon_node != null and is_instance_valid(weapon_node):
		_last_tip = weapon_node.global_transform * local_tip
		_has_last = true
	else:
		_has_last = false
	_mesh.clear_surfaces()
	visible = false


func clear() -> void:
	_emit_left = 0.0
	_delay_left = 0.0
	_samples.clear()
	_has_last = false
	if _mesh != null:
		_mesh.clear_surfaces()
	visible = false


func is_emitting() -> bool:
	return _emit_left + _delay_left > 0.0 and weapon_node != null and is_instance_valid(weapon_node)


func set_manual(enabled: bool) -> void:
	manual_mode = enabled
	set_process(not enabled)


func _process(delta: float) -> void:
	if manual_mode:
		return
	advance_trail(delta)


func advance_trail(delta: float) -> void:
	if _material == null:
		return
	if _delay_left > 0.0:
		_delay_left = maxf(0.0, _delay_left - delta)
		if _delay_left <= 0.0 and weapon_node != null and is_instance_valid(weapon_node):
			_last_tip = weapon_node.global_transform * local_tip
			_has_last = true
	elif _emit_left > 0.0:
		_emit_left = maxf(0.0, _emit_left - delta)
		if weapon_node != null and is_instance_valid(weapon_node):
			_sample(delta)
	for sample in _samples:
		sample["age"] = float(sample["age"]) + delta
	while not _samples.is_empty() and float(_samples[0]["age"]) > life:
		_samples.pop_front()
	if _samples.size() >= 2:
		_rebuild()
		visible = true
	elif visible:
		_mesh.clear_surfaces()
		visible = false


func _sample(delta: float) -> void:
	var tip := weapon_node.global_transform * local_tip
	var base := weapon_node.global_transform * local_base
	var speed := tip.distance_to(_last_tip) / maxf(0.0001, delta)
	if _has_last:
		if speed < MIN_TIP_SPEED:
			_last_tip = tip
			return
		if tip.distance_to(_last_tip) < MIN_SAMPLE_DISTANCE and not _samples.is_empty():
			_last_tip = tip
			return
	_samples.append({"tip": tip, "base": base, "age": 0.0})
	_last_tip = tip
	_has_last = true
	var cap := 10 if low_quality else MAX_SAMPLES
	while _samples.size() > cap:
		_samples.pop_front()


func _rebuild() -> void:
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _material)
	var count := _samples.size()
	var inv_life := 1.0 / maxf(0.001, life)
	# Samples are stored in world space; express them in this node's local
	# frame so the ribbon stays locked to the blade even if the node inherits
	# or ignores the actor transform.
	var to_local := global_transform.affine_inverse()
	for index in range(count - 1):
		var older: Dictionary = _samples[index]
		var newer: Dictionary = _samples[index + 1]
		var older_age := clampf(float(older["age"]) * inv_life, 0.0, 1.0)
		var newer_age := clampf(float(newer["age"]) * inv_life, 0.0, 1.0)
		var ob: Vector3 = to_local * (older["base"] as Vector3)
		var ot: Vector3 = to_local * (older["tip"] as Vector3)
		var nb: Vector3 = to_local * (newer["base"] as Vector3)
		var nt: Vector3 = to_local * (newer["tip"] as Vector3)
		_vert(ob, Vector2(0.0, older_age))
		_vert(ot, Vector2(1.0, older_age))
		_vert(nb, Vector2(0.0, newer_age))
		_vert(ot, Vector2(1.0, older_age))
		_vert(nt, Vector2(1.0, newer_age))
		_vert(nb, Vector2(0.0, newer_age))
	_mesh.surface_end()


func _vert(point: Vector3, uv: Vector2) -> void:
	_mesh.surface_set_uv(uv)
	_mesh.surface_add_vertex(point)
