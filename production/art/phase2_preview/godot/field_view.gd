extends Node3D

const FIRE = preload("res://field_fire.gdshader")
var hounds: Array[Node3D] = []
var group_a: Array[Node3D] = []
var group_b: Array[Node3D] = []
var badges: Array[Control] = []
var names: Array[Label] = []
var bars: Array[ProgressBar] = []
var strides: Array[float] = []
var flash: Array[float] = []
var ring := MeshInstance3D.new()
var fire := ShaderMaterial.new()
var age := 1.
var ui: Control
var hurt: Label
var total_damage := 0
var first_hit := 0


func incoming(trial: Node, amount: int) -> void:
	if not is_instance_valid(hurt) or trial.state.Tick-first_hit > 5:
		first_hit = trial.state.Tick
		total_damage = 0
		hurt = trial.float_text(trial.motion.hero.position,"",Color("#ff7965"))
	total_damage += amount
	hurt.text = "-%d" % total_damage


func bind(stage: Node3D, controls: Control, shadow: MeshInstance3D) -> void:
	ui = controls
	var model := Node3D.new()
	add_child(model)
	for part in stage.find_children("Hound_*","MeshInstance3D",true,false):
		part.reparent(model)
	var shade := shadow.duplicate() as MeshInstance3D
	model.add_child(shade)
	shade.position = Vector3(0,.025,0)
	shade.scale *= .62
	var plane := QuadMesh.new()
	plane.size = Vector2(2.,2.)
	ring.mesh = plane
	ring.rotation.x = -PI/2.
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire.shader = FIRE
	ring.material_override = fire
	add_child(ring)
	ring.hide()
	model.hide()
	model.name = "HoundTemplate"


func spawn(at: Vector3) -> void:
	var hound := $HoundTemplate.duplicate() as Node3D
	add_child(hound)
	for prefix in ["Hound_A_", "Hound_B_"]:
		var pivot := Node3D.new()
		hound.add_child(pivot)
		pivot.position.y = .48
		for limb in hound.get_children():
			if limb.name.begins_with(prefix):
				limb.reparent(pivot)
		if prefix == "Hound_A_":
			group_a.append(pivot)
		else:
			group_b.append(pivot)
	hounds.append(hound)
	strides.append(0.)
	flash.append(0.)
	hound.position = at
	var tag: Control = ui.group(ui,Vector2(74,22))
	names.append(ui.label(tag,Rect2(0,-3,74,20),"灰烬猎犬",10,Color("#fce1c0"),HORIZONTAL_ALIGNMENT_CENTER,true))
	var hp: ProgressBar = ui.bar(tag,Rect2(12,16,50,5),150)
	badges.append(tag)
	bars.append(hp)


func receive(trial: Node, data: Dictionary, prior: Dictionary) -> void:
	var f: Dictionary = data.Field
	var continued: bool = not prior.is_empty() and prior.Round == data.Round
	if not continued:
		age = 1.
		ui.gain.hide()
	elif f.Kills > prior.Field.Kills:
		ui.reward(f.Kills-prior.Field.Kills, f.Level if f.Level > prior.Field.Level else 0)
	if f.Casts > 0 and (not continued or f.Casts > prior.Field.Casts):
		ring.position = Vector3(f.FireX,.079,f.FireZ)
		ring.scale = Vector3.ONE * f.FireRadius
		age = 0.
	if f.Pack == null:
		for i in hounds.size():
			hounds[i].hide()
			badges[i].hide()
		return
	for i in f.Pack.size():
		var h: Dictionary = f.Pack[i]
		var at := Vector3(h.X,0,h.Z)
		if i >= hounds.size():
			spawn(at)
		if not continued or prior.Field.Wave != f.Wave:
			hounds[i].position = at
			flash[i] = 0.
		else:
			var lost: int = prior.Field.Pack[i].HP - h.HP
			if lost > 0:
				flash[i] = .24
				names[i].text = "-%d" % lost
				names[i].add_theme_font_size_override("font_size",16)
				names[i].add_theme_color_override("font_color",ui.GOLD)
		bars[i].value = h.HP
		badges[i].visible = h.HP > 0
		if flash[i] <= 0. and names[i].text != "灰烬猎犬":
			names[i].text = "灰烬猎犬"
			names[i].add_theme_font_size_override("font_size",10)
			names[i].add_theme_color_override("font_color",Color("#fce1c0"))
		badges[i].modulate = Color("#ff8269") if h.Bite > 0 and flash[i] <= 0. else Color.WHITE
		if h.get("Frozen",0)>0 and flash[i]<=0.:
			names[i].text = "冰封"
			badges[i].modulate = Color("#75eaff")


func animate(trial: Node, dt: float) -> void:
	age = minf(1.,age+dt*1.65)
	ring.visible = age < 1.
	fire.set_shader_parameter("age",age)
	var f: Dictionary = trial.state.Field
	if f.Pack == null:
		return
	trial.motion.beast.hide()
	for i in f.Pack.size():
		var h: Dictionary = f.Pack[i]
		var model := hounds[i]
		var move := (Vector3(h.X,0,h.Z)-model.position)*(1.-exp(-dt*21.))
		model.position += move
		flash[i] = maxf(0.,flash[i]-dt)
		model.visible = h.HP > 0 or flash[i] > 0.
		model.rotation.z = flash[i] if h.HP > 0 else (1.-flash[i]/.24)*1.5
		var target: Vector3 = trial.motion.hero.position
		if trial.duo and h.get("Focus",0) != trial.state.Seat:
			target = trial.duo.partner.hero.position
		var face: Vector3 = target-model.position if h.Mode=="chase" else move
		if face.length()>.001:
			model.rotation.y = lerp_angle(model.rotation.y,atan2(face.x,face.z),1.-exp(-dt*14.))
		model.rotation.x = -.34*sin(PI*h.Bite/9.) if h.Bite>0 else 0.
		strides[i] += move.length()*7.2
		var phase := sin(strides[i])*minf(.55,move.length()/maxf(.001,dt)*.4)
		group_a[i].rotation.x = phase
		group_b[i].rotation.x = -phase
		if badges[i].visible:
			place_badge(trial.camera,trial.motion.hero.position,i)


func place_badge(view: Camera3D, hero: Vector3, index: int) -> void:
	var at := view.unproject_position(hounds[index].position+Vector3.UP*1.32)
	var center := view.unproject_position(hero+Vector3.UP*1.32)
	# Fan out the tags around the player. Reserve the player's head for incoming damage.
	var offset := (at-center).normalized()*26.
	var rect := Rect2(at+offset-Vector2(37,20),Vector2(74,22))
	var blocked := [Rect2(center-Vector2(22,90),Vector2(44,115))]
	for j in index:
		if badges[j].visible:
			blocked.append(badges[j].get_rect())
	for attempt in blocked.size():
		var moved := false
		for occupied: Rect2 in blocked:
			if rect.intersects(occupied):
				rect.position.x = occupied.end.x+2 if at.x>=center.x else occupied.position.x-76
				moved = true
		if not moved:
			break
	badges[index].position = rect.position.round()
