extends Control

var primary := false


func _draw() -> void:
	var center := size / 2
	var radius := size.x / 2
	draw_circle(center + Vector2(0, 1.5), radius, Color("#0b0a09cc"), true, -1, true)
	draw_circle(center, radius - 1, Color("#947044") if primary else Color("#9e7944"), true, -1, true)
	draw_circle(center, radius - 2.5, Color("#211b13"), true, -1, true)
	for band in range(9):
		var position_in_gradient := float(band) / 8.0
		draw_circle(center, (radius - 3) * (1.0 - position_in_gradient * .105),
			Color("#2a251b").lerp(Color("#181916"), position_in_gradient), true, -1, true)
	draw_arc(center, radius - 1.8, -PI * .96, -PI * .08, 48, Color("#ffe3a0"), 1.15, true)
	draw_arc(center, radius - 1.6, PI * .14, PI * .78, 40, Color("#c9974f"), .9, true)
	if primary:
		draw_arc(center, radius - 4, -PI, PI, 76, Color("#e8ab44"), 1.25, true)
		draw_arc(center, radius - 1.6, -PI * .88, -PI * .48, 30, Color("#fff8cb"), 2.2, true)
