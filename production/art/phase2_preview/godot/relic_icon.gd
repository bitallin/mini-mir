extends Control

var kind := "helm"
var offset := Vector2.ZERO
var stretch := Vector2.ONE
var vertices := PackedVector2Array()
var colors := PackedColorArray()
var mesh := ArrayMesh.new()


# Batch all colored facets into one 2D mesh. Keep the drawing order so the
# highlights and gems cover the metal beneath them.
func fill_shape(shape: PackedVector2Array, tint: Color) -> void:
	for i in Geometry2D.triangulate_polygon(shape):
		vertices.append(shape[i]*stretch+offset)
		colors.append(tint)


func bead(pos: Vector2, radius: float, tint: Color) -> void:
	var shape := PackedVector2Array()
	for i in 10:
		shape.append(pos+Vector2.from_angle(i*TAU/10.)*radius)
	fill_shape(shape,tint)


func facet(points: Array, tint: String) -> void:
	var shape := PackedVector2Array()
	for point in points:
		shape.append(Vector2(point[0],point[1]))
	fill_shape(shape,Color(tint))


func ruby(where: Vector2, scale_factor: float) -> void:
	offset = where
	stretch = Vector2.ONE*scale_factor
	facet([[-13,-4],[-7,-12],[7,-12],[13,-4],[0,14]],"#f5be5b")
	facet([[-10,-4],[-5,-10],[5,-10],[10,-4],[0,10]],"#8b1528")
	facet([[-10,-4],[-5,-10],[5,-10],[2,-3]],"#ff8c5d")
	facet([[-10,-4],[2,-3],[0,10]],"#e73330")
	facet([[2,-3],[10,-4],[0,10]],"#b72347")
	facet([[-7,-5],[-4,-9],[1,-9]],"#fff9d9")


func _draw() -> void:
	draw_set_transform(size*.5,0.,size/80.)
	offset = Vector2.ZERO
	stretch = Vector2.ONE
	vertices.clear()
	colors.clear()
	match kind:
		"helm":
			facet([[-21,14],[-18,-13],[0,-26],[18,-13],[21,14],[0,29]],"#202333")
			for side in [-1,1]:
				stretch = Vector2(side,1)
				facet([[0,-24],[15,-18],[21,-8],[22,18],[8,27],[10,6],[17,0],[0,5]],"#596882")
				facet([[0,-21],[12,-16],[17,-6],[0,-1]],"#b0c6d1")
				facet([[0,6],[18,-1],[9,7]],"#ff5b38")
				facet([[11,2],[23,-6],[31,-31],[20,-17],[14,-13]],"#bf8139")
				facet([[14,-13],[31,-31],[21,-12],[12,-5]],"#ffe298")
				facet([[10,8],[21,2],[22,18],[10,25]],"#8b9eaf")
				facet([[21,2],[24,20],[8,28],[20,16]],"#ecc075")
			stretch = Vector2.ONE
			facet([[0,-31],[6,-14],[3,17],[0,25],[-3,17],[-6,-14]],"#efb963")
			facet([[0,-31],[0,25],[-3,16],[-5,-15]],"#fff2bb")
			ruby(Vector2(0,-9),.44)
		"armor":
			for side in [-1,1]:
				stretch = Vector2(side,1)
				facet([[0,-13],[17,-25],[22,-8],[15,8],[17,24],[0,31]],"#535d77")
				facet([[0,-8],[18,-16],[20,-5],[0,10]],"#9eafc0")
				facet([[0,-10],[15,-25],[21,-23],[0,-4]],"#f7cf83")
				facet([[10,-16],[17,-28],[28,-22],[35,-5],[22,0]],"#c78842")
				facet([[13,-16],[18,-25],[28,-20],[32,-8],[22,-4]],"#627588")
				facet([[13,-16],[18,-25],[27,-20],[22,-15]],"#d2dfe5")
				for y in [4,13,22]:
					facet([[0,y],[16,y-9],[16,y-4],[0,y+6]],"#202335")
					facet([[0,y],[16,y-9],[16,y-6],[0,y+3]],"#dba956")
			ruby(Vector2(0,-2),.65)
		"amulet":
			for side in [-1,1]:
				for i in 9:
					var pos := Vector2(side*(28-i*2.6),-26+i*3.5)
					bead(pos,3.,Color("#b67830"))
					bead(pos,1.55,Color("#ffe4a0"))
			facet([[-21,0],[0,7],[21,0],[13,17],[0,33],[-13,17]],"#de9944")
			facet([[-15,6],[0,10],[15,6],[0,28]],"#384260")
			facet([[-18,2],[-10,13],[0,31],[-13,16]],"#fff2b4")
			ruby(Vector2(0,11),.98)
		"ring":
			draw_arc(Vector2(0,6),20.,0.,TAU,40,Color("#ae6825"),10.,true)
			draw_arc(Vector2(0,6),21.,0.,TAU,40,Color("#ffdb84"),4.,true)
			draw_arc(Vector2(0,6),17.,.3,2.5,28,Color("#fff1bc"),2.,true)
			facet([[-27,-15],[0,-22],[27,-15],[17,2],[0,7],[-17,2]],"#e5a44a")
			facet([[-25,-13],[0,-13],[25,-13],[15,0],[0,5],[-15,0]],"#5b5371")
			ruby(Vector2(0,-13),1.28)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	draw_mesh(mesh,null)
