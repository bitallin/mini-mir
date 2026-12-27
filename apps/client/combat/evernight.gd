extends Node3D

const ASSETS := "res://assets/generated/evernight/"
var layout: Dictionary
var stage: Node3D
var lamps: Array[OmniLight3D] = []
var last_position := Vector3.INF
var limit := 8


func setup(world: Node3D, low: bool) -> void:
	stage = world
	layout = JSON.parse_string(FileAccess.get_file_as_string(ASSETS + "scene.json"))
	limit = 3 if low else 8
	_dress_map()
	_flame()
	_halos()
	for row: Array in layout["lights"]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(row[0],row[1],row[2])
		lamp.light_color = Color("#"+str(row[3]))
		lamp.light_energy = row[4]
		lamp.omni_range = row[5]
		lamp.omni_attenuation = 1.45
		add_child(lamp)
		lamp.visible = false
		lamps.append(lamp)
	var env := (stage.find_children("*","WorldEnvironment",true,false)[0] as WorldEnvironment).environment
	env.background_color = Color("#0b1422")
	env.glow_enabled = not low
	env.glow_bloom = 0.09
	env.glow_intensity = 0.85
	env.glow_hdr_threshold = 0.84
	for mesh: MeshInstance3D in stage.find_children("Map_*","MeshInstance3D",true,false):
		var material := mesh.get_surface_override_material(0) as ShaderMaterial
		if mesh.name == &"Map_Masonry":
			mesh.material_override = _surface("castle_brick_01",Color("#9298a9"),3.8)
		if mesh.name == &"Map_Shingle":
			mesh.material_override = _surface("roof_slates_02",Color("#546586"),4.8,.85)
		if mesh.name == &"Map_Paving":
			mesh.material_override = _surface("mossy_cobblestone",Color("#6e809e"),4.7,.38)
		if mesh.name == &"Map_Glass":
			var window := StandardMaterial3D.new()
			window.albedo_color=Color("#f7ad56")
			window.emission_enabled=true
			window.emission=Color("#ff9837")
			window.emission_energy_multiplier=1.65
			window.cull_mode=BaseMaterial3D.CULL_DISABLED
			mesh.material_override=window
		if mesh.name in [&"Map_Brass",&"Map_Gold",&"Map_Patina"]:
			var metal := StandardMaterial3D.new()
			metal.albedo_color = Color("#587178") if mesh.name==&"Map_Patina" else Color("#bb945e")
			metal.normal_enabled=true
			metal.normal_texture=_sample("sources/castle_brick_01/nor_gl.jpg")
			metal.normal_scale=.16
			metal.uv1_triplanar=true
			metal.metallic = 0.52
			metal.roughness = 0.39
			metal.cull_mode = BaseMaterial3D.CULL_DISABLED
			mesh.material_override = metal
		if mesh.name in [&"Map_Burgundy",&"Map_Indigo",&"Map_Linen",&"Map_Violet"]:
			var dye := Color("#"+str(layout.fabrics[str(mesh.name).trim_prefix("Map_").to_lower()]))
			var cloth := _surface("quatrefoil_jacquard_fabric",dye.lightened(.18),1.4,.68)
			cloth.cull_mode = BaseMaterial3D.CULL_DISABLED
			cloth.roughness = 0.96
			mesh.material_override = cloth
		if mesh.name == &"Map_Ground":
			material.set_shader_parameter("moonstone",_sample("moonstone.png"))
			material.set_shader_parameter("paving_albedo",_sample("sources/monastery_stone_floor/Diffuse.jpg"))
			material.set_shader_parameter("paving_normal",_sample("sources/monastery_stone_floor/nor_gl.jpg"))
			material.set_shader_parameter("paving_arm",_sample("sources/monastery_stone_floor/arm.jpg"))
			material.set_shader_parameter("paving_normal_strength",0.42)
			material.set_shader_parameter("paving_contrast",0.55)
			material.set_shader_parameter("earth_normal_strength",0.13)
			material.set_shader_parameter("earth_contrast",0.52)
			material.set_shader_parameter("earth_tint",Vector3(.28,.43,.44))
			material.set_shader_parameter("roughness_min",0.89)
			material.set_shader_parameter("paving_tile",5.5)
			material.set_shader_parameter("paving_tint",Vector3(0.335,0.39,0.48))
			var radii: Dictionary = layout.get("radii", {})
			material.set_shader_parameter("plaza_radius",float(radii.get("plaza",44.41)))
			material.set_shader_parameter("mosaic_radius",float(radii.get("mosaic",9.145)))
		if mesh.name in [&"Map_Stone",&"Map_StoneLight",&"Map_Paving",&"Map_Rock"]:
			material.set_shader_parameter("normal_strength",0.18)
			material.set_shader_parameter("contrast",0.76)
			material.set_shader_parameter("roughness_min",0.82)
			material.set_shader_parameter("inlay_opacity",0.0)
		if mesh.name == &"Map_Cascade":
			mesh.material_override = procedural("""
void fragment(){
	vec2 p=vec2(dot(world.xz,vec2(.819,-.574)),world.y);
	float t=TIME*2.65;
	float s=dot(world.xz,vec2(.574,.819))+65.86;
	float u=abs(p.x)-8.65;
	float streak=sin(u*18.+1.4*sin(u*4.1)+.52*sin(s*5.-t*3.))+sin(u*44.+sin(s*7.-t*4.))+sin(u*91.+s*2.-t);
	float ribbon=smoothstep(-.88,.7,sin(u*4.5+sin(u*7.3)+.28*sin(t-s*3.))+.23*streak);
	float edge=1.-smoothstep(1.12,2.06,abs(u)+.09*streak);
	float plume=smoothstep(2.8,4.3,s);
	float foam=smoothstep(-1.4,.8,sin(u*27.+s*16.-t)+sin(s*33.-t+u*38.)+streak*.42);
	ALBEDO=mix(vec3(.09,.27,.38),vec3(.71,.94,1.),.22+.12*streak+.21*ribbon+plume*.37*foam);
	ALPHA=edge*(.23+.56*ribbon+.08*streak+.19*plume)*smoothstep(.0,.45,s)*(1.-smoothstep(3.48,4.39,s+.08*streak));
}""")
		if mesh.name == &"Map_Water":
			mesh.material_override = procedural("""
void fragment(){
	vec2 p=world.xz;
	float t=TIME*0.5;
	p+=vec2(sin(p.x*2.73+p.y*1.85+t)+cos(p.y*1.11),sin(p.x*2.17-p.y*2.94+t)+sin(p.y*1.78+t))*.23;
	float swirl=sin(p.x*0.86+sin(p.y*1.62+t))+sin(p.y*2.7+t+sin(p.x));
	float wave=sin(p.y*10.+swirl*3.+t)+sin(p.x*6.-p.y*7.+swirl*4.-t);
	float river=60.+1.8*sin(7.*atan(p.y,p.x))+1.2*cos(11.*atan(p.y,p.x));
	float edge=smoothstep(1.65,5.,abs(length(p)-river)+wave*.37);
	float little=sin(p.y*29.+sin(p.x*25.+t)+swirl)+cos(p.x*18.+swirl*2.-t);
	vec3 deep=vec3(0.025,0.105,0.17);
	vec3 shallow=vec3(0.06,0.24,0.31);
	vec2 north=vec2(abs(dot(world.xz,vec2(.81915,-.57358)))-8.65,dot(world.xz,vec2(.57358,.81915))+61.8);
	float spray=1.-smoothstep(.25,2.44,length(north*vec2(.79,1.14))+.19*wave+.13*little);
	ALBEDO=vec3(.33,.61,.68)*spray*(.69+.18*little+.11*wave)+mix(deep,shallow,.35+.12*swirl+.04*little+.26*edge)+vec3(.13,.21,.25)*pow(max((wave+.32*little)*.38,0.),4.)+edge*edge*vec3(.12,.26,.29)*(.8+.26*little);
}""")
		if str(mesh.name).begins_with("Map_Veil"):
			var id := int(str(mesh.name).right(1))
			var entry: Dictionary = layout.portals[id]
			var veil := procedural("""
uniform vec2 center;
uniform vec3 tint : source_color;
void fragment(){
	vec2 p=vec2(dot(world.xz-center,vec2(0.819,-0.574))/1.6,(world.y-3.04)/2.74);
	float r=length(p);
	float swirl=sin(18.*r-3.*TIME+atan(p.y,p.x)*3.+sin(7.*p.y+2.*TIME)+2.*sin(4.*p.x+TIME));
	float ripples=sin(67.*r-5.*TIME+4.*sin(7.*p.x+TIME)+6.*swirl);
	float w=pow(.5+.5*swirl,3.)*.85+.18*pow(.5+.5*ripples,3.);
	ALBEDO=tint*(.18+.67*w+.81*pow(r,4.))+vec3(.58)*smoothstep(.88,1.,r);
}""")
			veil.set_shader_parameter("center",Vector2(entry.position_xz[0],entry.position_xz[1]))
			veil.set_shader_parameter("tint",Color("#"+str(entry.color)))
			mesh.material_override = veil
		if mesh.name == &"Map_Rune":
			var mat := mesh.get_surface_override_material(0) as StandardMaterial3D
			if mat:
				mat.emission_energy_multiplier = 0.72
	layout.clear()


func procedural(fragment_code: String) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """shader_type spatial;
render_mode unshaded,cull_disabled;
varying vec3 world;
void vertex(){ world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz; }
""" + fragment_code
	return mat


func _process(_delta: float) -> void:
	var center: Vector3 = stage.actor_position(stage.self_id)
	if center.distance_squared_to(last_position) < 0.36:
		return
	last_position = center
	var nearby: Array[OmniLight3D] = []
	for lamp in lamps:
		lamp.visible = false
		if center.distance_squared_to(lamp.position) < 346:
			nearby.append(lamp)
	nearby.sort_custom(func(a: OmniLight3D, b: OmniLight3D) -> bool:
		return center.distance_squared_to(a.position) < center.distance_squared_to(b.position))
	for i in mini(limit, nearby.size()):
		nearby[i].visible = true


# All instances share one decoded mesh per model. Split into spatial cells for culling.
func _dress_map() -> void:
	var models := {}
	var cells := {}
	for row: Array in layout.props:
		var key := str(row[0])
		if not models.has(key):
			var scene := load(ASSETS + "models/" + key + ".glb") as PackedScene
			var node := scene.instantiate()
			var obj := node.find_children("*","MeshInstance3D",true,false)[0] as MeshInstance3D
			var mesh := obj.mesh
			for i in mesh.get_surface_count():
				var mat := mesh.surface_get_material(i) as BaseMaterial3D
				if mat and (key=="fern_02" or (key=="fir_sapling_medium" and mat.resource_name.contains("twigs"))):
					var mask := _sample("sources/"+key+"/mask.png")
					var leaf := ShaderMaterial.new()
					leaf.shader = Shader.new()
					leaf.shader.code = """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D cutout : filter_linear_mipmap;
uniform sampler2D needles : filter_linear_mipmap;
varying float height;
varying vec3 world;
void vertex(){height=VERTEX.y;world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
	float alpha=texture(cutout,UV).r;
	if(alpha<.26){discard;}
	vec3 c=texture(needles,UV).rgb;
	float snow=smoothstep(30.,52.,world.x*.819-world.z*.574)*smoothstep(8.,32.,-world.x*.574-world.z*.819);
	float var_y=smoothstep(.1,7.8,height);
	vec3 shade=mix(vec3(.36,.74,.76),vec3(.55,1.08,1.12),var_y);
	ALBEDO=mix(c*shade,vec3(.44,.59,.72)*(.5+c.g),snow*var_y);
	EMISSION=vec3(.009,.032,.044)+ALBEDO*.14;
	ROUGHNESS=1.;
}"""
					leaf.set_shader_parameter("cutout",mask)
					leaf.set_shader_parameter("needles",mat.albedo_texture)
					mesh.surface_set_material(i,leaf)
				elif mat and key in ["rock_moss_set_01","rock_09","coastal_cliff_02","gothic_statue"]:
					mat.albedo_color = Color("#607995")
					mat.roughness=0.95
					mat.metallic_specular=0.18
			models[key]=mesh
			node.free()
		var pos := Vector3(row[1],row[2],row[3])
		var cell := key+"_%s_%s"%[floori(pos.x/12.0),floori(pos.z/12.0)]
		if not cells.has(cell):
			cells[cell]={"mesh":models[key],"instances":[]}
		cells[cell].instances.append(Transform3D(Basis(Vector3.UP,row[5]).scaled(Vector3.ONE*float(row[4])),pos))
	for cell: Dictionary in cells.values():
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = cell.mesh
		batch.instance_count = cell.instances.size()
		for i in batch.instance_count:
			batch.set_instance_transform(i,cell.instances[i])
		var model := MultiMeshInstance3D.new()
		model.multimesh = batch
		stage.add_child(model)
	print("Evernight loaded ",models.size()," models, ",layout.props.size()," instances")


func _flame() -> void:
	var fire := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size=Vector2(3.25,3.45)
	fire.mesh=plane
	fire.position = Vector3(0,2.46,0)
	fire.rotation.y = deg_to_rad(35)
	fire.rotation.x = deg_to_rad(-22)
	fire.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire.material_override = procedural("""
float hash21(vec2 p){return fract(sin(dot(p,vec2(47.17,83.03)))*403.71);}
float noise(vec2 p){
	vec2 f=fract(p); vec2 i=floor(p); f=f*f*(3.-2.*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),f.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1)),f.x),f.y);
}
void fragment(){
	vec2 p=vec2(UV.x-.5,1.-UV.y);
	vec2 q=vec2(p.x*10.,p.y*5.-TIME*3.);
	float f=noise(q)*.44+noise(q*2.1)*.21+noise(q*4.3)*.105;
	float x=abs(p.x+.09*sin(7.*p.y+TIME*3.)*p.y);
	float heat=1.12-x*3.35-p.y*1.24+(f-.38)*1.9;
	ALBEDO=mix(vec3(1.,.15,.016),vec3(1.,.94,.61),smoothstep(.09,.76,heat))*1.65;
	ALPHA=smoothstep(.01,.28,heat)*smoothstep(.05,.23,p.y)*(1.-smoothstep(.78,1.,p.y));
}""")
	stage.add_child(fire)


func _halos() -> void:
	var quad := QuadMesh.new()
	quad.size=Vector2(1,1)
	var shader := Shader.new()
	shader.code="""shader_type spatial;
render_mode unshaded,blend_add,depth_draw_never,cull_disabled;
void vertex(){MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0]*length(MODEL_MATRIX[0].xyz),INV_VIEW_MATRIX[1]*length(MODEL_MATRIX[1].xyz),INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);}
void fragment(){
	float d=length(UV-.5)*2.;
	ALBEDO=COLOR.rgb;
	ALPHA=(pow(max(0.,1.-d),3.)*.48+exp(-35.*d*d)*.36)*COLOR.a;
}"""
	var mat:=ShaderMaterial.new()
	mat.shader=shader
	quad.material=mat
	var rays := MultiMesh.new()
	rays.transform_format=MultiMesh.TRANSFORM_3D
	rays.use_colors=true
	rays.mesh=quad
	rays.instance_count=layout.lights.size()
	var idx:=0
	for row: Array in layout.lights:
		var size:=clampf(row[4]*.98,2.4,8.0)
		var t:=Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*size),Vector3(row[0],row[1],row[2]))
		rays.set_instance_transform(idx,t)
		var tint:=Color("#"+str(row[3]))
		tint.a=.65 if row[4]>2.5 else .3
		rays.set_instance_color(idx,tint)
		idx+=1
	var glints:=MultiMeshInstance3D.new()
	glints.multimesh=rays
	glints.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	stage.add_child(glints)


func _sample(path: String) -> Texture2D:
	return load(ASSETS + path) as Texture2D


func _surface(id: String, tint: Color, size: float, strength := .55) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = tint
	surface.albedo_texture = _sample("sources/"+id+"/Diffuse.jpg")
	surface.normal_enabled = true
	surface.normal_texture = _sample("sources/"+id+"/nor_gl.jpg")
	surface.normal_scale = strength
	surface.roughness_texture = _sample("sources/"+id+"/arm.jpg")
	surface.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	surface.ao_enabled = true
	surface.ao_texture = surface.roughness_texture
	surface.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	surface.uv1_triplanar = true
	surface.uv1_world_triplanar = true
	surface.uv1_scale = Vector3.ONE/size
	surface.cull_mode = BaseMaterial3D.CULL_DISABLED
	surface.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return surface
