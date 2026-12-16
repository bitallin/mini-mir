extends Node3D

# Deterministic local render-pressure crowd. Every third entity is a geared
# Warden (alternating common/legendary weapon); the rest are Barkkin beasts.
# Distribution and looping motion depend only on the entity count.
const HERO_EVERY := 3
const HERO_ORIGIN := Vector3(-1.15, 0, .62)
const BEAST_ORIGIN := Vector3(2.14, 0, -1.22)
const CENTER := Vector3(-.35, 0, .04)
const RADIUS := 7.2
const GOLDEN_ANGLE := 2.399963229728653

var age := 0.
var bodies: Array[Node3D] = []
var bases := PackedVector3Array()
var phases := PackedFloat32Array()


func build(player: Node3D, stage: Node3D, count: int) -> bool:
	var hero := _template(player, HERO_ORIGIN)
	var beast := _template(stage, BEAST_ORIGIN, ["Barkkin_paint", "Barkkin_glow"])
	if hero == null or beast == null:
		return false
	player.visible = false
	for name in ["Barkkin_paint", "Barkkin_glow"]:
		var source := stage.find_child(name, true, false) as Node3D
		if source != null:
			source.visible = false
	for index in count:
		var geared := index % HERO_EVERY == 0
		var copy := (hero if geared else beast).duplicate() as Node3D
		if geared:
			var upgraded := floori(float(index) / HERO_EVERY) % 2 == 1
			for node in copy.find_children("*", "MeshInstance3D", true, false):
				var part := node as MeshInstance3D
				if String(part.name).begins_with("Common_"):
					part.visible = upgraded
				elif String(part.name).begins_with("Legendary_"):
					part.visible = not upgraded
		var radius := RADIUS * sqrt((index + .5) / count)
		var angle := index * GOLDEN_ANGLE
		var base := CENTER + Vector3(cos(angle) * radius, 0., sin(angle) * radius)
		copy.position = base
		copy.rotation.y = angle + PI
		add_child(copy)
		bodies.append(copy)
		bases.append(base)
		phases.append(index * 1.618034)
	hero.free()
	beast.free()
	return true


func _template(source: Node3D, origin: Vector3, names: Array = []) -> Node3D:
	var root := Node3D.new()
	var body := Node3D.new()
	body.position = -origin
	root.add_child(body)
	if names.is_empty():
		var copy := source.duplicate() as Node3D
		body.add_child(copy)
		return root
	for name in names:
		var part := source.find_child(String(name), true, false) as MeshInstance3D
		if part == null:
			root.free()
			return null
		var copy := part.duplicate() as MeshInstance3D
		for slot in part.mesh.get_surface_count():
			var material := part.get_surface_override_material(slot)
			if material != null:
				copy.set_surface_override_material(slot, material)
		body.add_child(copy)
	return root


func _process(delta: float) -> void:
	age += delta
	for index in bodies.size():
		var phase := phases[index]
		var time := age + phase
		bodies[index].position = bases[index] + Vector3(
			sin(time * 1.7) * .35, absf(sin(time * 2.6)) * .05, cos(time * 1.3) * .28)
		bodies[index].rotation.y = phase + sin(time * .8) * .4
