extends Control

const STUDIO = preload("studio.gd")
const LIBRARY = preload("library.gd")
const GOLD := Color("edc581")
const INK := Color("101720")
const PAPER := Color("e3e9f0")
const DIM := Color("96a9bc")
const KINDS := ["角色","武器","防具","怪物","首领","NPC","动作","骨骼","材质","纹理","地图","建筑","地图组件","植被","光照","技能","掉落","Shader","图标","物品","界面","音效","环境音","音乐","地图图像","候选","原型","素材源","参考图","原画","字体","声音源"]

var db := LIBRARY.new()
var intake := preload("intake.gd").new()
var look: Dictionary
var pin: Dictionary
var selected := ""
var solo := ""
var pin_solo := ""
var icon_button := Button.new()
var view := STUDIO.new()
var compare := STUDIO.new()
var gallery := ItemList.new()
var kind := OptionButton.new()
var query := LineEdit.new()
var star_filter := CheckButton.new()
var info := RichTextLabel.new()
var title := Label.new()
var status := Label.new()
var note := LineEdit.new()
var star := Button.new()
var history := OptionButton.new()
var action := OptionButton.new()
var weapon := OptionButton.new()
var fx := OptionButton.new()
var sound := OptionButton.new()
var monster := OptionButton.new()
var location := OptionButton.new()
var finish := OptionButton.new()
var light := OptionButton.new()
var paving := CheckBox.new()
var units := OptionButton.new()
var timeline := HSlider.new()
var frame := Label.new()
var play := Button.new()
var compare_toggle := CheckButton.new()
var image_view := TextureRect.new()
var image_cache: Texture2D
var image_size := OptionButton.new()
var audio := AudioStreamPlayer.new()
var speed := 1.0
var playing := true
var clock := 0.0
var heading := Label.new()
var count := Label.new()
var gear := Button.new()
var version_name := LineEdit.new()
var perf := Label.new()
var panels := HBoxContainer.new()
var stage_box := VBoxContainer.new()
var tag := OptionButton.new()


func _ready() -> void:
	get_window().title = "烬月   /   美术工坊"
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	get_window().min_size = Vector2i(1040,660)
	_style()
	if "--test" in OS.get_cmdline_user_args():
		db.home = db.folder+"test-"+str(OS.get_process_id())+"/"
	if not db.open():
		_label(self,"工坊索引尚未构建。请在仓库根目录运行 make art-prepare 后重新打开。",GOLD)
		return
	add_child(audio)
	audio.volume_db = -8
	var bg := ColorRect.new()
	bg.color = INK
	add_child(bg)
	bg.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var main := VBoxContainer.new()
	add_child(main)
	main.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	main.offset_left = 14
	main.offset_right = -14
	main.offset_top = 10
	main.offset_bottom = -8
	var top := _row(main)
	_label(top,"烬 月    /    美 术 工 坊    ",GOLD,19)
	_button(top,"素材入库",intake.open)
	_space(top)
	for item in db.looks:
		_button(top,item.name,load_look.bind(item))
	_space(top)
	version_name.placeholder_text = "版本名"
	version_name.custom_minimum_size.x = 110
	top.add_child(version_name)
	_button(top,"保存版本",_save)
	top.add_child(history)
	history.custom_minimum_size.x = 126
	history.fit_to_longest_item = false
	history.item_selected.connect(_restore)
	_history()
	main.add_child(HSeparator.new())
	main.add_child(panels)
	panels.size_flags_vertical = SIZE_EXPAND_FILL
	_browser()
	_center()
	_inspector()
	var foot := _row(main)
	foot.add_child(status)
	status.size_flags_horizontal = SIZE_EXPAND_FILL
	status.clip_text = true
	status.modulate = GOLD
	foot.add_child(perf)
	perf.modulate = DIM
	intake.repo = db.repo
	intake.dry_run = "--test" in OS.get_cmdline_user_args()
	add_child(intake)
	intake.indexed.connect(_indexed)
	load_look(db.looks[0])
	_filter()
	query.grab_focus()


func _indexed(id: String) -> void:
	if not db.open() or not db.rows.has(id):
		status.text = "索引读取失败，请执行 make art-index 后重新打开"
		return
	kind.select(0)
	tag.select(0)
	star_filter.set_pressed_no_signal(false)
	query.text = id
	_filter()
	select_asset(id)
	status.text = "已登记候选  ·  "+id


func _style() -> void:
	theme = Theme.new()
	theme.default_font_size = 14
	for type in ["Button","OptionButton","LineEdit","ItemList","PopupMenu","CheckBox","CheckButton","Label","RichTextLabel"]:
		theme.set_color("font_color",type,PAPER)
		theme.set_color("font_hover_color",type,GOLD)
		theme.set_color("font_focus_color",type,GOLD)
		theme.set_color("font_selected_color",type,GOLD)
		theme.set_color("default_color",type,PAPER)
		if type in ["Label","CheckBox","CheckButton","RichTextLabel"]:
			continue
		for state in ["normal","hover","pressed","selected","selected_focus","panel","focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("202c39") if state in ["normal","panel"] else Color("3a4a5b")
			box.set_corner_radius_all(4)
			box.set_content_margin_all(6)
			if state in ["selected","selected_focus","focus"]:
				box.border_color = GOLD
				box.set_border_width_all(1)
			if state == "focus":
				box.draw_center = false
			theme.set_stylebox(state,type,box)
	for type in ["VBoxContainer","HBoxContainer"]:
		theme.set_constant("separation",type,8)


func _row(parent: Node) -> HBoxContainer:
	var box := HBoxContainer.new()
	parent.add_child(box)
	return box


func _label(parent: Node, text: String, color := PAPER, font := 14) -> Label:
	var node := Label.new()
	node.text = text
	node.add_theme_color_override("font_color",color)
	node.add_theme_font_size_override("font_size",font)
	parent.add_child(node)
	return node


func _button(parent: Node, text: String, callback: Callable) -> Button:
	var node := Button.new()
	node.text = text
	node.pressed.connect(callback)
	parent.add_child(node)
	return node


func _space(parent: Node) -> void:
	var node := Control.new()
	node.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(node)


func _options(parent: Node, node: OptionButton, labels: Array, callback: Callable) -> void:
	parent.add_child(node)
	for entry in labels:
		node.add_item(entry)
	node.item_selected.connect(callback)


func _browser() -> void:
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 264
	panels.add_child(side)
	var header := _row(side)
	_label(header,"资产库",GOLD,17)
	_space(header)
	header.add_child(count)
	star_filter.text = "收藏"
	header.add_child(star_filter)
	star_filter.toggled.connect(_filter)
	query.placeholder_text = "搜索名称、ID、标签或授权"
	query.clear_button_enabled = true
	side.add_child(query)
	query.text_changed.connect(_filter)
	var filters := _row(side)
	_options(filters,kind,["全部分类"]+KINDS,_filter)
	kind.size_flags_horizontal = SIZE_EXPAND_FILL
	_options(filters,tag,["全部标签","pending","candidate","VFX","albedo","orm","weapon_r","AI"],_filter)
	kind.select(1)
	side.add_child(gallery)
	gallery.size_flags_vertical = SIZE_EXPAND_FILL
	gallery.icon_mode = ItemList.ICON_MODE_TOP
	gallery.fixed_icon_size = Vector2i(99,99)
	gallery.fixed_column_width = 116
	gallery.max_columns = 2
	gallery.max_text_lines = 2
	gallery.add_theme_constant_override("v_separation",12)
	gallery.item_selected.connect(func(i): select_asset(gallery.get_item_metadata(i)))
	var tools := _row(side)
	tools.add_child(star)
	star.pressed.connect(func(): _mark(not db.marks.get(selected,{}).get("star",false)))
	tools.add_child(note)
	note.size_flags_horizontal = SIZE_EXPAND_FILL
	note.placeholder_text = "标记 / 备注"
	note.text_submitted.connect(func(_s): _mark(db.marks.get(selected,{}).get("star",false)))
	_button(tools,"标记",func(): _mark(db.marks.get(selected,{}).get("star",false)))


func _center() -> void:
	panels.add_child(stage_box)
	stage_box.size_flags_horizontal = SIZE_EXPAND_FILL
	var head := _row(stage_box)
	head.add_child(heading)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.clip_text = true
	heading.modulate = GOLD
	_button(head,"固定 A",_pin)
	compare_toggle.text = "A/B"
	compare_toggle.disabled = true
	head.add_child(compare_toggle)
	compare_toggle.toggled.connect(func(_on): _rebuild())
	_button(head,"单件",_isolate)
	_button(head,"组合",_compose)
	_button(head,"复位",_reset)
	var scene := _row(stage_box)
	scene.size_flags_vertical = SIZE_EXPAND_FILL
	for v in [compare,view]:
		scene.add_child(v)
		v.gui_input.connect(_orbit)
	scene.add_child(image_view)
	image_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image_view.size_flags_horizontal = SIZE_EXPAND_FILL
	image_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image_view.hide()
	var controls := _row(stage_box)
	controls.add_child(play)
	play.text = "暂停"
	play.pressed.connect(_play)
	_button(controls,"− 帧",_step.bind(-1))
	_button(controls,"+ 帧",_step.bind(1))
	timeline.step = 0.001
	timeline.size_flags_horizontal = SIZE_EXPAND_FILL
	controls.add_child(timeline)
	timeline.value_changed.connect(func(t): _seek(t,false))
	controls.add_child(frame)
	frame.custom_minimum_size.x = 74
	_options(controls,OptionButton.new(),["1×","0.25×","0.5×","1.5×","2×"],func(i): speed = [1.0,0.25,0.5,1.5,2.0][i])
	_options(controls,image_size,["适应","原尺寸","24 px","48 px"],_resize_image)
	image_size.hide()
	var bar := _row(stage_box)
	_options(bar,light,["暖光棚","冷月光","炉火"],func(i): look.light=i; _rebuild())
	_options(bar,finish,["原材质","黄铜","霜钢"],func(i): look.finish=i; _rebuild())
	_space(bar)
	_button(bar,"俯视",func(): view.pitch=deg_to_rad(56); view.yaw=deg_to_rad(145); _sync())
	bar.add_child(icon_button)
	icon_button.text = "用作武器图标"
	icon_button.pressed.connect(_use_icon)
	_button(bar,"试听",_listen)
	_button(bar,"截图",_shot)


func _field(parent: Node, label: String, control: OptionButton, kinds: Array, key: String) -> void:
	var box := _row(parent)
	_label(box,label,DIM).custom_minimum_size.x = 38
	box.add_child(control)
	control.size_flags_horizontal = SIZE_EXPAND_FILL
	control.fit_to_longest_item = false
	if key in ["weapon","fx","sound"]:
		control.add_item("无")
		control.set_item_metadata(0,"")
	for row: Dictionary in db.rows.values():
		if row.kind in kinds:
			control.add_item(row.name)
			control.set_item_metadata(control.item_count-1,row.id)
	control.item_selected.connect(func(i):
		look[key] = control.get_item_metadata(i)
		_compose())


func _inspector() -> void:
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 273
	panels.add_child(side)
	_label(side,"外显与动作",GOLD,17)
	_field(side,"武器",weapon,["武器"],"weapon")
	side.add_child(gear)
	gear.clip_text = true
	gear.pressed.connect(func(): look.gear=[]; _compose())
	_field(side,"动作",action,[],"action")
	_field(side,"招式",fx,["技能"],"fx")
	_field(side,"声音",sound,["音效","环境音","音乐"],"sound")
	_field(side,"对手",monster,["怪物","首领"],"monster")
	_field(side,"场景",location,["地图"],"map")
	var launch := _row(side)
	_options(launch,units,["试战","50 人","100 人","联机"],func(_i): pass)
	paving.text = "试场"
	launch.add_child(paving)
	paving.toggled.connect(func(on): look.floor=on)
	_button(launch,"进入实景",_launch)
	side.add_child(HSeparator.new())
	side.add_child(title)
	title.modulate = GOLD
	title.clip_text = true
	side.add_child(info)
	info.size_flags_vertical = SIZE_EXPAND_FILL
	info.selection_enabled = true
	info.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	info.add_theme_font_size_override("normal_font_size",13)
	info.add_theme_color_override("default_color",DIM)


func _filter(_value = null) -> void:
	gallery.clear()
	var search := query.text + (" "+tag.text if tag.selected > 0 else "")
	var keys := db.search(kind.text if kind.selected else "",search,star_filter.button_pressed)
	count.text = str(keys.size())
	for key in keys:
		var row: Dictionary = db.rows[key]
		var i := gallery.add_item(("★ " if db.marks.get(key,{}).get("star",false) else "")+row.name,db.thumb(row))
		gallery.set_item_metadata(i,key)
		gallery.set_item_tooltip(i,row.kind+"  /  "+row.name+"\n"+key)
		if key == selected:
			gallery.select(i)


func load_look(value: Dictionary) -> void:
	look = value.duplicate(true)
	version_name.text = look.name
	_inspect(look.actor)
	_compose()
	_filter()
	status.text = "拖动旋转  ·  滚轮缩放  ·  选择防具替换同槽，再点卸下  ·  仅本机候选"


func _compose() -> void:
	if solo:
		_reset()
	solo = ""
	action.clear()
	for clip in db.rows[look.actor].actions:
		action.add_item(clip)
		action.set_item_metadata(action.item_count-1,clip)
	for pair in [[weapon,"weapon"],[action,"action"],[fx,"fx"],[sound,"sound"],[monster,"monster"],[location,"map"]]:
		var picker: OptionButton = pair[0]
		for i in picker.item_count:
			if picker.get_item_metadata(i)==look[pair[1]]:
				picker.select(i)
				break
	light.select(int(look.light))
	finish.select(int(look.finish))
	paving.set_pressed_no_signal(look.floor)
	var names := []
	for key in look.gear:
		names.append(db.rows[key].name)
	gear.text = "卸下  /  "+" · ".join(names) if names else "从资产库选取防具"
	gear.tooltip_text = gear.text
	_rebuild()


func _use_icon() -> void:
	if selected == look.get("icon",""):
		look.erase("icon")
		status.text = "恢复武器原图标"
	else:
		look.icon = selected
		status.text = "已用作试场武器图标  ·  打开行囊查看"
	_rebuild()


func _isolate() -> void:
	if db.rows[selected].path.ends_with(".glb"):
		solo = selected
		if db.rows[selected].kind == "武器":
			view.yaw = -1.25
		_rebuild()
	else:
		status.text = "请选择模型、武器、防具或地图分件"


func _inspect(id: String) -> void:
	selected = id
	var row: Dictionary = db.rows[id]
	title.text = row.kind + "    /    " + row.name
	note.text = db.marks.get(id,{}).get("note","")
	star.text = "★" if db.marks.get(id,{}).get("star",false) else "☆"
	var lines := [id, row.role+"    /    "+row.tier+"    /    "+" · ".join(row.tags.slice(0,2)), "v%d   ·   %s   ·   %s" % [row.version,row.quality,String.humanize_size(row.bytes)], "SHA-256   "+row.sha.left(16)]
	for lod in row.get("lod",[]):
		lines.append("LOD%d    %d 三角面" % [lod.level,lod.triangles])
	for key in ["materials","bones","seconds","slot","lighting","same"]:
		if row.get(key):
			lines.append(key+"   "+str(row[key]))
	lines.append_array(["","来源与授权",row.source,row.rights,row.get("generator",""),row.path])
	if row.has("provenance"):
		lines.append(row.provenance.get("restrictions",""))
	lines.append("\n依赖  ·  %d"%row.deps.size())
	lines.append_array(row.deps)
	lines.append("\n引用位置  ·  %d"%row.refs.size())
	lines.append_array(row.refs)
	info.text = "\n".join(lines)
	info.scroll_to_line(0)


func select_asset(id: String) -> void:
	_inspect(id)
	var row: Dictionary = db.rows[id]
	var extension: String = row.path.get_extension()
	if row.kind in ["素材源","参考图","原画","字体","声音源"] and not extension in ["png","jpg","webp","glb"]:
		if extension == "wav":
			audio.stream = AudioStreamWAV.load_from_file(db.repo.path_join(row.path))
			if audio.stream:
				audio.play()
		elif id=="font.combat":
			info.text += "\n\n守夜人  Lv.28  +1,870   余烬月城"
		status.text = "来源与使用条件见右栏  ·  "+row.source
		return
	match row.kind:
		"角色": look.actor = id
		"武器": look.weapon = id
		"防具":
			var equipped: bool = id in look.gear
			look.gear = look.gear.filter(func(k): return db.rows[k].slot != row.slot)
			if not equipped:
				look.gear.append(id)
		"技能":
			look.fx = id
			look.action = id.replace(".","_")
		"音效","音乐","环境音":
			audio.stop()
			look.sound = id
			_listen()
		"动作":
			if db.rows[row.owner].kind == "角色":
				look.actor = row.owner
				look.action = row.action
			else:
				solo = id
				_rebuild()
				return
		"光照","地图","地图组件","植被":
			look.map = row.get("owner",id)
			location.select(_index(location,look.map))
			solo = id
			view.pitch = 0.97
			_rebuild()
			return
		"界面": _launch(); return
		"Shader":
			status.text = "着色器源码可在右栏选取。进入实景查看运行效果。"
			info.text += "\n\n"+FileAccess.get_file_as_string(row.path)
			return
		_:
			if row.kind in ["怪物","首领"]:
				look.monster = id
				monster.select(_index(monster,id))
			solo = id
			_rebuild()
			return
	_compose()


func _index(picker: OptionButton, key: String) -> int:
	for i in picker.item_count:
		if picker.get_item_metadata(i)==key:
			return i
	return -1


func _rebuild() -> void:
	var row: Dictionary = db.rows[solo if solo else look.actor]
	var show_image: bool = row.path.get_extension() in ["png","svg","jpg","webp"]
	image_view.visible = show_image
	image_size.visible = show_image
	view.visible = not show_image
	compare.visible = compare_toggle.button_pressed and not show_image and pin_solo.is_empty() == solo.is_empty()
	icon_button.visible = row.kind in ["物品","图标"]
	icon_button.text = "恢复原图标" if look.get("icon","")==selected else "用作武器图标"
	heading.text = row.name if solo else db.rows[look.actor].name+"   /   "+look.action
	if show_image:
		image_cache = db.texture(row)
		image_view.texture = image_cache
		_resize_image(image_size.selected)
		view.sound.stop()
		return
	view.setup(look,db.rows,db.entries,solo)
	if compare.visible:
		var reference := pin.duplicate(true)
		reference.light = look.light
		compare.setup(reference,db.rows,db.entries,pin_solo)
		if pin_solo:
			var span := maxf(view.span,compare.span)
			view.span = span
			compare.span = span
			heading.text = "左  "+db.rows[pin_solo].name+"     /     右  "+row.name
		else:
			heading.text = "左  "+pin.name+"     /     右  "+look.name
	_sync()
	timeline.max_value = view.duration
	_seek(0.0,false)


func _resize_image(i: int) -> void:
	if not image_view.texture:
		return
	var tex := image_cache
	if i >= 2:
		var img := tex.get_image()
		var n := 24 if i==2 else 48
		img.resize(n,n,Image.INTERPOLATE_LANCZOS)
		tex = ImageTexture.create_from_image(img)
	image_view.texture = tex
	image_view.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED if i else TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image_view.clip_contents = true


func _pin() -> void:
	pin = look.duplicate(true)
	pin_solo = solo if view.visible else ""
	compare_toggle.disabled = false
	compare_toggle.set_pressed_no_signal(true)
	if pin_solo:
		_rebuild()
	else:
		_compose()


func _orbit(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		view.yaw += event.relative.x*0.012
		view.pitch = clampf(view.pitch+event.relative.y*0.009,-1.35,1.52)
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			view.zoom = clampf(view.zoom*(0.88 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1.14),0.075,4.0)
	_sync()


func _reset() -> void:
	view.pitch = 0.22
	view.yaw = 0.52
	view.zoom = 1.0
	_sync()


func _sync() -> void:
	view.orbit()
	if compare.visible:
		compare.yaw = view.yaw
		compare.pitch = view.pitch
		compare.zoom = view.zoom
		compare.orbit()


func _play() -> void:
	playing = not playing
	play.text = "暂停" if playing else "播放"
	if not playing:
		view.sound.stop()


func _step(direction: int) -> void:
	if playing:
		_play()
	_seek(clampf(clock+direction/30.0,0.0,view.duration),false)


func _seek(time: float, audible: bool) -> void:
	clock = time
	timeline.set_value_no_signal(clock)
	frame.text = "%02d / %02d f" % [roundi(clock*30),roundi(view.duration*30)]
	view.seek(clock,audible)
	if compare.visible:
		compare.seek(clock,false)


func _process(delta: float) -> void:
	if not selected:
		return
	if playing and view.visible and view.world:
		_seek(fmod(clock+delta*speed,view.duration),not solo and not audio.playing)
	perf.text = "%d FPS   /   %d calls   /   %s" % [Engine.get_frames_per_second(),Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),String.humanize_size(OS.get_static_memory_usage())]


func _listen() -> void:
	if audio.playing:
		audio.stop()
		return
	if look.sound:
		audio.stream = load(db.rows[look.sound].path)
		audio.play()


func _mark(on: bool) -> void:
	if db.mark(selected,note.text,on):
		_inspect(selected)
		_filter()
		status.text = "已记录  ·  "+selected
	else:
		status.text = "写入失败，请检查用户目录权限"


func _history() -> void:
	history.clear()
	history.add_item("恢复历史")
	for item in db.history:
		history.add_item(item.stamp+"  "+item.look.name)


func _save() -> void:
	if version_name.text.strip_edges():
		look.name = version_name.text.strip_edges()
	var id := db.save(look,{"solo":solo,"yaw":view.yaw,"pitch":view.pitch,"zoom":view.zoom,
		"clock":clock,"playing":playing,"image_size":image_size.selected})
	status.text = "已保存  ·  "+look.name if id else "保存失败，检查槽位和用户目录权限"
	_history()


func _restore(index: int) -> void:
	if index > 0 and index <= db.history.size():
		var record: Dictionary = db.history[index-1]
		load_look(record.look)
		var framing: Variant = record.get("framing",{})
		if framing is Dictionary:
			_restore_view(framing)
		status.text = "已恢复  ·  "+record.stamp
		for key in record.get("hashes",{}):
			if db.rows.get(key,{}).get("sha") != record.hashes[key]:
				status.text = "组合已恢复，但文件已换版  ·  "+key
				break
	history.select(0)


func _restore_view(framing: Dictionary) -> void:
	for key in ["yaw","pitch","zoom","clock","image_size"]:
		if typeof(framing.get(key)) not in [TYPE_FLOAT,TYPE_INT] or not is_finite(framing[key]):
			return
	var key: Variant = framing.get("solo")
	if db.rows.has(key) and db.rows[key].path.get_extension() in ["glb","svg","png","jpg","webp"]:
		solo = key
		_inspect(solo)
		image_size.select(clampi(int(framing.image_size),0,3))
		_rebuild()
		_filter()
	view.yaw = framing.yaw
	view.pitch = clampf(framing.pitch,-1.35,1.52)
	view.zoom = clampf(framing.zoom,0.075,4.0)
	_sync()
	if framing.get("playing") is bool and playing != framing.playing:
		_play()
	_seek(clampf(framing.clock,0.0,view.duration),false)


func _launch() -> void:
	if units.selected == 3 and not selected.begins_with("ui."):
		var repo := ProjectSettings.globalize_path("res://").path_join("../../").simplify_path()
		if not FileAccess.file_exists(repo.path_join("build/bin/mini-legend-server")):
			status.text = "请先运行 make server-build"
			return
		var child := OS.create_process(repo.path_join(".venv/bin/python"),[repo.path_join("tools/atelier/live.py"),
			"--godot",OS.get_executable_path(),"--look",JSON.stringify(look)])
		status.text = "本地 Go 边关  ·  初始武器 / 角色 / 同源怪物 / 命中音" if child>0 else "联机试装启动失败"
		return
	var args := ["--path",ProjectSettings.globalize_path("res://"),"--script","res://addons/art_atelier/field.gd","--",
		"--look="+JSON.stringify(look),"--units="+str([3,50,100,3][units.selected])]
	if selected.begins_with("ui."):
		args.append("--panel="+selected)
	elif icon_button.visible and look.has("icon"):
		args.append("--panel=ui.combat_bag")
	var pid := OS.create_process(OS.get_executable_path(),args)
	status.text = "WASD 移动   /   空格出招   /   G 地面   /   Esc 退出" if pid>0 else "现场启动失败"


func _shot() -> void:
	await RenderingServer.frame_post_draw
	var file := db.folder+"review-%d.png"%int(Time.get_unix_time_from_system()*1000)
	status.text = file if get_viewport().get_texture().get_image().save_png(file)==OK else "截图写入失败"
