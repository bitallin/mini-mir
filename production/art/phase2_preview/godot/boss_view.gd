extends Node3D

var crown := Node3D.new()
var danger := MeshInstance3D.new()
var paint := ShaderMaterial.new()
var ember := StandardMaterial3D.new()


func bind(motion: RefCounted) -> void:
	paint.shader = preload("res://danger.gdshader")
	var plane := QuadMesh.new()
	plane.size = Vector2(2.,2.)
	danger.mesh = plane
	danger.rotation.x = -PI/2.
	danger.material_override = paint
	danger.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(danger)
	danger.hide()
	motion.beast.add_child(crown)
	crown.position.y = 2.28
	crown.hide()
	ember.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var circlet := TorusMesh.new()
	circlet.inner_radius = .34
	circlet.outer_radius = .38
	circlet.rings = 32
	circlet.ring_segments = 6
	ornament(circlet,Vector3.ZERO)
	var spike := CylinderMesh.new()
	spike.top_radius = 0.
	spike.bottom_radius = .063
	spike.height = .32
	spike.radial_segments = 4
	for i in 10:
		var radial := Vector3.FORWARD.rotated(Vector3.UP,TAU*i/10.)
		var spire := ornament(spike,radial*.4+Vector3.UP*.13)
		spire.quaternion = Quaternion(Vector3.UP,(Vector3.UP+radial*.35).normalized())
		if i%2:
			spire.scale.y = .6
			spire.position.y -= .05


func ornament(mesh: Mesh, at: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = ember
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crown.add_child(part)
	part.position = at
	return part


func locate(trial: Node, data: Dictionary) -> void:
	var e: Dictionary = data.Foe
	var at := Vector3(e.X,0,e.Z)
	var motion: RefCounted = trial.motion
	motion.enemy_at = at
	trial.duo.partner.enemy_at = at
	motion.beast.position = at + Vector3.UP*motion.beast.position.y
	motion.beast.scale = Vector3.ONE*(1.24 if e.Boss else 1.)
	motion.loot.position = at
	motion.warning.position = at + Vector3.UP*motion.warning.position.y
	crown.visible = e.Boss and data.EnemyHP>0
	ember.albedo_color = Color("#ff5729") if e.Phase==2 else Color("#ffbf57")
	trial.beam.material_override.albedo_color = Color("#ff6926cf") if e.Boss else Color("#ffce64b0")
	crown.rotation.y = data.Tick*.032
	crown.position.y = 2.28 + sin(data.Tick*.14)*.045
	danger.visible = data.Warning>0 and e.Skill in ["meteor","ring"]
	if danger.visible:
		danger.position = Vector3(e.CastX,.092,e.CastZ)
		danger.scale = Vector3.ONE*e.Radius
		paint.set_shader_parameter("radius",e.Radius)
		paint.set_shader_parameter("inner",e.Inner)
		paint.set_shader_parameter("progress",1.-data.Warning/e.Total)
