extends RefCounted

const SHEET = preload("res://combat/moon/hud.png")
const WINDOW = preload("res://combat/moon_window.gd")
const UI = preload("res://combat/combat_ui.gd")
const INK := Color("#091529f4")
const GOLD := Color("#f3d398")
const LINE := Color("#b39969")
const WHITE := Color("#fff0d8")
const JADE := Color("#92ebcd")
const CENTER := HORIZONTAL_ALIGNMENT_CENTER
const ATLAS := ["人物","月","猎犬","魔物","角色","背包","技能","任务","队伍","行会","社交","邮件","活动","赛季","商城","地图"]
const MENU := ["角色","背包","技能","任务","队伍","行会","社交","邮件","活动","赛季","商城","地图","攻击模式","属性","设置","界面布局"]
const GLYPHS := {"菜单":"grid","攻击模式":"auto","属性":"badge","设置":"gear","界面布局":"grid"}
var page := ""
var trail := Vector2.ZERO
var editor: LineEdit
var channel := "附近"
var shortcuts: Array = []
var replace_slot := -1
var history: Array[String] = []
var history_width := 0.0
var history_count := -1

func wrapped_messages(h, width: float) -> Array[String]:
	if history_width != width or history_count != h.messages.size():
		history.clear()
		history_width = width
		history_count = h.messages.size()
		for msg in h.messages:
			history.append_array(h._wrap_dialogue(msg,h._fonts[400],13,width,12))
	return history


func icon(h, key: String, box: Rect2) -> void:
	var i := ATLAS.find(key)
	if i < 0:
		UI.glyph(h, GLYPHS.get(key, key), box, GOLD)
		return
	var cell := Vector2(SHEET.get_size()) / 4.0
	var src := Rect2(Vector2(i % 4, floori(i / 4.0)) * cell, cell)
	if i >= 8:
		src.position.y -= 9 if i < 12 else 23
		src.size.y += 23 if i >= 12 else -22
	h.draw_texture_rect_region(SHEET, box, src)

func tick(h, delta: float) -> void:
	if shortcuts.is_empty():
		shortcuts = h.TOP_ENTRIES.duplicate()
		var cfg := ConfigFile.new()
		if cfg.load("user://moon_hud.cfg") == OK:
			h.screen_shake = cfg.get_value("hud","shake",h.screen_shake)
			h.reduce_flash = cfg.get_value("hud","flash",h.reduce_flash)
			var saved = cfg.get_value("hud", "shortcuts", [])
			if saved is Array and saved.size() == 4:
				for i in 4:
					if saved[i] in MENU:
						shortcuts[i] = saved[i]
	if editor != null:
		var drawer := panel(h)
		editor.position = Vector2(drawer.position.x+62,drawer.end.y-49)
		editor.size = Vector2(drawer.size.x-124,36)
	if opened() and (not h.online or not h.self_alive or h.bag_open() or h.map_open()):
		show_page(h, "")
	var now := Vector2(h.self_hp / maxf(1, h.self_max_hp), h.self_mp / maxf(1, h.self_max_mp))
	trail = now if h.reduce_flash or not h.has_self else trail.move_toward(now, delta * 0.58)

func plate(h, rect: Rect2, fill: Color, edge: Color, radius: int, border: int, shadow := true) -> void:
	h.draw_style_box(h._style(fill, edge, radius, border, shadow), rect)

func gauge(h, r: Rect2, ratio: float, tint: Color, lag := 0.0) -> void:
	plate(h,r, Color("#060c18"), LINE, 7, 1, false)
	var well := r.grow(-1.5)
	var fill := well
	if lag > ratio:
		fill.size.x *= minf(1, lag)
		plate(h,fill, tint.lightened(0.33), Color.TRANSPARENT, 5, 0, false)
	fill.size.x = well.size.x * clampf(ratio, 0, 1)
	if fill.size.x < 1:
		return
	plate(h,fill, tint, Color.TRANSPARENT, 5, 0, false)
	if fill.size.x > 9:
		h.draw_line(fill.position + Vector2(4, 1.5), Vector2(fill.end.x-4, fill.position.y+1.5), tint.lightened(0.52), 1, true)
		h.draw_circle(Vector2(fill.end.x-3, fill.get_center().y), 2, tint.lightened(0.7), true, -1, true)

func footer(h, r: Rect2) -> void:
	plate(h,r, INK, LINE, 22, 1)
	plate(h,r.grow(-3), Color.TRANSPARENT, Color("#635942"), 19, 1, false)
	var p := r.position
	icon(h, "月", Rect2(p+Vector2(6,4), Vector2(55,55)))
	plate(h,Rect2(p+Vector2(20,43), Vector2(28,23)), INK, GOLD, 11, 1, false)
	h._text(13, p+Vector2(20,59), str(h.self_level), WHITE, CENTER, 28)
	var width := r.size.x - 345
	var bar := Rect2(p+Vector2(64,9), Vector2(width,15))
	gauge(h, bar, float(h.self_hp)/maxi(1,h.self_max_hp), Color("#b82036"), trail.x)
	h._text(11, bar.position+Vector2(0,11.5), "%d / %d" % [h.self_hp,h.self_max_hp], WHITE, CENTER,width,true,2)
	bar.position.y += 19
	gauge(h, bar, float(h.self_mp)/maxi(1,h.self_max_mp), Color("#2066b1"), trail.y)
	h._text(11, bar.position+Vector2(0,11.5), "%d / %d" % [h.self_mp,h.self_max_mp], WHITE, CENTER,width,true,2)
	var moon_max := maxi(1, h.self_moonlight_max)
	if h.self_moonlight_max > 0:
		var moon_bar := Rect2(p+Vector2(65,45), Vector2(width-70,4))
		h.draw_rect(moon_bar, Color("#16152a"))
		var moon_ratio := clampf(float(h.self_moonlight)/float(moon_max), 0.0, 1.0)
		if moon_ratio > 0.0:
			h.draw_rect(Rect2(moon_bar.position, Vector2(moon_bar.size.x*moon_ratio,4)),
				Color("#c9b4ff") if h.self_moonlight >= 50 else Color("#7669b8"))
		h._text(9, Vector2(moon_bar.position.x, moon_bar.position.y+3.0),
			"月辉 %d/%d%s" % [h.self_moonlight, moon_max, "  [V] 解放" if h.self_moonlight >= 50 else ""],
			WHITE if h.self_moonlight >= 50 else Color("#9d94c4"), HORIZONTAL_ALIGNMENT_RIGHT, moon_bar.size.x, true, 2)
	var xp := clampf(float(h.self_xp)/maxi(1,h.self_xp_next),0,1)
	if h.has_growth and h.self_xp_next <= 0:
		xp = 1
	var line := Rect2(p+Vector2(65,52), Vector2(width-70,4))
	h.draw_rect(line, Color("#403828"))
	h.draw_rect(Rect2(line.position, Vector2(line.size.x*xp,4)), GOLD)
	for i in range(1,10):
		h.draw_rect(Rect2(line.position+Vector2(i*line.size.x/10,0),Vector2(1,4)),INK)
	h._text(10, line.end+Vector2(2,2), "EXP  MAX" if xp==1 else "EXP %.1f%%" % (xp*100), GOLD,CENTER,68)
	h.draw_line(p+Vector2(width+70,12), p+Vector2(width+70,56),LINE)
	h.draw_texture_rect_region(WINDOW.TRIM, Rect2(p+Vector2(5,45),Vector2(20,12)),Rect2(129,26,69,30))

func identity(h) -> void:
	plate(h,Rect2(15,0,230,69),Color("#071326a8"),Color.TRANSPARENT,15,0,false)
	icon(h,"人物",Rect2(0,0,65,65))
	h._text(14,Vector2(69,19),h.self_name,WHITE,HORIZONTAL_ALIGNMENT_LEFT,102,true,2)
	var free: bool = h.self_pk_mode == "free"
	plate(h,Rect2(173,0,68,26),INK,LINE,12,1,false)
	h._text(12,Vector2(173,18),"自由 ▾" if free else "和平 ▾",h.RED_LIGHT if free else GOLD,CENTER,68)
	h.draw_line(Vector2(68,27),Vector2(236,27),LINE)
	var states := [["shield","安全" if h.in_safe_zone else "野外"],["auto","自动" if h.auto_active else "手动"]]
	for buff in h.self_buffs:
		states.append(["flare","%ds" % ceili(float(buff.remaining_ticks)/20)])
	if h._event_bonus_percent() > 0:
		states.append(["gem","+%d%%" % h._event_bonus_percent()])
	for i in mini(5,states.size()):
		var p := Vector2(72+i*34,32)
		plate(h,Rect2(p,Vector2(21,21)),INK,LINE,4,1,false)
		UI.glyph(h,states[i][0],Rect2(p+Vector2(2,2),Vector2(17,17)),JADE if i%2==0 else GOLD)
		h._text(10,p+Vector2(-6,33),"+%d" % (states.size()-4) if i==4 and states.size()>5 else states[i][1],WHITE,CENTER,33,false,2)

func target(h, r: Rect2) -> void:
	var t: Dictionary = h.target_view
	var p := r.position
	var warning := int(t.get("warning",0))
	var enraged := bool(t.get("enraged",false))
	plate(h,r,Color("#210d16dc") if enraged else Color("#061021ce"),
		Color("#7e3039") if enraged else Color.TRANSPARENT,15,1 if enraged else 0,false)
	icon(h,"猎犬" if "hound" in str(t.get("asset","")) else "魔物",Rect2(p,Vector2(44,44)))
	h._text(13,p+Vector2(47,16),str(t.get("name","魔物")),
		h.RED_LIGHT if enraged else GOLD,HORIZONTAL_ALIGNMENT_LEFT,132,true,2)
	if enraged:
		# Keep long sovereign names intact and move the phase marker into its
		# own badge. Appending it to the name overflowed at 960x540.
		plate(h,Rect2(p+Vector2(183,3),Vector2(39,16)),Color("#591b25"),Color("#e36d72"),5,1,false)
		h._text(10,p+Vector2(183,14),"狂怒",h.RED_LIGHT,CENTER,39,true,2)
	else:
		h._text(11,p+Vector2(166,16),"%.1fm" % float(t.get("distance",0)),WHITE,HORIZONTAL_ALIGNMENT_RIGHT,55,false,2)
	var bar := Rect2(p+Vector2(46,21),Vector2(177,15))
	gauge(h,bar,float(t.hp)/maxi(1,t.max_hp),h.RED_LIGHT if enraged else h.RED)
	h._text(11,bar.position+Vector2(0,11),"%d / %d" % [t.hp,t.max_hp],WHITE,CENTER,177,true,2)
	var poise_max := int(t.get("poise_max",0))
	var broken := int(t.get("broken",0))
	if poise_max > 0 or broken > 0:
		var poise_bar := Rect2(p+Vector2(46,38), Vector2(177,5))
		plate(h,poise_bar,Color("#060c18"),LINE,3,1,false)
		if broken > 0:
			plate(h,poise_bar.grow(-1),Color("#ffd27a"),Color.TRANSPARENT,2,0,false)
			h._text(10,p+Vector2(146,16),"失衡",Color("#ffd27a"),HORIZONTAL_ALIGNMENT_RIGHT,75,true,2)
		else:
			var poise_ratio := clampf(float(t.get("poise",0))/float(poise_max),0.0,1.0)
			if poise_ratio > 0.01:
				plate(h,Rect2(poise_bar.position+Vector2(1,1),Vector2(175*poise_ratio,3)),Color("#c9a7ff"),Color.TRANSPARENT,2,0,false)
	if warning>0:
		bar.position.y += 25
		gauge(h,bar,1.0-float(warning)/maxi(warning,t.get("warning_total",warning)),Color("#c4842a"))
		h._text(11,bar.position+Vector2(0,11),"%s  %.1fs" % [t.get("dodge_hint","蓄力"),warning*0.05],WHITE,CENTER,177,true,2)

func hunt_summary(h) -> Dictionary:
	var raw: Variant = h.self_growth.get("hunt", {})
	if not raw is Dictionary or (raw as Dictionary).is_empty():
		return {}
	var hunt: Dictionary = raw
	var name := String(hunt.get("name", "首领铸品"))
	var marks := maxi(0, int(hunt.get("marks", 0)))
	var need := maxi(1, int(hunt.get("need", 1)))
	var complete := bool(hunt.get("complete", false))
	var kills_left := maxi(0, int(hunt.get("kills_left", 0)))
	var next_name := String(hunt.get("next_name", ""))
	var prerequisite := String(hunt.get("prerequisite_name", ""))
	var rank := String(hunt.get("rank", ""))
	var detail := "继续狩猎对应首领"
	if complete:
		if not next_name.is_empty():
			detail = "本阶已成·下一步：" + next_name
		elif rank == "exclusive":
			detail = "首领专属已铸成 · 此系圆满"
		else:
			detail = "本阶已铸成 · 此系圆满"
	elif not bool(hunt.get("unlocked", true)):
		detail = "Lv.%d 解锁 · 首领会掉落" % int(hunt.get("level_req", 1))
	elif not prerequisite.is_empty():
		detail = "先穿戴 %s 再升阶" % prerequisite
	elif kills_left > 0:
		if rank == "base":
			detail = "距印记兑换 %d 次 · 普通掉落初铸" % kills_left
		elif bool(hunt.get("direct_drop", false)):
			detail = "距印记保底 %d 次·首领直掉已开启" % kills_left
		else:
			detail = "距印记保底 %d 次" % kills_left
	elif bool(hunt.get("can_exchange", false)):
		detail = "印记已足 · 可返回铸炉铸成"
	else:
		detail = "印记已足 · 返回铸炉升阶"
	return {
		"title": "◆ 猎约 · %s · %s" % [name, "已成" if complete else "%d/%d" % [marks, need]],
		"detail": h._upgrade_fit(detail, 31),
		"ratio": clampf(float(marks) / float(need), 0.0, 1.0),
		"complete": complete,
		"tint": JADE if complete else GOLD,
	}


func tracker_metrics(h, has_hunt: bool, has_quest: bool) -> Dictionary:
	if h._quest_collapsed:
		return {"height": 27.0, "hunt_y": 0.0, "hunt_bottom": 0.0}
	if h.party_tab:
		return {"height": 128.0, "hunt_y": 0.0, "hunt_bottom": 0.0}
	var stacked := has_hunt and has_quest
	var hunt_y := (100.0 if stacked else 49.0) if has_hunt else 0.0
	return {
		"height": 128.0 if stacked else 94.0,
		"hunt_y": hunt_y,
		"hunt_bottom": hunt_y + 27.0 if has_hunt else 0.0,
	}


func tracker(h,r: Rect2) -> void:
	var p := r.position
	var q: Dictionary = h._quest_def()
	var hunt := hunt_summary(h) if not h.party_tab else {}
	var has_hunt := not hunt.is_empty()
	var metrics := tracker_metrics(h, has_hunt, not q.is_empty())
	var panel_height := float(metrics["height"])
	plate(h,Rect2(p,Vector2(r.size.x,panel_height)),Color("#071326ae"),Color.TRANSPARENT,8,0,false)
	for i in 2:
		var active: bool = h.party_tab == (i==1)
		h._text(13,p+Vector2(i*72,18),["任务","队伍"][i],GOLD if active else WHITE,CENTER,72,false,2)
		if active:
			h.draw_line(p+Vector2(i*72+6,25),p+Vector2(i*72+66,25),GOLD,2)
	UI.glyph(h,"chevron",Rect2(p+Vector2(154,5),Vector2(17,17)),GOLD,PI if h._quest_collapsed else 0)
	if h._quest_collapsed:
		return
	if h.party_tab:
		if h.party.is_empty():
			h._text(12,p+Vector2(12,53),"查看组队邀请" if not h.invite.is_empty() else "＋  邀请附近玩家",JADE)
		for i in h.party.size():
			var member: Dictionary = h.party[i]
			var pos := p+Vector2(8,42+i*22)
			h._text(11,pos,("队长 · " if i==0 else "")+str(member.name),WHITE,HORIZONTAL_ALIGNMENT_LEFT,165,false,2)
			h.draw_rect(Rect2(pos+Vector2(0,3),Vector2(155,4)),INK)
			h.draw_rect(Rect2(pos+Vector2(0,3),Vector2(155*clampf(float(member.hp)/maxi(1,member.max_hp),0,1),4)),JADE)
		return
	if not q.is_empty():
		h._text(12,p+Vector2(10,46),"◇ "+str(q.get("title","暂无追踪任务")),GOLD,HORIZONTAL_ALIGNMENT_LEFT,172,true,2)
		var status: String = h.quest_state.get("status","available")
		var detail := "前往 " + str(h._giver_label(q))
		if status == "completed":
			detail = "契约已了"
		elif status == "active":
			detail = "返回复命"
			var progress: Array = h.quest_state.get("progress",[])
			for i in q.get("objectives",[]).size():
				var count := maxi(1,q.objectives[i].get("count",1))
				var n := int(progress[i]) if i < progress.size() else 0
				if n >= count: continue
				detail = "%s  %d/%d" % [q.objectives[i].get("label","进度"),n,count]
				h.draw_rect(Rect2(p+Vector2(14,81),Vector2(144,4)),INK)
				h.draw_rect(Rect2(p+Vector2(14,81),Vector2(144.0*n/count,4)),JADE)
				break
		h._text(12,p+Vector2(14,69),detail,WHITE,HORIZONTAL_ALIGNMENT_LEFT,166,false,2)
	elif h.quest_state.is_empty():
		h._text(12,p+Vector2(10,46),"◇ 暂无追踪任务",GOLD,HORIZONTAL_ALIGNMENT_LEFT,172,true,2)
	if not has_hunt:
		return
	var hunt_y := float(metrics["hunt_y"])
	var tint: Color = hunt.get("tint", GOLD)
	if not q.is_empty():
		h.draw_line(p+Vector2(10,89),p+Vector2(r.size.x-10,89),Color("#6c5a3f"),1.0)
	h._text(11,p+Vector2(10,hunt_y),String(hunt.get("title","")),tint,HORIZONTAL_ALIGNMENT_LEFT,168,true,2)
	h._text(10,p+Vector2(14,hunt_y+17.0),String(hunt.get("detail","")),WHITE,HORIZONTAL_ALIGNMENT_LEFT,162,false,2)
	var hunt_bar := Rect2(p+Vector2(14,hunt_y+24.0),Vector2(152,3))
	h.draw_rect(hunt_bar,INK)
	var ratio := clampf(float(hunt.get("ratio",0.0)),0.0,1.0)
	if ratio > 0.0:
		h.draw_rect(Rect2(hunt_bar.position,Vector2(hunt_bar.size.x*ratio,hunt_bar.size.y)),JADE if bool(hunt.get("complete",false)) else GOLD)

func chat(h,r: Rect2) -> void:
	plate(h,r,Color("#071326bb"),Color.TRANSPARENT,10,0,false)
	UI.glyph(h,"chat",Rect2(r.position+Vector2(4,5),Vector2(26,26)),GOLD)
	var rows: Array = ["【探索】"+h.map_name,"【守夜】"+h._hint_text()]
	rows.append_array(h.messages)
	for i in 2:
		h._text(11,r.position+Vector2(30,14+i*17),rows[i-2],JADE if i==0 else WHITE,HORIZONTAL_ALIGNMENT_LEFT,r.size.x-34,false,2)


func opened() -> bool:
	return not page.is_empty()

func panel(h) -> Rect2:
	var safe: Rect2 = h._safe_area().grow(-h.SAFE_MARGIN)
	var w := clampf(safe.size.x*0.34,316,410)
	return Rect2(safe.end.x-w,safe.position.y,w,minf(safe.size.y,570))

func press(h, point: Vector2, r: Dictionary, compact: bool) -> bool:
	if r.identity.has_point(point):
		show_page(h,"攻击模式" if point.x >= r.identity.position.x+173*r.header_scale else "角色")
	elif compact:
		return false
	elif r.quest_heading.has_point(point):
		var x: float = point.x-r.quest.position.x
		if x>=144: h._quest_collapsed = not h._quest_collapsed
		else:
			h.party_tab = x>=72
			h._quest_collapsed = false
	elif not h._quest_collapsed and r.quest.has_point(point):
		show_page(h,"队伍" if h.party_tab else "任务")
	elif r.chat.has_point(point):
		show_page(h,"聊天")
	elif not h.event_views.is_empty() and r.event.has_point(point):
		show_page(h,"活动")
	else:
		for i in r.nav_slots.size():
			if r.nav_slots[i].has_point(point):
				show_page(h, shortcuts[i] if not shortcuts.is_empty() else h.TOP_ENTRIES[i])
				return true
		return false
	h._play_ui("tap")
	return true

func show_page(h, key: String) -> void:
	if editor != null:
		editor.queue_free()
		editor = null
	h._reset_inputs()
	page = key
	replace_slot = -1
	match key:
		"角色","背包","属性":
			page = ""
			h._toggle_bag({"角色":"basic","背包":"bag","属性":"attributes"}[key])
		"地图":
			page = ""
			h._toggle_map()
		"聊天":
			editor = LineEdit.new()
			editor.max_length = 80
			editor.placeholder_text = "输入消息"
			editor.add_theme_font_size_override("font_size",14)
			h.add_child(editor)
			editor.text_submitted.connect(func(_value): send_chat(h))
			editor.grab_focus()
	h.queue_redraw()

func send_chat(h) -> void:
	if editor == null or editor.text.strip_edges().is_empty(): return
	h.social_requested.emit("party_chat" if channel=="队伍" else "chat",editor.text.strip_edges())
	editor.clear()

func input(h, e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		show_page(h,"")
	elif e is InputEventScreenTouch or (e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT):
		if editor != null and editor.get_rect().has_point(e.position): return
		if e.pressed: tap(h,e.position)
	else:
		return
	h.get_viewport().set_input_as_handled()

func entries(h) -> Array:
	var list := []
	match page:
		"攻击模式":
			list = [["和平 · 保护其他玩家","peace"],["自由 · 允许攻击其他玩家","free"]]
		"行会":
			for id in h.character_def.get("guilds",{}):
				var g: Dictionary = h.character_def.guilds[id]
				list.append([("退出 · " if id==h.self_guild else "加入 · ")+str(g.display_name),"guild","" if id==h.self_guild else id])
				list.append([g.get("perk",""),""])
		"活动":
			for ev in h.event_views:
				list.append(["%s   经验 +%d%%   %ds" % [ev.display_name,ev.xp_bonus_percent,ev.remaining_s],""])
			if list.is_empty(): list.append(["当前没有进行中的活动",""])
		"任务":
			var q: Dictionary = h._quest_def()
			list.append([q.get("title","暂无任务"),""])
			for obj in q.get("objectives",[]): list.append([obj.get("label",""),""])
			list.append(["追踪任务","track"])
		"技能":
			for i in 4:
				var id: String = h._quickbar_skill_id(i)
				list.append(["%d   %s" % [i+1,h._skill_definition(id).get("display_name","未装配")],""])
		"设置":
			list = [["屏幕震动   "+("开" if h.screen_shake else "关"),"shake"],["减少闪光   "+("开" if h.reduce_flash else "关"),"flash"],["精简界面","compact"],["新手战斗引导","onboarding"]]
		"队伍","社交":
			list.append(["打开聊天","chat"])
			if not h.party.is_empty():
				list.append(["离开队伍","leave"])
			if not h.invite.is_empty():
				list.append(["接受邀请 · "+str(h.invite.name),"accept",h.invite.id])
				list.append(["拒绝邀请","decline"])
			if h.party.is_empty() or (h.party[0].id==h.self_id and h.party.size()<4):
				for peer in h.remote_views:
					if h.party.any(func(m): return m.id==peer.id): continue
					list.append(["邀请 · "+str(peer.name),"invite",peer.id])
			if list.size()==1: list.append(["附近暂无其他玩家",""])
		"界面布局":
			for i in 4: list.append(["快捷入口 %d   %s" % [i+1,shortcuts[i]],"edit",i])
			list.append(["恢复默认","reset"])
	return list

func cell(r: Rect2,i: int) -> Rect2:
	var d := Vector2((r.size.x-24)/4,minf(83,(r.size.y-142)/4))
	return Rect2(r.position+Vector2(12,55)+Vector2(i%4,floori(i/4.0))*d,d)

func row(r: Rect2,i: int) -> Rect2:
	return Rect2(r.position+Vector2(16,60+i*43),Vector2(r.size.x-32,39))

func save_settings(h) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("hud","shortcuts",shortcuts.slice(0,4))
	cfg.set_value("hud","shake",h.screen_shake)
	cfg.set_value("hud","flash",h.reduce_flash)
	cfg.save("user://moon_hud.cfg")

func tap(h, point: Vector2) -> void:
	var r := panel(h)
	if not r.has_point(point) or point.y<r.position.y+48:
		show_page(h,"")
		return
	if page=="聊天":
		if point.y>r.end.y-55:
			if point.x>r.end.x-65: send_chat(h)
			elif point.x<r.position.x+65: channel = "队伍" if channel=="附近" else "附近"
		return
	if page=="菜单":
		for i in MENU.size():
			if not cell(r,i).has_point(point): continue
			var key: String = MENU[i]
			if key in ["商城","邮件","赛季"]: return
			if replace_slot >= 0:
				var prev := shortcuts.find(key)
				if prev>=0: shortcuts[prev] = shortcuts[replace_slot]
				shortcuts[replace_slot] = key
				save_settings(h)
				show_page(h,"界面布局")
			else: show_page(h,key)
			return
		if point.y>r.end.y-82: show_page(h,"界面布局")
		return
	var list := entries(h)
	for i in list.size():
		if row(r,i).end.y>r.end.y-6: break
		if not row(r,i).has_point(point): continue
		var item: Array = list[i]
		match item[1]:
			"peace","free": h.pk_requested.emit(item[1]=="free")
			"guild": h.guild_requested.emit(item[2])
			"invite","accept","leave","decline":
				h.social_requested.emit(item[1],item[2] if item.size()>2 else "")
				if item[1]!="invite": h.invite = {}
				h.party_tab = item[1]!="leave" and item[1]!="decline"
			"track":
				h.party_tab = false
				h._quest_collapsed = false
			"chat":
				show_page(h,"聊天")
				return
			"shake":
				h.screen_shake = not h.screen_shake
				save_settings(h)
				return
			"flash":
				h.reduce_flash = not h.reduce_flash
				save_settings(h)
				return
			"compact": h.toggle_compact()
			"onboarding":
				h.restart_onboarding()
				show_page(h,"")
				return
			"edit":
				show_page(h,"菜单")
				replace_slot = item[2]
				return
			"reset":
				shortcuts = h.TOP_ENTRIES.duplicate()
				save_settings(h)
				return
			_: return
		show_page(h,"")
		return

func paint(h) -> void:
	var r := panel(h)
	plate(h,r, INK, GOLD,18,1)
	plate(h,r.grow(-3),Color.TRANSPARENT,LINE,15,1,false)
	var w := r.size.x
	var p := r.position
	h.draw_texture_rect(WINDOW.PASS,Rect2(p+Vector2(6,r.size.y-116),Vector2(w-12,106)),false,Color(1,1,1,0.22))
	h.draw_texture_rect_region(WINDOW.TRIM,Rect2(p+Vector2(3,3),Vector2(66,36)),Rect2(1,1,120,63))
	h._text(19,p+Vector2(0,34),"◇   "+("选择快捷入口" if replace_slot>=0 else page)+"   ◇",WHITE,CENTER,w)
	h._text(22,p+Vector2(w-44,34),"×",GOLD,CENTER,36)
	h.draw_line(p+Vector2(14,48),p+Vector2(w-14,48),LINE)
	if page=="菜单":
		for i in MENU.size():
			var b := cell(r,i)
			var mid := b.get_center()
			var locked: bool = MENU[i] in ["商城","邮件","赛季"]
			icon(h,MENU[i],Rect2(mid-Vector2(18,27),Vector2(36,36)))
			h._text(13,Vector2(b.position.x,mid.y+25),MENU[i],WHITE,CENTER,b.size.x)
			if locked:
				h._flush_text()
				h.draw_rect(b, Color("#091529aa"))
		var edit := Rect2(r.get_center().x-72,r.end.y-76,144,36)
		plate(h,edit,Color("#174345"),JADE,8,1,false)
		h._text(14,edit.position+Vector2(0,23),"编辑快捷栏",WHITE,CENTER,144)
	elif page=="聊天":
		var lines := wrapped_messages(h,w-36)
		var limit := floori((r.size.y-126)/21)
		for i in mini(limit,lines.size()):
			h._text(13,p+Vector2(16,73+i*21),lines[maxi(0,lines.size()-limit)+i],WHITE,HORIZONTAL_ALIGNMENT_LEFT,w-32)
		
		h._text(13,Vector2(p.x+14,r.end.y-26),channel+" ▾",JADE)
		h._text(13,r.end-Vector2(48,26),"发送",GOLD)
	else:
		var list := entries(h)
		for i in list.size():
			var b := row(r,i)
			if b.end.y>r.end.y-6: break
			if list[i][1]!="": plate(h,b,Color("#15283f"),LINE,7,1,false)
			h._text(13,b.position+Vector2(4,24),str(list[i][0]),WHITE if list[i][1]!="" else JADE,CENTER,b.size.x-8)


