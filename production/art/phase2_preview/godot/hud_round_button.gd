extends Button


func _has_point(point: Vector2) -> bool:
	return contains_point(point)


func contains_point(point: Vector2) -> bool:
	return point.distance_squared_to(size * .5) <= pow(minf(size.x, size.y) * .5, 2)
