extends Node3D

const GLOW = preload("res://class_ring.gdshader")
const RELIC_MODEL = preload("res://relic_model.gd")
var kits: Array[RefCounted] = []
var shields: Array[MeshInstance3D] = []


func shield(parent: Node3D) -> MeshInstance3D:
	var bubble := MeshInstance3D.new()
	var orb := SphereMesh.new()
	orb.radius = .73
	orb.height = 1.95
	orb.radial_segments = 24
	orb.rings = 12
	bubble.mesh = orb
	var gold := StandardMaterial3D.new()
	gold.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.albedo_color = Color("#ff942532")
	gold.rim_enabled = true
	bubble.material_override = gold
	bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(bubble)
	bubble.position.y = .87
	return bubble


func bolt(origin: Vector3, target: Vector3, tint: Color) -> void:
	var trail := MeshInstance3D.new()
	var ray := CylinderMesh.new()
	ray.top_radius = .054
	ray.bottom_radius = .022
	ray.height = maxf(.01,origin.distance_to(target))
	ray.radial_segments = 6
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.albedo_color = tint
	trail.mesh = ray
	trail.material_override = glow
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)
	trail.position = (origin+target)*.5
	if target.distance_to(origin)>.01:
		trail.quaternion = Quaternion(Vector3.UP,(target-origin).normalized())
	var tween := create_tween()
	tween.tween_property(trail,"scale",Vector3(.01,1,.01),.16)
	tween.tween_callback(trail.queue_free)


func update(trial: Node, data: Dictionary, prior: Dictionary) -> void:
	for i in 2:
		var player: Dictionary = data if i==0 else data.Mate
		var f: Dictionary = player.Field
		var hero: Node3D = trial.motion.hero if i==0 else trial.duo.partner.hero
		if shields.size()<=i:
			shields.append(shield(hero))
			var model := RELIC_MODEL.new()
			model.bind(trial.motion if i==0 else trial.duo.partner)
			kits.append(model)
		kits[i].sync(f.Bag.get("Relics",{}))
		shields[i].visible = f.get("Ward",0)>0 and player.HP>0
		if prior.is_empty() or data.Round!=prior.Round:
			continue
		var previous: Dictionary = prior if i==0 else prior.Mate
		if f.Casts>previous.Field.Casts:
			var ring: MeshInstance3D = trial.field.ring if i==0 else trial.duo.ring
			var material := ring.material_override as ShaderMaterial
			material.shader = trial.field.FIRE if f.Job.ID=="warrior" else GLOW
			if f.Job.ID!="warrior":
				material.set_shader_parameter("healing",f.Job.ID=="taoist")
		if f.get("Healed",0)>0:
			var amount: Label = trial.float_text(hero.position,"+%d"%f.Healed,trial.ui.GREEN)
			amount.position.x += 46.
		if f.Job.ID!="warrior" and player.Swing==14 and previous.Swing==15 and player.Result!="miss":
			var target: Vector3 = trial.motion.enemy_at + Vector3.UP
			if f.Pack!=null and previous.Field.Target>=0:
				var h: Dictionary = f.Pack[int(previous.Field.Target)]
				target = Vector3(h.X,.6,h.Z)
			bolt(hero.position+Vector3.UP*1.2,target,Color("#82eaff") if f.Job.ID=="mage" else Color("#92ffbe"))
	var other := trial.ui.IDS.find(data.Mate.Field.Job.ID) as int
	trial.duo.title.text = "%s  ·  Lv.%d    %d / %d" % [trial.ui.TITLES[other],data.Mate.Field.Level,data.Mate.HP,data.Mate.Field.MaxHP]
	trial.duo.signpost.text = "◆ "+trial.ui.TITLES[other]
	if data.Result=="far" or data.Result=="healthy":
		trial.float_text(trial.motion.hero.position,"距离过远" if data.Result=="far" else "无需治疗",trial.ui.PAPER)
