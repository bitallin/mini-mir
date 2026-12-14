extends Control

var rare := false
var crown := false

func polygon(points: Array, color: String) -> void:
	var shape := PackedVector2Array()
	for pair in points:
		shape.append(Vector2(pair[0],pair[1]))
	draw_colored_polygon(shape,Color(color))

func _draw() -> void:
	draw_set_transform(size*.5,0.,size/80.)
	draw_line(Vector2(-26,28),Vector2(14,-12),Color("#110e12"),6.,true)
	draw_line(Vector2(-26,28),Vector2(14,-12),Color("#be8753"),3.6,true)
	draw_line(Vector2(-26,27),Vector2(14,-13),Color("#f4d195"),1.2,true)
	for i in range(4):
		var p := Vector2(-15+3*i,17-3*i)
		draw_line(p-Vector2(2,2),p+Vector2(2,2),Color("#642e32"),2.,true)
	if rare:
		polygon([[-5,-25],[6,-28],[20,-22],[26,-10],[27,2],[23,10],[22,-3],[16,-11],[6,-19]],"#edbb59")
		polygon([[26,-10],[27,2],[23,10],[22,-3],[16,-11],[20,-14]],"#d8e8fa")
		polygon([[-5,-25],[6,-28],[20,-22],[16,-18],[6,-22]],"#fff3da")
		polygon([[0,-6],[11,-16],[31,-30],[21,-10],[7,2]],"#9c7345")
		polygon([[5,-6],[12,-16],[31,-30],[16,-9]],"#fff4ba")
		polygon([[4,-4],[31,-30],[18,-10],[9,-2]],"#ffb445")
		polygon([[-6,-8],[7,-11],[13,3],[2,0]],"#be8030")
		polygon([[0,-7],[6,-9],[9,-3],[3,-2]],"#ff6146" if crown else "#81fbff")
		if crown:
			polygon([[-28,-13],[-31,-24],[-24,-19],[-21,-28],[-18,-19],[-11,-24],[-14,-13]],"#ff9150")
			draw_line(Vector2(-28,-11),Vector2(-14,-11),Color("#ffdf94"),2.,true)
	else:
		polygon([[-2,-4],[9,-20],[28,-26],[22,-8],[5,2]],"#8098a5")
		polygon([[-2,-4],[9,-20],[28,-26],[4,-4]],"#e6f2eb")
		polygon([[5,2],[28,-26],[15,-4]],"#b1d4d6")
		polygon([[-4,-7],[6,-4],[9,6],[0,1]],"#b08757")
