extends Node3D

const LOOT = preload("res://loot_style.gd")
const MOTION = preload("res://trial_motion.gd")
const NIGHT = preload("res://nightfall.gd")
const TEAL := Color("#90ebdf")
var last_target := 0
var partner := MOTION.new()
var gear := NIGHT.new()
var team: Panel
var title: Label
var score: Label
var gauge: ProgressBar
var signpost: Label
var ring: MeshInstance3D
var age := 1.


func bind(player: Node3D, ui: Control, shadow: MeshInstance3D) -> void:
	var peer := Node3D.new()
	add_child(peer)
	var colors: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://nightfall.json"))
	var dye_indigo := Color(colors["indigo"]).srgb_to_linear()
	var dye_ivory := Color(colors["ivory"]).srgb_to_linear()
	var teal_cloth := Color("#128789").srgb_to_linear()
	var teal_light := Color("#b3ebec").srgb_to_linear()
	for child in player.get_children():
		if child == shadow or not child is MeshInstance3D:
			continue
		var part := child.duplicate() as MeshInstance3D
		add_child(part)
		part.name = child.name
		part.reparent(peer)
		if part.name.begins_with("Common_"):
			gear.common.append(part)
		elif part.name.begins_with("Legendary_"):
			gear.legendary.append(part)
		for surface in part.mesh.get_surface_count():
			var key := part.mesh.surface_get_material(surface).resource_name
			if key == "paint":
				var source := part.get_surface_override_material(surface)
				if source is ShaderMaterial:
					var dye := (source as ShaderMaterial).duplicate() as ShaderMaterial
					dye.set_shader_parameter("dye_enabled", true)
					dye.set_shader_parameter("dye_from_a", dye_indigo)
					dye.set_shader_parameter("dye_from_b", dye_ivory)
					dye.set_shader_parameter("dye_to_a", teal_cloth)
					dye.set_shader_parameter("dye_to_b", teal_light)
					part.set_surface_override_material(surface,dye)
	partner.bind_hero(peer)
	var shade := shadow.duplicate() as MeshInstance3D
	partner.hero.add_child(shade)
	shade.position = Vector3(0,.025,0)
	peer.hide()
	ui.instruction.text = "正在等待队友进入灰烬古道…"
	team = ui.plate(ui._nav,Rect2(44,45,200,43))
	ui.shortcuts.horn.disabled = false
	ui.shortcuts.horn.modulate = Color.WHITE
	title = ui.label(team,Rect2(0,0,200,17),"",10,TEAL,ui.CENTER,true)
	gauge = ui.bar(team,Rect2(9,17,182,6),120)
	gauge.add_theme_stylebox_override("fill",ui.box(Color("#19746b"),TEAL,2))
	score = ui.label(team,Rect2(0,23,200,18),"",10,ui.PAPER,ui.CENTER)
	signpost = ui.label(ui,Rect2(0,0,76,17),"◆ 队友",11,TEAL,ui.CENTER,true)
	team.hide()
	signpost.hide()


func receive(trial: Node, data: Dictionary, prior: Dictionary) -> void:
	var mate: Dictionary = data.Mate
	var ui: Control = trial.ui
	mate.Field.Pack = data.Field.Pack
	if data.Focus != 0:
		last_target = data.Focus
	if prior.is_empty() or prior.Round != data.Round:
		last_target = 0
	partner.hero.get_parent().show()
	team.show()
	gear.equip(mate.Upgraded)
	if prior.is_empty() or prior.Round != data.Round:
		partner.hero.position = Vector3(mate.X,0,mate.Z)
		trial.motion.hero.position = Vector3(data.X,0,data.Z)
		age = 1.
	elif prior.Mate.HP > mate.HP:
		partner.hero_recoil = 1.
	if mate.Field.Casts > 0 and (prior.is_empty() or mate.Field.Casts > prior.Mate.Field.Casts):
		if not ring:
			ring = trial.field.ring.duplicate()
			ring.material_override = trial.field.fire.duplicate()
			add_child(ring)
		ring.position = Vector3(mate.Field.FireX,.085,mate.Field.FireZ)
		ring.scale = Vector3.ONE * mate.Field.FireRadius
		age = 0.
	title.text = "队友  ·  Lv.%d     %d / %d" % [mate.Field.Level,mate.HP,mate.Field.MaxHP]
	gauge.max_value = mate.Field.MaxHP
	gauge.value = mate.HP
	var mine := int(data.Seat)-1
	score.text = "合力清剿    ·    %d / 6" % data.Field.Kills
	if data.Field.Pack == null:
		score.text = "伤害    我 %d   队友 %d" % [data.Damage[mine],data.Damage[1-mine]]
	var drop := "烬冠月脊" if trial.classes and data.Foe.Boss else "失落月脊"
	if data.Cleared:
		ui.instruction.text = "队友已拾取"+drop+"   ·   再战" if data.Owner != 0 and data.Owner != data.Seat else ui.instruction.text
		if trial.career:
			if data.Owner==data.Seat:
				ui.instruction.text = drop+"已入袋   ·   按 B 查看装备   ·   再战"
			elif data.Owner==0:
				ui.instruction.text = "全队行囊已满   ·   本场无掉落   ·   再战"
	elif data.HP == 0:
		if mate.HP == 0:
			ui.instruction.text = "全队倒下   ·   点击再战"
		else:
			ui.action = ""
			ui.action_label.text = "复活中"
			ui.instruction.text = "队友仍在战斗   ·   %.1f 秒后复活" % ((data.Revive if data.Revive > 0 else 80)/20.)
	elif data.Loot:
		var mine_to_take: bool = data.Owner == data.Seat
		if trial.classes:
			var quality := LOOT.grade(data.Ground)
			var color: Color = LOOT.COLORS[quality] if quality else ui.GOLD
			trial.marker.size.x = 220
			trial.marker.add_theme_color_override("font_color",color)
			if quality:
				trial.beam.material_override.albedo_color = Color(color,.78)
				drop = LOOT.GRADES[quality]+"·"+drop
		trial.marker.text = "◆ "+drop+" · " + ("我的" if mine_to_take else "队友")
		if trial.career and mine_to_take:
			ui.instruction.text = drop+"   ·   攻击 +%d   ·   %s" % [ui.bonus(data.Ground),"点击拾取" if data.InRange else "靠近光柱拾取"]
		if not mine_to_take:
			ui.action = ""
			ui.action_label.text = "待拾取"
			ui.instruction.text = drop+"归队友   ·   等待队友拾取"
	elif data.Warning > 0:
		var target := "你" if data.Focus == data.Seat else "队友"
		ui.instruction.text = "重击锁定%s   ·   %.1f 秒   ·   避开红色扇形" % [target,data.Warning/20.]
		if trial.classes and data.Foe.Skill=="meteor":
			ui.instruction.text = "落火锁定%s   ·   %.1f 秒   ·   移出红圈" % [target,data.Warning/20.]
		elif trial.classes and data.Foe.Skill=="ring":
			ui.instruction.text = "焚地火环   ·   %.1f 秒   ·   贴近领主或撤出外圈" % (data.Warning/20.)


func animate(trial: Node, dt: float) -> void:
	partner.pose_hero(trial.state.Mate,dt)
	signpost.show()
	signpost.position = trial.camera.unproject_position(partner.hero.position+Vector3.UP*2.)-Vector2(38,10)
	if ring:
		age = minf(1.,age+dt*1.65)
		ring.visible = age < 1.
		ring.material_override.set_shader_parameter("age",age)
