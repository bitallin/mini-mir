extends RefCounted

const GRADES := ["","稀有","史诗","传说"]
const COLORS := [Color.WHITE,Color("#82cdff"),Color("#d8a1ff"),Color("#ffad50")]


static func grade(item: Dictionary) -> int:
	return int(item.get("Edge",0)>0)+int(item.get("Guard",0)>0)+int(item.get("Spirit",0)>0)


static func lines(item: Dictionary) -> String:
	var parts := PackedStringArray()
	if item.get("Edge",0)>0:
		parts.append("锋锐 +%d" % item.Edge)
	if item.get("Guard",0)>0:
		parts.append("铁壁 +%d%%" % item.Guard)
	if item.get("Spirit",0)>0:
		parts.append("咒力 +%d" % item.Spirit)
	return "    ".join(parts)


static func secondary_power(item: Dictionary) -> int:
	return 3*int(item.get("Guard",0))+int(item.get("Spirit",0))
