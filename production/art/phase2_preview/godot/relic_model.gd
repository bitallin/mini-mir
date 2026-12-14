extends RefCounted

# Faceted fittings follow the same pivots as the cloth, hands and shoulders.
const BRONZE := Color("#d69a4e")
const STEEL := Color("#637997")
const OBSIDIAN := Color("#343342")
const RUBY := Color("#ff4837")
var parts: Dictionary = {}
var builder := SurfaceTool.new()


func section(a: Vector3, b: Vector3, lower: Vector2, upper: Vector2, tint: Color, sides := 8) -> void:
	for i in sides:
		var angle := TAU*i/sides
		var next := TAU*(i+1)/sides
		var u := Vector3(cos(angle),0,sin(angle))
		var v := Vector3(cos(next),0,sin(next))
		var base := Vector3(lower.x,0,lower.y)
		var tip := Vector3(upper.x,0,upper.y)
		var p := a+base*u
		var q := a+base*v
		var r := b+tip*v
		var s := b+tip*u
		var n := (s-p).cross(q-p).normalized()
		builder.set_color(tint.darkened(.06*(i%3)))
		builder.set_normal(n)
		for pt in [p,q,r,p,r,s]:
			builder.add_vertex(pt)


func finish(parent: Node3D, slot: String) -> void:
	var part := MeshInstance3D.new()
	part.mesh = builder.commit()
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.cull_mode = BaseMaterial3D.CULL_DISABLED
	metal.roughness = .48
	part.material_override = metal
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	part.hide()
	if not parts.has(slot):
		parts[slot] = []
	parts[slot].append(part)
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)


func bind(motion: RefCounted) -> void:
	builder.begin(Mesh.PRIMITIVE_TRIANGLES)
	section(Vector3(0,1.49,-.02),Vector3(0,1.53,-.02),Vector2(.19,.21),Vector2(.19,.21),BRONZE)
	section(Vector3(0,1.53,-.02),Vector3(0,1.64,-.04),Vector2(.19,.21),Vector2(.14,.16),STEEL)
	section(Vector3(0,1.64,-.04),Vector3(0,1.72,-.04),Vector2(.14,.16),Vector2(.01,.01),OBSIDIAN)
	for side in [-1,1]:
		section(Vector3(.15*side,1.5,0),Vector3(.235*side,1.65,0),Vector2(.074,.084),Vector2(.047,.055),BRONZE,5)
		section(Vector3(.235*side,1.65,0),Vector3(.29*side,1.82,-.095),Vector2(.047,.055),Vector2(.002,.002),BRONZE,5)
	finish(motion.hero,"helm")
	for side in [-1,1]:
		var base := Vector3(.055*side,.1,0)
		section(base,base+Vector3.UP*.045,Vector2(.205,.203),Vector2(.196,.19),BRONZE)
		section(base+Vector3.UP*.045,base+Vector3.UP*.15,Vector2(.196,.19),Vector2(.12,.14),STEEL)
		section(base+Vector3.UP*.15,base+Vector3(.095*side,.225,0),Vector2(.12,.14),Vector2(.006,.006),OBSIDIAN)
		finish(motion.left_arm if side<0 else motion.right_arm,"armor")
	var center := Vector3(0,1.18,.205)
	section(center-Vector3.UP*.095,center,Vector2.ONE*.002,Vector2.ONE*.068,RUBY,5)
	section(center,center+Vector3.UP*.073,Vector2.ONE*.068,Vector2.ONE*.005,BRONZE,5)
	finish(motion.hero,"amulet")
	var hand := Vector3(-.103,-.34,.128)
	section(hand-Vector3.UP*.022,hand+Vector3.UP*.022,Vector2.ONE*.08,Vector2.ONE*.08,BRONZE)
	section(hand+Vector3(0,-.029,.079),hand+Vector3(0,.03,.079),Vector2.ONE*.041,Vector2.ONE*.017,RUBY,5)
	finish(motion.left_arm,"ring")


func sync(owned: Dictionary) -> void:
	for key in parts:
		for piece: MeshInstance3D in parts[key]:
			piece.visible = owned.get(key,{}).get("Worn",false)
