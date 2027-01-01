extends RefCounted

# Rasterize only static navigation geometry. The server still resolves targets
# and dynamic collisions. One texel represents roughly 25 cm.
static func build(layout: Dictionary, bounds: Rect2) -> Image:
	var size := Vector2i((bounds.size * 4.0).ceil())
	var radius := float(layout["character_radius_m"])
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="%f %f %f %f">' % [
		size.x, size.y, bounds.position.x, bounds.position.y, bounds.size.x, bounds.size.y]
	for area: Dictionary in layout["walkable_areas"]:
		var points := PackedVector2Array()
		for point: Array in area.get("polygon_xz", area.get("points_xz", [])):
			points.append(Vector2(point[0], point[1]))
		# Inset each shape independently before union, as in navigation.inWalkable.
		if area.has("polygon_xz"):
			for inset in Geometry2D.offset_polygon(points, -radius, Geometry2D.JOIN_ROUND):
				svg += '<polygon points="%s" fill="white"/>' % _coords(inset)
		else:
			svg += '<polyline points="%s" fill="none" stroke="white" stroke-width="%f" stroke-linejoin="round" stroke-linecap="round"/>' % [
				_coords(points), float(area["width_m"]) - 2.0 * radius]
	for obstacle: Dictionary in layout["blockers"]:
		var pos: Array = obstacle["center_xz"]
		if obstacle["kind"] == "circle":
			svg += '<circle cx="%f" cy="%f" r="%f"/>' % [pos[0], pos[1], obstacle["radius_m"] + radius]
		else:
			var extent: Array = obstacle["size_xz"]
			var box := Rect2(Vector2.ZERO, Vector2(extent[0], extent[1])).grow(radius)
			box.position = Vector2(pos[0], pos[1]) - box.size * 0.5
			svg += '<rect x="%f" y="%f" width="%f" height="%f" rx="%f"/>' % [
				box.position.x, box.position.y, box.size.x, box.size.y, radius]
	var image := Image.new()
	if image.load_svg_from_string(svg + "</svg>") != OK:
		return null
	image.convert(Image.FORMAT_R8)
	return image


static func _coords(points: PackedVector2Array) -> String:
	var pairs := PackedStringArray()
	for point in points:
		pairs.append("%f,%f" % [point.x, point.y])
	return " ".join(pairs)
