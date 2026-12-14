extends RefCounted

const ORIGIN := Vector3(-1.15, 0, .62)
const ENEMY := Vector3(2.14, 0, -1.22)
var enemy_at := ENEMY
var hero: Node3D
var beast: Node3D
var head: Node3D
var front: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_arm: Node3D
var right_arm: Node3D
var grip: Node3D
var loot: Node3D
var warning: MeshInstance3D
var stride := 0.0
var walk := 0.0
var hero_recoil := 0.0
var beast_recoil := 0.0
var slam := 0.0
var sparks: Array[MeshInstance3D] = []


func pivot(parent: Node3D, where: Vector3) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	node.position = where
	return node


func bind(player: Node3D, stage: Node3D, indicator: MeshInstance3D) -> bool:
	warning = indicator
	warning.hide()
	bind_hero(player)
	beast = pivot(stage, ENEMY)
	head = pivot(beast, Vector3(-.1, 1.02, .28))
	front = pivot(beast, Vector3(0, 1.02, 0))
	loot = pivot(stage, Vector3(1.34,.0,.94) + preload("res://nightfall.gd").RELIC_OFFSET)
	for part in stage.find_children("*","MeshInstance3D",true,false):
		if part.name.begins_with("Barkkin_Head_"):
			part.reparent(head)
		elif part.name.begins_with("Barkkin_Front_"):
			part.reparent(front)
		elif part.name.begins_with("Barkkin_"):
			part.reparent(beast)
		elif part.name.begins_with("Relic_"):
			part.reparent(loot)
	loot.position = ENEMY
	loot.hide()
	hero.rotation.y = atan2(ENEMY.x-ORIGIN.x, ENEMY.z-ORIGIN.z)
	beast.rotation.y = hero.rotation.y + PI
	for joint in [left_leg,right_leg,left_arm,right_arm,grip,head,front,loot]:
		if joint.get_child_count() == 0:
			return false
	var streak := BoxMesh.new()
	streak.size = Vector3(.021,.21,.024)
	var gold := StandardMaterial3D.new()
	gold.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold.albedo_color = Color("#ffdf88")
	streak.material = gold
	for i in range(9):
		var spark := MeshInstance3D.new()
		spark.mesh = streak
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stage.add_child(spark)
		sparks.append(spark)
	return true


func hit_sparks() -> void:
	for i in sparks.size():
		var spark := sparks[i]
		spark.visible = beast_recoil > 0.
		if not spark.visible:
			continue
		var angle := i*TAU/sparks.size()
		var axis := Vector3(cos(angle),sin(angle),sin(angle*2.)*.57).normalized()
		var point := enemy_at + (hero.position-enemy_at).normalized()*.51 + Vector3.UP*.86
		spark.position = point + axis*(.13+.49*(1.-beast_recoil))
		spark.quaternion = Quaternion(Vector3.UP, axis)
		spark.scale = Vector3.ONE*beast_recoil


func pose_hero(state: Dictionary, dt: float) -> void:
	var goal := Vector3(state.X,0,state.Z)
	var offset := goal-hero.position
	var move := offset * (1.-exp(-dt*23.))
	hero.position += move
	var moving := offset.length() > .035
	stride += move.length()*5.4
	walk = move_toward(walk, 1. if moving else 0., dt*9.)
	var phase := sin(stride)*walk
	left_leg.rotation.x = phase*.49
	right_leg.rotation.x = -phase*.49
	left_arm.rotation.x = -phase*.38
	var face := enemy_at-hero.position
	if state.has("Field") and state.Field.Pack != null and state.Field.Target >= 0:
		var enemy: Dictionary = state.Field.Pack[int(state.Field.Target)]
		face = Vector3(enemy.X,0,enemy.Z)-hero.position
	if moving and state.Swing == 0:
		face = offset
	if face.length() > .01:
		hero.rotation.y = lerp_angle(hero.rotation.y,atan2(face.x,face.z),1.-exp(-dt*24.))
	var sweep := clampf((18.-state.Swing)/4.,0,1) * clampf((state.Swing-8.)/6.,0,1)
	right_arm.rotation.x = phase*.24 - sweep*.84
	grip.rotation.x = 2.12*sweep
	grip.rotation.z = -.29*sweep
	grip.rotation.y = -.88*(1.-sweep)
	hero_recoil = move_toward(hero_recoil,0.,dt*4.)
	hero.rotation.z = lerpf(hero.rotation.z, -1.47 if state.HP == 0 else hero_recoil*.23, 1.-exp(-dt*15.))


func pose(state: Dictionary, dt: float, aim_at: Variant = null) -> void:
	pose_hero(state,dt)
	var aim: Vector3 = (hero.position if aim_at == null else aim_at)-enemy_at
	var foe: Dictionary = state.get("Foe",{})
	warning.visible = state.Warning > 0 and foe.get("Skill","slam")=="slam"
	if warning.visible:
		aim = Vector3(state.AimX,0,state.AimZ)
		warning.rotation.y = atan2(-aim.x,-aim.z)
	if state.EnemyHP > 0:
		beast.rotation.y = lerp_angle(beast.rotation.y, atan2(aim.x,aim.z), 1.-exp(-dt*16.))
	var windup: float = (1.-state.Warning/float(foe.get("Total",16))) if state.Warning>0 else 0.
	slam = move_toward(slam,0.,dt*4.)
	hit_sparks()
	beast_recoil = move_toward(beast_recoil,0.,dt*4.)
	head.rotation.x = -.63*windup + .67*slam - .37*beast_recoil
	front.rotation.x = -.71*windup + .13*slam
	beast.rotation.z = lerpf(beast.rotation.z, 1.45 if state.EnemyHP == 0 else .19*beast_recoil, 1.-exp(-dt*9.))
	beast.position.y = lerpf(beast.position.y, -.98 if state.EnemyHP == 0 else 0.,1.-exp(-dt*7.))
	beast.visible = state.EnemyHP > 0 or beast.position.y > -.84
	loot.visible = state.Loot
	loot.rotation.y += dt*1.9


func bind_hero(player: Node3D) -> void:
	hero = pivot(player, ORIGIN)
	left_leg = pivot(hero, Vector3(-.11,.76,0))
	right_leg = pivot(hero, Vector3(.11,.76,0))
	left_arm = pivot(hero, Vector3(-.24,1.16,0))
	right_arm = pivot(hero, Vector3(.24,1.16,0))
	grip = pivot(right_arm, Vector3(.11,-.13,.16))
	for part in player.get_children():
		if part.name.begins_with("Waywatcher_LegL_"):
			part.reparent(left_leg)
		elif part.name.begins_with("Waywatcher_LegR_"):
			part.reparent(right_leg)
		elif part.name.begins_with("Waywatcher_ArmL_"):
			part.reparent(left_arm)
		elif part.name.begins_with("Waywatcher_ArmR_"):
			part.reparent(right_arm)
		elif part.name.begins_with("Common_") or part.name.begins_with("Legendary_"):
			part.reparent(grip)
		elif part.name.begins_with("Waywatcher_"):
			part.reparent(hero)
