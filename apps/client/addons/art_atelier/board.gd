extends SceneTree

# Render a contact sheet from the current assets, actual field captures and real colour swatches.
const DB = preload("library.gd")
const STUDIO = preload("studio.gd")
const UI = preload("res://combat/combat_ui.gd")
var db := DB.new()
var bg := Color("101720")
var gold := Color("e7c181")


func caption(text: String, pos: Vector2, px: int, color: Color) -> void:
	var node := Label.new()
	node.text = text
	node.position = pos
	node.add_theme_font_override("font",UI.fonts()[700])
	node.add_theme_font_size_override("font_size",px)
	node.modulate = color
	root.add_child(node)


func swatch(p: Vector2, extent: Vector2, color: Color) -> void:
	var node := ColorRect.new()
	node.position = p
	node.size = extent
	node.color = color
	root.add_child(node)


func _initialize() -> void:
	await process_frame
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.size = Vector2i(1536,1024)
	if not db.open():
		quit(1)
		return
	swatch(Vector2.ZERO,root.size,bg)
	caption("烬 月   /   余 火 巡 夜",Vector2(36,20),33,gold)
	caption("01    角色与武器     /     02    斜俯视命中帧     /     03    材质与色彩",Vector2(855,38),16,Color("a2b6c7"))
	var notes := ["暗钢  ·  双月戟  ·  焰轮斩","霜钢  ·  凝冰巨剑  ·  半月弯刀","月银  ·  冠棘镰  ·  月弧斩"]
	var swatches := [
		["232935","535465","a06a37","ffca6c","7b1822","ff5519"],
		["181f37","314260","6086aa","a2d4e8","1e5ca3","73deff"],
		["181726","47355e","796695","baa2de","6531ac","ccbaff"]]
	for i in 3:
		var x := 36+i*492
		var look: Dictionary = db.looks[i].duplicate(true)
		look.action = "combat_idle"
		look.fx = ""
		var view := STUDIO.new()
		root.add_child(view)
		view.position = Vector2(x,98)
		view.size = Vector2(480,410)
		view.yaw = -0.74
		view.zoom = 0.86
		view.setup(look,db.rows,db.entries)
		view.seek(0.2,false)
		caption(look.name,Vector2(x,522),24,gold)
		caption(notes[i],Vector2(x,562),17,Color("b5c6d7"))
		var shot := Image.load_from_file(db.folder+["A","B","C"][i]+"/strike.png")
		if not shot:
			quit(1)
			return
		var rect := TextureRect.new()
		rect.position = Vector2(x,610)
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.texture = ImageTexture.create_from_image(shot)
		rect.size = Vector2(480,270)
		root.add_child(rect)
		for j in 6:
			swatch(Vector2(x+j*80,900),Vector2(79,42),Color(swatches[i][j]))
	caption("MINI LEGEND     /     ART REVIEW      01",Vector2(36,968),16,Color("8195ab"))
	caption("候选方案    ·    35° / 56°    ·    Godot 4.7.2    ·    960 × 540",Vector2(1015,968),16,Color("8195ab"))
	for i in 5:
		await process_frame
	await RenderingServer.frame_post_draw
	quit(root.get_texture().get_image().save_png(db.folder+"board.png"))
