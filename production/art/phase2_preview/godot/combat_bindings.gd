extends "res://hud.gd"

# Gameplay binds to the same controls as the reference scene. Only snapshots
# change combat state. Touches produce intents for the next server tick.
var action_label: Label
var instruction: Label
var action_id := -1
var pending := ""
var action := ""
var available := false
var can_cast := false
var can_swap := false
var fire: Button
var switch_gear: Button
var gain: Label
var fade: Tween
var spell := ""
var spell_name := ""
var _danger := 0.0
var _hurt := 0.0
var _hurt_tween: Tween
var _last_hp := -1
var _last_round := -1
var _cooldown_round := -1
var _previous_cd := 0
var _dead := false


func _init() -> void:
	live = true


func _ready() -> void:
	super()
	switch_gear = shortcuts.bag
	instruction = label(_reward,Rect2(Vector2.ZERO,_reward.size),"正在连接试战场…",12,PAPER,CENTER,true)
	action_label = label(strike,Rect2(12,63,69,22),"",12,GOLD,CENTER,true)
	gain = label(_target,Rect2(-27,41,280,26),"",15,GOLD,CENTER,true)
	gain.hide()
	channels[0].text = "【试炼】"
	channels[1].text = "【装备】"
	for item in messages:
		item.text = ""
	link_text.text = "本地"
	for glyph in _skill_state:
		var slot: Button = _skill_state[glyph].button
		slot.disabled = true
		slot.modulate = Color("#817a80")
		slot.pressed.connect(cast.bind(glyph))
	for key in ["gift","badge","banner","shop","people","mail","horn"]:
		shortcuts[key].disabled = true
		shortcuts[key].modulate = Color("#aea59e")
	_chrome.hide()


func cast(glyph: String) -> void:
	if glyph==spell and can_cast:
		pending = "fire"


func select_skill(glyph: String, title: String) -> void:
	if spell==glyph:
		return
	if fire:
		fire.disabled = true
		fire.modulate = Color("#817a80")
		set_skill(spell,0,1)
	spell = glyph
	spell_name = title
	fire = _skill_state[spell].button
	fire.disabled = false
	fire.tooltip_text = title+" Q"
	fire.accessibility_name = title


func open_modal(section: String, source: Button) -> void:
	if not available:
		return
	if source==switch_gear:
		if can_swap:
			pending = "swap"
		return
	clear_input()
	show_modal(section,source)
	match section:
		"角色": _modal_body.text = hero_name.text+"    "+hero_level.text+"\n"+rating.text+"    生命 "+hero_hp.caption.text
		"地图线路": _modal_body.text = map_text.text+"\n红点为敌人，青点为队友"
		"状态效果": _modal_body.text = "普攻间隔、护体时间、攻击距离、技能冷却、减伤比例\n"+resource_bar.caption.text
		"组队": _modal_body.text = messages[0].text
		"菜单": _modal_body.text = "灰烬古道    ·    本地试炼\n移动 WASD    普攻 空格    技能 Q    背包 B"
		"设置": _refresh_audio()
		_: _modal_body.text = "本地试炼暂未开放此功能"


func bar(parent: Control, bounds: Rect2, limit: int) -> ProgressBar:
	var gauge_node := ProgressBar.new()
	gauge_node.max_value = limit
	gauge_node.show_percentage = false
	gauge_node.add_theme_stylebox_override("background", box(Color("#24161d"), BRASS, 3))
	gauge_node.add_theme_stylebox_override("fill", box(Color("#ac2334"), Color("#ee7462"), 3))
	place(parent, gauge_node, bounds)
	return gauge_node


func clear_input() -> void:
	action_id = -1
	pending = ""
	reset_touch_buttons()
	reset_stick()


func layout() -> void:
	super()
	action_id = -1
	pending = ""


func _notification(what: int) -> void:
	if _thumb and what in [NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_WINDOW_FOCUS_OUT,NOTIFICATION_APPLICATION_PAUSED]:
		clear_input()


func _input(event: InputEvent) -> void:
	if not available:
		return
	if _modal.visible:
		super(event)
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode==KEY_SPACE:
			pending = action
		elif event.keycode==KEY_Q and can_cast:
			pending = "fire"
		elif event.keycode==KEY_B and can_swap:
			pending = "swap"
		else:
			return
	elif event is InputEventScreenTouch:
		if event.canceled:
			if event.index==action_id:
				action_id = -1
				pending = ""
			route_pointer(event.index,event.position,false,true)
		else:
			contact(event.index,event.position,event.pressed)
	elif event is InputEventScreenDrag:
		drag(event.index,event.position)
	elif event is InputEventMouseButton and event.button_index==MOUSE_BUTTON_LEFT:
		contact(-2,event.position,event.pressed)
	elif event is InputEventMouseMotion:
		drag(-2,event.position)
		return
	else:
		return
	get_viewport().set_input_as_handled()


func contact(id: int, point: Vector2, pressed: bool) -> void:
	if not pressed and id==action_id:
		action_id = -1
	elif pressed and not _modal.visible and action_id==-1 and touch_inside(strike,point):
		action_id = id
		pending = action
	route_pointer(id,point,pressed)


func drag(id: int, point: Vector2) -> void:
	if id==_move_finger:
		move_stick(point)
	if id==action_id and not touch_inside(strike,point):
		action_id = -1


func movement() -> Vector2:
	if _modal.visible or not available:
		return Vector2.ZERO
	if _move_finger!=-1:
		return _stick_vector
	var keys := Vector2(
		int(Input.is_key_pressed(KEY_D)) - int(Input.is_key_pressed(KEY_A)),
		int(Input.is_key_pressed(KEY_S)) - int(Input.is_key_pressed(KEY_W)))
	return (keys + Input.get_vector("ui_left","ui_right","ui_up","ui_down")).limit_length()


func take_action() -> String:
	if not available or _modal.visible:
		return ""
	if pending in ["fire","swap"]:
		var special := pending
		pending = ""
		return special
	var pressed := pending == action
	pending = ""
	if pressed or (action == "attack" and (action_id != -1 or Input.is_key_pressed(KEY_SPACE))):
		return action
	return ""


func reward(kills: int, new_level: int) -> void:
	if fade:
		fade.kill()
	gain.text = "+%d 经验" % (kills * 25)
	if new_level > 0:
		gain.text += "    ·    升至 Lv. %d" % new_level
	gain.modulate = Color.WHITE if new_level > 0 else GREEN
	gain.show()
	fade = create_tween()
	fade.tween_property(gain,"modulate:a",0.,.35).set_delay(.64)
	fade.tween_callback(gain.hide)


func display(state: Dictionary) -> void:
	available = true
	_chrome.show()
	var f: Dictionary = state.get("Field",{})
	var bag: Dictionary = f.get("Bag",{})
	var hp_limit := int(f.get("MaxHP",120))
	_update_danger(state, hp_limit)
	var xp := int(f.get("XP",0))
	var attack := int(f.get("Attack",90 if state.Upgraded else 60))
	var defense := int(f.get("Defense",0))
	var ward := int(f.get("Ward",0))
	var cd := int(f.get("FireCD",0))
	_update_ready_cue(state, f, cd)
	var job: Dictionary = f.get("Job",{})
	var reach := float(job.get("Reach",1.8))
	var boss: bool = state.get("Foe",{}).get("Boss",false)
	var hunting := f.get("Pack")!=null
	var kills := int(f.get("Kills",0))
	if auto_available and not f.is_empty():
		sync_auto(f.get("Auto", false))
	if potion_available and not f.is_empty():
		set_potions(int(f.get("Potions",0)), int(f.get("PotionCD",0)) == 0 and state.HP > 0 and state.HP < hp_limit and not state.Cleared)
	hero_hp.update_value(state.HP,hp_limit,"%d / %d" % [state.HP,hp_limit])
	hero_level.text = "Lv. %d" % f.get("Level",1)
	experience.update_value(xp,100,"EXP  %d / 100" % xp if not f.is_empty() else "单人试战")
	rating.text = "战力  %d" % f.Power if f.has("Power") else "试炼    第 %d 场" % state.Round
	attributes_text[0].text = "攻击  %d" % attack
	attributes_text[1].text = "防御  %d%%" % defense
	attributes_text[2].text = "咒力  %d" % f.get("Spirit",0)
	attributes_text[3].text = "金币  %d" % bag.get("Gold",0) if state.has("Forge") else "范围 %.1f" % reach
	var statuses := ["%.1fs" % (state.Swing/20.) if state.Swing else "就绪","%.1fs" % (ward/20.) if ward else "—","%.1fm" % reach,"%.1fs" % (cd/20.) if cd else "就绪","%d%%" % defense]
	for i in statuses.size():
		effects_text[i].text = statuses[i]
	clock_text.text = Time.get_time_string_from_system().left(5)
	map_text.text = "灰烬古道  %d 场" % state.Round
	var limit := int(state.get("EliteMax",240))
	enemy_title.text = "灰烬猎犬" if hunting else ("烬冠领主" if boss else "蚀骨守林兽")
	enemy_rank.text = "第 %d 波" % f.Wave if hunting else ("双人" if state.has("Mate") else "试炼")
	enemy_class.text = "【清剿】" if hunting else ("【狂怒】" if boss and state.Foe.Phase==2 else ("【领主】" if boss else "【精英】"))
	enemy_phase.text = ""
	if hunting:
		elite_hp.update_value(kills,6,"已击杀  %d / 6" % kills)
	else:
		elite_hp.update_value(state.EnemyHP,limit,"%d / %d" % [state.EnemyHP,limit])
	objectives[0].text = ("击败烬冠领主" if boss else "击败蚀骨守林兽")+("  (1/1)" if state.EnemyHP==0 else "  (0/1)")
	objective_names[1].text = "清剿猎犬" if hunting else "战利品"
	objectives[1].text = "消灭灰烬猎犬  (%d/6)" % kills if hunting else ("已结算" if state.Cleared else ("靠近光柱拾取" if state.Loot else "击败目标后拾取"))
	messages[0].text = "%s    ·    第 %d 场    ·    %s" % ["双人试炼" if state.has("Mate") else "单人试炼",state.Round,enemy_title.text]
	messages[1].text = "%s    攻击 %d" % ["失落月脊" if state.Upgraded else "苔铁叶矛",attack]
	can_swap = f.get("HasMoon",false) and not state.Cleared and state.HP>0 and state.Swing==0
	switch_gear.disabled = bag.is_empty() and not can_swap
	switch_gear.modulate = Color("#aea59e") if switch_gear.disabled else Color.WHITE
	if not f.is_empty() and spell.is_empty():
		select_skill("flare","地火")
	can_cast = not f.is_empty() and state.HP>0 and not state.Loot and not state.Cleared and f.Respawn==0 and cd==0
	var duration := int(job.get("Cooldown",60))
	if fire:
		update_cooldown(cd,duration)
	else:
		resource_bar.update_value(18-state.Swing,18,"普攻    "+statuses[0])
	action = "attack"
	action_label.text = "普攻" if state.Swing == 0 else "%.1f 秒" % (state.Swing/20.0)
	strike.modulate = Color("#bbb1a9") if state.Swing > 0 else Color.WHITE
	instruction.modulate = Color.WHITE
	if state.HP == 0 or state.Cleared:
		action = "retry"
		action_label.text = "再战"
		instruction.text = "已倒下   ·   点击再战，回到古道入口"
		if state.Cleared:
			instruction.text = "已装备失落月脊   ·   攻击 60 → 90   ·   再战" if state.JustEquipped else "挑战成功   ·   携带失落月脊再次挑战"
	elif state.Loot:
		action = "pickup"
		action_label.text = "拾取"
		instruction.text = "失落月脊   ·   点击拾取并穿戴" if state.InRange else "靠近金色光柱拾取失落月脊"
	elif state.Warning > 0:
		instruction.modulate = Color("#ffab89")
		instruction.text = "重击蓄力   %.1f 秒   ·   移出红色扇形" % (state.Warning/20.0)
	elif state.InRange:
		instruction.text = "已进入攻击范围   ·   按住普攻或空格连续攻击"
	else:
		instruction.text = "摇杆或 WASD 靠近精英   ·   普攻或空格攻击"
	if not f.is_empty():
		field_hint(state,f,hunting)


func _update_danger(state: Dictionary, hp_limit: int) -> void:
	var hp := int(state.HP)
	var round_id := int(state.get("Round", 0))
	var ratio := clampf(float(hp) / maxf(float(hp_limit), 1.0), 0.0, 1.0)
	_danger = clampf((0.5 - ratio) / 0.5, 0.0, 1.0)
	_dead = hp <= 0
	var dropped := _last_hp >= 0 and round_id == _last_round and hp < _last_hp
	var reset := _last_hp < 0 or round_id != _last_round or hp > _last_hp
	if dropped:
		if _hurt_tween != null:
			_hurt_tween.kill()
		_hurt = 1.0
		_hurt_tween = create_tween()
		_hurt_tween.tween_method(_apply_hurt, 1.0, 0.0, 0.42)
	elif reset:
		if _hurt_tween != null:
			_hurt_tween.kill()
			_hurt_tween = null
		_hurt = 0.0
	set_danger(_danger, _hurt, _dead)
	_last_hp = hp
	_last_round = round_id


func _apply_hurt(value: float) -> void:
	_hurt = value
	set_danger(_danger, _hurt, _dead)


func _update_ready_cue(state: Dictionary, f: Dictionary, cd: int) -> void:
	var round_id := int(state.get("Round", 0))
	if round_id != _cooldown_round:
		_cooldown_round = round_id
		_previous_cd = cd
		return
	var ready := _previous_cd > 0 and cd == 0 and not f.is_empty()
	if ready and int(f.get("Respawn", 0)) == 0 and state.HP > 0 and not state.Cleared and not state.Loot:
		if ui_audio != null:
			ui_audio.play("ready")
	_previous_cd = cd


func field_hint(state: Dictionary,f: Dictionary,hunting: bool) -> void:
	if state.HP == 0:
		return
	if state.Cleared:
		if f.get("Auto", false):
			var wait := int(f.get("AutoWait", 0))
			if wait > 0:
				instruction.text = "自动再战   %.1f 秒" % (wait / 20.0)
			else:
				instruction.text = "自动再战准备中"
		else:
			instruction.text = "已装备失落月脊   ·   攻击 +30   ·   再战" if state.JustEquipped else "试炼完成   ·   再战保留等级和装备"
	elif f.Respawn > 0:
		var next := "第二波猎犬" if f.Wave == 1 else "精英守林兽"
		instruction.text = "%s将在 %.1f 秒后出现" % [next, f.Respawn/20.]
	elif hunting:
		if state.InRange:
			instruction.text = "按住普攻   ·   地火 Q 攻击周围敌人" if can_cast else "按住普攻或空格   ·   走位躲避撕咬"
		else:
			instruction.text = "摇杆或 WASD 靠近猎犬   ·   空格普攻   ·   Q 地火"

func track_world(state: Dictionary, enemy_at: Vector3) -> void:
	_world.hero_at = Vector3(state.X,0,state.Z)
	_world.enemy_at = enemy_at
	_world.hero_ratio = hero_hp.ratio
	_world.enemy_ratio = 0. if state.get("Field",{}).get("Pack")!=null else elite_hp.ratio
	_world.enemy_name = enemy_title.text
	_world.queue_redraw()
	radar.track(state,enemy_at,camera.rotation.y)


func update_cooldown(cd: int, duration: int) -> void:
	var skill_text := "%.1f 秒" % (cd/20.) if cd else "就绪"
	fire.modulate = Color.WHITE if can_cast else Color("#ae9e96")
	set_skill(spell,cd/20.,float(cd)/duration if cd>0 else 1.)
	resource_bar.update_value(duration-cd,duration,spell_name+"  Q    "+skill_text)
